import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/foundation.dart';

import '../core/official_account_quota.dart';
import '../notify/notification_service.dart';
import '../transport/marketing_client.dart';
import '../transport/relay_v2.dart' show RelayV2AuthRequired;
import 'account_store.dart';
import 'marketing_controller.dart' show MarketingCaptchaLauncher;
import 'marketing_offline_client.dart';
import 'notify_core.dart' show LedgerEntry;
import 'notify_store.dart';
import 'welfare_notify_ledger.dart';

/// 单账号福利活动拉取状态。
enum WelfareTouchStatus {
  loading,
  claimable,
  claimed,
  none,
  authRequired,
  failed,
}

/// 单账号 Start Plan / 福利包余量状态。
enum WelfareBalanceStatus {
  loading,
  available,
  none,
  authRequired,
  unavailable,
}

/// 单条福利包 / Start Plan 额度桶展示模型。
class WelfareBalanceBucket {
  const WelfareBalanceBucket({
    required this.label,
    required this.remainingPercent,
    required this.resetText,
  });

  final String label;
  final double remainingPercent;
  final String resetText;
}

/// 福利中心单张账号卡片的不可变状态快照。
class WelfareAccountEntry {
  const WelfareAccountEntry({
    required this.account,
    this.isCurrent = false,
    this.touchStatus = WelfareTouchStatus.loading,
    this.delivery,
    this.claimedNames = const [],
    this.dismissedInLedger = false,
    this.claiming = false,
    this.claimError,
    this.claimErrorServerOrigin = false,
    this.rateLimited = false,
    this.verificationFailed = false,
    this.balanceStatus = WelfareBalanceStatus.loading,
    this.balancePlanName,
    this.balanceWindows = const [],
  });

  final StoredAccount account;
  final bool isCurrent;
  final WelfareTouchStatus touchStatus;
  final MarketingDelivery? delivery;
  final List<String> claimedNames;
  final bool dismissedInLedger;
  final bool claiming;
  final String? claimError;
  final bool claimErrorServerOrigin;
  final bool rateLimited;
  final bool verificationFailed;
  final WelfareBalanceStatus balanceStatus;
  final String? balancePlanName;
  final List<WelfareBalanceBucket> balanceWindows;

  WelfareAccountEntry copyWith({
    StoredAccount? account,
    bool? isCurrent,
    WelfareTouchStatus? touchStatus,
    MarketingDelivery? delivery,
    bool clearDelivery = false,
    List<String>? claimedNames,
    bool? dismissedInLedger,
    bool? claiming,
    String? claimError,
    bool clearClaimError = false,
    bool? claimErrorServerOrigin,
    bool? rateLimited,
    bool? verificationFailed,
    WelfareBalanceStatus? balanceStatus,
    String? balancePlanName,
    bool clearBalancePlanName = false,
    List<WelfareBalanceBucket>? balanceWindows,
  }) => WelfareAccountEntry(
    account: account ?? this.account,
    isCurrent: isCurrent ?? this.isCurrent,
    touchStatus: touchStatus ?? this.touchStatus,
    delivery: clearDelivery ? null : (delivery ?? this.delivery),
    claimedNames: claimedNames ?? this.claimedNames,
    dismissedInLedger: dismissedInLedger ?? this.dismissedInLedger,
    claiming: claiming ?? this.claiming,
    claimError: clearClaimError ? null : (claimError ?? this.claimError),
    claimErrorServerOrigin:
        claimErrorServerOrigin ?? this.claimErrorServerOrigin,
    rateLimited: rateLimited ?? this.rateLimited,
    verificationFailed: verificationFailed ?? this.verificationFailed,
    balanceStatus: balanceStatus ?? this.balanceStatus,
    balancePlanName: clearBalancePlanName
        ? null
        : (balancePlanName ?? this.balancePlanName),
    balanceWindows: balanceWindows ?? this.balanceWindows,
  );
}

/// 逐账号手动领取的返回结果（不提供任何批量全领接口）。
class WelfareClaimOutcome {
  const WelfareClaimOutcome({
    required this.success,
    this.entitlementNames = const [],
    this.message = '',
    this.serverOrigin = false,
    this.cancelled = false,
    this.authRequired = false,
    this.verificationFailed = false,
    this.rateLimited = false,
    this.terminal = false,
    this.uncertain = false,
  });

  final bool success;
  final List<String> entitlementNames;
  final String message;
  final bool serverOrigin;
  final bool cancelled;
  final bool authRequired;
  final bool verificationFailed;
  final bool rateLimited;
  final bool terminal;
  final bool uncertain;
}

/// 设置「福利中心」与后台/回前台冷却检查控制器。
///
/// 职责约束：
/// - 严格逐账号手动领取（严禁批量一键全领）；
/// - 每次查活动与领奖严格绑定目标账号独立 JWT，验证前后二次核对账号与
///   凭据指纹未变化；
/// - 通知冷却/3 次上限/夜间免打扰持久化落入 [WelfareNotifyStore]，零常驻轮询。
class WelfareCenterController extends ChangeNotifier {
  WelfareCenterController({
    required this.accountStore,
    required this.originProvider,
    required this.deviceMidProvider,
    required this.localeProvider,
    required this.appVersionProvider,
    required this.platformProvider,
    this.notifyStore,
    this.notifyStoreProvider,
    OfficialStartPlanDirectClient? startPlanClient,
    this.clientBuilder,
    this.osNameProvider,
    this.osVersionProvider,
    this.clientTimezoneProvider,
    this.notifyServiceProvider,
    this.notifyLedgerStoreProvider,
    this.featureEnabledProvider,
    this.notifyEnabledProvider,
    this.onExternalClaimed,
    this.onExternalDismissed,
    DateTime Function()? clock,
  }) : startPlanClient = startPlanClient ?? sharedStartPlanDirectClient,
       clock = clock ?? DateTime.now;

  final AccountStore accountStore;
  final WelfareNotifyStore? notifyStore;
  final WelfareNotifyStore? Function()? notifyStoreProvider;
  final OfficialStartPlanDirectClient startPlanClient;

  /// 动态解析通知台账：避免默认关闭态冷启动先建控制器后开启总开关时永久捕获 null。
  WelfareNotifyStore? get _notifyStore =>
      notifyStoreProvider?.call() ?? notifyStore;
  final Future<MarketingApiClient> Function(String accountId)? clientBuilder;
  final Uri Function() originProvider;
  final Future<String> Function() deviceMidProvider;
  final String Function() localeProvider;
  final Future<String> Function() appVersionProvider;
  final String Function() platformProvider;
  final String Function()? osNameProvider;
  final Future<String> Function()? osVersionProvider;
  final Future<String> Function()? clientTimezoneProvider;
  final NotificationService? Function()? notifyServiceProvider;
  final NotifyStore? Function()? notifyLedgerStoreProvider;
  final bool Function()? featureEnabledProvider;
  final bool Function()? notifyEnabledProvider;
  final void Function(String accountId, String campaignId)? onExternalClaimed;
  final void Function(String accountId, String campaignId)? onExternalDismissed;
  final DateTime Function() clock;

  bool get isFeatureEnabled => featureEnabledProvider?.call() ?? true;

  List<WelfareAccountEntry> _entries = const [];
  List<WelfareAccountEntry> get entries => _entries;

  bool _refreshing = false;
  bool get refreshing => _refreshing;

  bool _disposed = false;
  int _refreshGen = 0;
  int _featureGen = 0;
  DateTime? _lastNotifyCheckAt;
  Future<void>? _notifyCheckInFlight;
  int? _notifyCheckInFlightGen;

  @visibleForTesting
  Duration claimVerificationTimeout = const Duration(seconds: 125);

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// 关闭福利总开关时立刻作废在飞查询/领取/通知检测，清空卡片并撤销在栏通知。
  void resetForDisabled() {
    _featureGen++;
    _refreshGen++;
    _refreshing = false;
    _entries = const [];
    _lastNotifyCheckAt = null;
    unawaited(notifyServiceProvider?.call()?.cancelWelfare());
    if (!_disposed) notifyListeners();
  }

  /// 并发拉取所有已登录账号的福利投放状态与 Start Plan 福利包余量。
  Future<void> refreshAll({bool forceBalance = false}) async {
    if (_disposed) return;
    if (!isFeatureEnabled) {
      resetForDisabled();
      return;
    }
    final gen = ++_refreshGen;
    _refreshing = true;
    notifyListeners();

    final accounts = await _dedupedAccounts();
    if (_disposed || gen != _refreshGen || !isFeatureEnabled) return;
    final currentId = await accountStore.lastUsedAccountId;
    if (_disposed || gen != _refreshGen || !isFeatureEnabled) return;

    if (accounts.isEmpty) {
      _entries = const [];
      _refreshing = false;
      notifyListeners();
      unawaited(notifyServiceProvider?.call()?.cancelWelfare());
      return;
    }

    final prevById = {for (final e in _entries) e.account.id: e};
    _entries = [
      for (final acc in accounts)
        (prevById[acc.id] ?? WelfareAccountEntry(account: acc)).copyWith(
          account: acc,
          isCurrent: acc.id == currentId,
          touchStatus: WelfareTouchStatus.loading,
          balanceStatus: WelfareBalanceStatus.loading,
          clearClaimError: true,
          rateLimited: false,
          verificationFailed: false,
        ),
    ];
    notifyListeners();

    await Future.wait([
      for (final acc in accounts)
        _loadSingleAccount(acc, gen: gen, forceBalance: forceBalance),
    ]);
    if (_disposed || gen != _refreshGen || !isFeatureEnabled) return;

    _refreshing = false;
    notifyListeners();
    await _reconcileNotificationAfterEntries(allCleanCheck: true);
  }

  /// 重试单个账号的活动投放与福利包余量查询。
  Future<void> retryAccount(String accountId) async {
    if (_disposed || !isFeatureEnabled) return;
    final gen = _refreshGen;
    final accounts = await _dedupedAccounts();
    if (_disposed || gen != _refreshGen || !isFeatureEnabled) return;
    final acc = accounts.where((a) => a.id == accountId).firstOrNull;
    if (acc == null) return;
    final currentId = await accountStore.lastUsedAccountId;
    if (_disposed || gen != _refreshGen || !isFeatureEnabled) return;

    _updateEntry(
      accountId,
      (e) => e.copyWith(
        account: acc,
        isCurrent: acc.id == currentId,
        touchStatus: WelfareTouchStatus.loading,
        balanceStatus: WelfareBalanceStatus.loading,
        clearClaimError: true,
        rateLimited: false,
        verificationFailed: false,
      ),
    );
    await _loadSingleAccount(acc, gen: gen, forceBalance: true);
  }

  /// 逐账号手动领取官方福利（严禁批量领取）：
  /// 拉验证码配置 -> 校账号/JWT 未变 -> 阿里云验证码 -> 再校账号/JWT -> 单次 claim。
  Future<WelfareClaimOutcome> claimForAccount({
    required String accountId,
    required MarketingDelivery expectedDelivery,
    required MarketingCaptchaLauncher captchaLauncher,
  }) async {
    if (_disposed || !isFeatureEnabled) {
      return const WelfareClaimOutcome(success: false, cancelled: true);
    }
    final featureGen = _featureGen;
    final planId = (expectedDelivery.claimPlanId ?? '').trim();
    if (planId.isEmpty) return const WelfareClaimOutcome(success: false);

    final initialCheck = await _verifyAccountAndJwt(accountId);
    if (_disposed || !isFeatureEnabled || featureGen != _featureGen) {
      return const WelfareClaimOutcome(success: false, cancelled: true);
    }
    if (!initialCheck.ok) {
      if (initialCheck.deleted) {
        await onAccountRemoved(accountId);
      } else {
        _markAccountAuthRequired(accountId);
      }
      return WelfareClaimOutcome(
        success: false,
        authRequired: !initialCheck.deleted,
        cancelled: initialCheck.deleted,
      );
    }
    final expectedDigest = initialCheck.jwtDigest!;

    _updateEntry(
      accountId,
      (e) => e.copyWith(
        claiming: true,
        clearClaimError: true,
        claimErrorServerOrigin: false,
        rateLimited: false,
        verificationFailed: false,
      ),
    );
    var claimingSettled = false;

    MarketingApiClient? client;
    var submitted = false;
    try {
      client = await _clientFor(accountId);
      if (_disposed || !isFeatureEnabled || featureGen != _featureGen) {
        return const WelfareClaimOutcome(success: false, cancelled: true);
      }
      final config = await client.captchaConfig();

      final midCheck = await _verifyAccountAndJwt(
        accountId,
        expectedDigest: expectedDigest,
      );
      if (_disposed || !isFeatureEnabled || featureGen != _featureGen) {
        return const WelfareClaimOutcome(success: false, cancelled: true);
      }
      if (!midCheck.ok) {
        claimingSettled = true;
        _abortClaimState(accountId, deleted: midCheck.deleted);
        return const WelfareClaimOutcome(success: false, cancelled: true);
      }

      final proof = await captchaLauncher(
        config,
      ).timeout(claimVerificationTimeout);
      if (_disposed || !isFeatureEnabled || featureGen != _featureGen) {
        return const WelfareClaimOutcome(success: false, cancelled: true);
      }
      if (proof == null || proof.verifyParam.trim().isEmpty) {
        claimingSettled = true;
        _abortClaimState(accountId, deleted: false);
        return const WelfareClaimOutcome(success: false, cancelled: true);
      }

      final postCheck = await _verifyAccountAndJwt(
        accountId,
        expectedDigest: expectedDigest,
      );
      if (_disposed || !isFeatureEnabled || featureGen != _featureGen) {
        return const WelfareClaimOutcome(success: false, cancelled: true);
      }
      if (!postCheck.ok) {
        claimingSettled = true;
        _abortClaimState(accountId, deleted: postCheck.deleted);
        return const WelfareClaimOutcome(success: false, cancelled: true);
      }

      submitted = true;
      final res = await client.claim(
        planId,
        captchaVerifyParam: proof.verifyParam,
        captchaRegion: proof.region,
      );
      if (_disposed || !isFeatureEnabled || featureGen != _featureGen) {
        return const WelfareClaimOutcome(success: false, cancelled: true);
      }

      if (res.success) {
        claimingSettled = true;
        final names = [
          for (final ent in res.entitlements)
            if (ent.showName.trim().isNotEmpty) ent.showName.trim(),
        ];
        final nowMs = clock().millisecondsSinceEpoch;
        _notifyStore?.markClaimed(accountId, expectedDelivery.campaignId, nowMs);
        _updateEntry(
          accountId,
          (e) => e.copyWith(
            touchStatus: WelfareTouchStatus.claimed,
            clearDelivery: true,
            claimedNames: names,
            dismissedInLedger: false,
            claiming: false,
            clearClaimError: true,
            rateLimited: false,
            verificationFailed: false,
          ),
        );
        onExternalClaimed?.call(accountId, expectedDelivery.campaignId);
        unawaited(_reportConfirmBestEffort(accountId, expectedDelivery.campaignId));
        await _reconcileNotificationAfterEntries(allCleanCheck: false);
        await _refreshBalanceOnlyForId(accountId, force: true);
        return WelfareClaimOutcome(success: true, entitlementNames: names);
      }

      if (res.terminal) {
        claimingSettled = true;
        final nowMs = clock().millisecondsSinceEpoch;
        _notifyStore?.markClaimed(accountId, expectedDelivery.campaignId, nowMs);
        _updateEntry(
          accountId,
          (e) => e.copyWith(
            touchStatus: WelfareTouchStatus.none,
            clearDelivery: true,
            claiming: false,
            clearClaimError: true,
          ),
        );
        await _reconcileNotificationAfterEntries(allCleanCheck: false);
        return WelfareClaimOutcome(
          success: false,
          terminal: true,
          message: res.message,
          serverOrigin: res.message.trim().isNotEmpty,
        );
      }

      claimingSettled = true;
      final srvMsg = res.message.trim();
      _updateEntry(
        accountId,
        (e) => e.copyWith(
          claiming: false,
          claimError: srvMsg.isNotEmpty ? srvMsg : '领取失败，请稍后重试。',
          claimErrorServerOrigin: srvMsg.isNotEmpty,
        ),
      );
      return WelfareClaimOutcome(
        success: false,
        message: res.message,
        serverOrigin: srvMsg.isNotEmpty,
      );
    } on TimeoutException {
      if (_disposed || !isFeatureEnabled || featureGen != _featureGen) {
        return const WelfareClaimOutcome(success: false, cancelled: true);
      }
      claimingSettled = true;
      _updateEntry(
        accountId,
        (e) => e.copyWith(
          claiming: false,
          claimError: '安全验证超时，请重新验证后再领取。',
          claimErrorServerOrigin: false,
          verificationFailed: true,
        ),
      );
      return const WelfareClaimOutcome(
        success: false,
        verificationFailed: true,
      );
    } on MarketingCaptchaRejected catch (e) {
      if (_disposed || !isFeatureEnabled || featureGen != _featureGen) {
        return const WelfareClaimOutcome(success: false, cancelled: true);
      }
      claimingSettled = true;
      final msg = e.message.trim();
      _updateEntry(
        accountId,
        (eEntry) => eEntry.copyWith(
          claiming: false,
          claimError: msg.isNotEmpty ? msg : '安全验证未完成，请重新验证后再领取。',
          claimErrorServerOrigin: msg.isNotEmpty,
          verificationFailed: true,
        ),
      );
      return WelfareClaimOutcome(
        success: false,
        verificationFailed: true,
        message: e.message,
        serverOrigin: msg.isNotEmpty,
      );
    } on MarketingClaimRejected catch (e) {
      if (_disposed || !isFeatureEnabled || featureGen != _featureGen) {
        return const WelfareClaimOutcome(success: false, cancelled: true);
      }
      claimingSettled = true;
      final msg = e.message.trim();
      final isRateLimited = e.httpStatus == 429;
      if (!isRateLimited &&
          MarketingApiClient.terminalClaimCodes.contains(e.code)) {
        final nowMs = clock().millisecondsSinceEpoch;
        _notifyStore?.markClaimed(accountId, expectedDelivery.campaignId, nowMs);
        _updateEntry(
          accountId,
          (eEntry) => eEntry.copyWith(
            touchStatus: WelfareTouchStatus.none,
            clearDelivery: true,
            claiming: false,
            clearClaimError: true,
          ),
        );
        await _reconcileNotificationAfterEntries(allCleanCheck: false);
        return WelfareClaimOutcome(
          success: false,
          terminal: true,
          message: e.message,
          serverOrigin: msg.isNotEmpty,
        );
      }
      _updateEntry(
        accountId,
        (eEntry) => eEntry.copyWith(
          claiming: false,
          claimError: msg.isNotEmpty
              ? msg
              : (isRateLimited
                    ? '请求过于频繁，建议稍后或前往电脑端 ZCode 客户端领取。'
                    : '领取被拒绝，建议前往电脑端领取。'),
          claimErrorServerOrigin: msg.isNotEmpty,
          rateLimited: isRateLimited,
        ),
      );
      return WelfareClaimOutcome(
        success: false,
        rateLimited: isRateLimited,
        message: e.message,
        serverOrigin: msg.isNotEmpty,
      );
    } on RelayV2AuthRequired {
      if (_disposed || !isFeatureEnabled || featureGen != _featureGen) {
        return const WelfareClaimOutcome(success: false, cancelled: true);
      }
      claimingSettled = true;
      _markAccountAuthRequired(accountId);
      return const WelfareClaimOutcome(success: false, authRequired: true);
    } on MarketingUnavailable catch (e) {
      if (_disposed || !isFeatureEnabled || featureGen != _featureGen) {
        return const WelfareClaimOutcome(success: false, cancelled: true);
      }
      claimingSettled = true;
      final is429 = e.message.contains('429');
      final verificationStage = !submitted && !is429;
      _updateEntry(
        accountId,
        (eEntry) => eEntry.copyWith(
          claiming: false,
          claimError: is429
              ? '请求过于频繁，请停手稍后或前往电脑端领取。'
              : (verificationStage
                    ? '安全验证未完成，请重新验证后再领取。'
                    : '领取结果未知，请稍后重试。'),
          claimErrorServerOrigin: false,
          rateLimited: is429,
          verificationFailed: verificationStage,
        ),
      );
      return WelfareClaimOutcome(
        success: false,
        rateLimited: is429,
        verificationFailed: verificationStage,
        uncertain: !verificationStage && !is429,
      );
    } catch (_) {
      if (_disposed || !isFeatureEnabled || featureGen != _featureGen) {
        return const WelfareClaimOutcome(success: false, cancelled: true);
      }
      claimingSettled = true;
      final verificationStage = !submitted;
      _updateEntry(
        accountId,
        (eEntry) => eEntry.copyWith(
          claiming: false,
          claimError: verificationStage ? '安全验证未完成，请重新验证后再领取。' : '领取结果未知，请稍后重试。',
          claimErrorServerOrigin: false,
          verificationFailed: verificationStage,
        ),
      );
      return WelfareClaimOutcome(
        success: false,
        verificationFailed: verificationStage,
        uncertain: !verificationStage,
      );
    } finally {
      client?.close();
      if (!claimingSettled &&
          !_disposed &&
          isFeatureEnabled &&
          featureGen == _featureGen) {
        _updateEntry(
          accountId,
          (eEntry) => eEntry.claiming ? eEntry.copyWith(claiming: false) : eEntry,
        );
      }
    }
  }

  /// 忽略某账号本次活动提醒：标记停止通知并清除过期通知栏条目。
  Future<void> dismissForAccount(String accountId, String campaignId) async {
    if (_disposed || !isFeatureEnabled) return;
    final nowMs = clock().millisecondsSinceEpoch;
    _notifyStore?.markDismissed(accountId, campaignId, nowMs);
    _updateEntry(
      accountId,
      (e) => e.copyWith(dismissedInLedger: true),
    );
    onExternalDismissed?.call(accountId, campaignId);
    await _reconcileNotificationAfterEntries(allCleanCheck: false);
  }

  /// 与首页福利卡联动：首页领取成功时同步更新通知台账与已加载卡片状态。
  Future<void> syncExternalClaim(String accountId, String campaignId) async {
    _notifyStore?.markClaimed(
      accountId,
      campaignId,
      clock().millisecondsSinceEpoch,
    );
    _updateEntry(
      accountId,
      (e) => e.copyWith(
        touchStatus: WelfareTouchStatus.claimed,
        clearDelivery: true,
        claiming: false,
        clearClaimError: true,
      ),
    );
    await _reconcileNotificationAfterEntries(allCleanCheck: false);
  }

  /// 与首页福利卡联动：首页关闭卡片时同步记录忽略状态。
  Future<void> syncExternalDismiss(String accountId, String campaignId) async {
    _notifyStore?.markDismissed(
      accountId,
      campaignId,
      clock().millisecondsSinceEpoch,
    );
    _updateEntry(
      accountId,
      (e) => e.copyWith(dismissedInLedger: true),
    );
    await _reconcileNotificationAfterEntries(allCleanCheck: false);
  }

  /// 与首页福利卡撤销关闭联动：恢复该活动可提醒状态。
  void syncExternalUndoDismiss(String accountId, String campaignId) {
    _notifyStore?.unmarkDismissed(accountId, campaignId);
    _updateEntry(
      accountId,
      (e) => e.copyWith(dismissedInLedger: false),
    );
  }

  /// 删除账号时同步清理该账号的通知台账与视图条目。
  Future<void> onAccountRemoved(String accountId) async {
    _notifyStore?.removeAccount(accountId);
    final filtered = _entries.where((e) => e.account.id != accountId).toList();
    if (filtered.length != _entries.length) {
      _entries = filtered;
      notifyListeners();
    }
    await _reconcileNotificationAfterEntries(allCleanCheck: false);
  }

  /// 冷启动 / 回前台全账号只读福利检测与冷却防打扰推送（零常驻轮询）。
  Future<void> checkAllAccountsForNotification({bool force = false}) {
    final running = _notifyCheckInFlight;
    if (running != null && _notifyCheckInFlightGen == _featureGen) {
      return running;
    }
    final featureGen = _featureGen;
    late final Future<void> task;
    task = _checkAllAccountsForNotificationRaw(
      force: force,
      featureGen: featureGen,
    ).whenComplete(() {
      if (identical(_notifyCheckInFlight, task)) {
        _notifyCheckInFlight = null;
        _notifyCheckInFlightGen = null;
      }
    });
    _notifyCheckInFlight = task;
    _notifyCheckInFlightGen = featureGen;
    return task;
  }

  Future<void> _checkAllAccountsForNotificationRaw({
    required bool force,
    required int featureGen,
  }) async {
    if (_disposed || !isFeatureEnabled || featureGen != _featureGen) return;
    if (!(notifyEnabledProvider?.call() ?? true)) return;
    final now = clock();
    final last = _lastNotifyCheckAt;
    if (!force &&
        last != null &&
        now.difference(last) < kWelfareCheckCooldown) {
      return;
    }

    final accounts = await _dedupedAccounts();
    if (_disposed ||
        !isFeatureEnabled ||
        featureGen != _featureGen ||
        !(notifyEnabledProvider?.call() ?? true)) {
      return;
    }
    _lastNotifyCheckAt = now;
    if (accounts.isEmpty) {
      await notifyServiceProvider?.call()?.cancelWelfare();
      return;
    }

    final candidates = <WelfareClaimableCandidate>[];
    var allClean = true;
    await Future.wait([
      for (final acc in accounts)
        () async {
          if (_disposed ||
              !isFeatureEnabled ||
              featureGen != _featureGen ||
              !(notifyEnabledProvider?.call() ?? true)) {
            return;
          }
          MarketingApiClient? client;
          try {
            client = await _clientFor(acc.id);
            if (_disposed ||
                !isFeatureEnabled ||
                featureGen != _featureGen ||
                !(notifyEnabledProvider?.call() ?? true)) {
              return;
            }
            final snap = await client.touch();
            if (_disposed || !isFeatureEnabled || featureGen != _featureGen) {
              return;
            }
            final chosen = _pickDelivery(snap.deliveries);
            if (chosen != null) {
              _notifyStore?.ensureSeen(
                acc.id,
                chosen.campaignId,
                now.millisecondsSinceEpoch,
              );
              candidates.add(
                WelfareClaimableCandidate(
                  accountId: acc.id,
                  accountDisplayName: acc.displayName,
                  campaignId: chosen.campaignId,
                  campaignTitle: (chosen.title ?? '').trim().isNotEmpty
                      ? chosen.title!.trim()
                      : (chosen.description ?? '').trim(),
                ),
              );
            }
          } on RelayV2AuthRequired {
            // 未登录或凭据过期不属于暂态传输故障，不阻止清理旧通知。
          } catch (_) {
            allClean = false;
          } finally {
            client?.close();
          }
        }(),
    ]);
    if (_disposed ||
        !isFeatureEnabled ||
        featureGen != _featureGen ||
        !(notifyEnabledProvider?.call() ?? true)) {
      return;
    }

    final store = _notifyStore;
    if (store == null) return;
    final decision = decideWelfareNotify(
      candidates: candidates,
      store: store,
      now: now,
      allAccountsCheckedCleanly: allClean,
    );
    if (decision.shouldPost) {
      final svc = notifyServiceProvider?.call();
      if (svc != null) {
        final posted = await svc.postWelfare(
          title: decision.title,
          body: decision.body,
          atMs: now.millisecondsSinceEpoch,
        );
        if (_disposed ||
            !isFeatureEnabled ||
            featureGen != _featureGen ||
            !(notifyEnabledProvider?.call() ?? true)) {
          if (posted) {
            await svc.cancelWelfare();
          }
          return;
        }
        if (posted) {
          store.recordNotified(
            decision.notifiedItems,
            now.millisecondsSinceEpoch,
          );
          final ledgerStore = notifyLedgerStoreProvider?.call();
          if (ledgerStore != null) {
            await ledgerStore.appendLedger(
              LedgerEntry(
                ts: now.millisecondsSinceEpoch,
                kind: NotifyTapPayload.kindWelfare,
                deviceSid: 'official',
                taskId:
                    'welfare:${decision.notifiedItems.map((e) => e.campaignId).join(",")}',
                title: decision.title,
                outcome: 'posted',
              ),
            );
          }
        }
      }
    } else if (decision.shouldCancelStale) {
      await notifyServiceProvider?.call()?.cancelWelfare();
    }
  }

  Future<void> _loadSingleAccount(
    StoredAccount acc, {
    required int gen,
    required bool forceBalance,
  }) async {
    await Future.wait([
      _fetchTouchForAccount(acc, gen: gen),
      _fetchBalanceForAccount(acc, gen: gen, force: forceBalance),
    ]);
  }

  Future<void> _fetchTouchForAccount(
    StoredAccount acc, {
    required int gen,
  }) async {
    if (_disposed || gen != _refreshGen || !isFeatureEnabled) return;
    MarketingApiClient? client;
    try {
      client = await _clientFor(acc.id);
      if (_disposed || gen != _refreshGen || !isFeatureEnabled) return;
      final snap = await client.touch();
      if (_disposed || gen != _refreshGen || !isFeatureEnabled) return;
      final chosen = _pickDelivery(snap.deliveries);
      if (chosen == null) {
        _updateEntry(
          acc.id,
          (e) => e.copyWith(
            touchStatus: WelfareTouchStatus.none,
            clearDelivery: true,
            dismissedInLedger: false,
          ),
        );
        return;
      }
      final nowMs = clock().millisecondsSinceEpoch;
      _notifyStore?.ensureSeen(acc.id, chosen.campaignId, nowMs);
      final rec = _notifyStore?.recordFor(acc.id, chosen.campaignId);
      final claimed = rec?.claimed == true;
      _updateEntry(
        acc.id,
        (e) => e.copyWith(
          touchStatus: claimed
              ? WelfareTouchStatus.claimed
              : WelfareTouchStatus.claimable,
          delivery: claimed ? null : chosen,
          clearDelivery: claimed,
          dismissedInLedger: rec?.dismissed == true,
        ),
      );
    } on RelayV2AuthRequired {
      if (_disposed || gen != _refreshGen) return;
      _updateEntry(
        acc.id,
        (e) => e.copyWith(
          touchStatus: WelfareTouchStatus.authRequired,
          clearDelivery: true,
        ),
      );
    } catch (_) {
      if (_disposed || gen != _refreshGen) return;
      _updateEntry(
        acc.id,
        (e) => e.copyWith(touchStatus: WelfareTouchStatus.failed),
      );
    } finally {
      client?.close();
    }
  }

  Future<void> _fetchBalanceForAccount(
    StoredAccount acc, {
    required int gen,
    required bool force,
  }) async {
    if (_disposed || gen != _refreshGen || !isFeatureEnabled) return;
    try {
      final jwt = await accountStore.readJwtFor(acc.id);
      if (_disposed || gen != _refreshGen || !isFeatureEnabled) return;
      if (jwt == null || jwt.trim().isEmpty) {
        _updateEntry(
          acc.id,
          (e) => e.copyWith(
            balanceStatus: WelfareBalanceStatus.authRequired,
            clearBalancePlanName: true,
            balanceWindows: const [],
          ),
        );
        return;
      }
      final snap = await startPlanClient.fetch(
        accountId: acc.id,
        jwt: jwt,
        force: force,
      );
      if (_disposed || gen != _refreshGen || !isFeatureEnabled) return;
      _applyBalanceSnapshot(acc.id, snap);
    } catch (_) {
      if (_disposed || gen != _refreshGen || !isFeatureEnabled) return;
      _updateEntry(
        acc.id,
        (e) => e.copyWith(balanceStatus: WelfareBalanceStatus.unavailable),
      );
    }
  }

  Future<void> _refreshBalanceOnlyForId(
    String accountId, {
    required bool force,
  }) async {
    final accounts = await _dedupedAccounts();
    final acc = accounts.where((a) => a.id == accountId).firstOrNull;
    if (acc == null || _disposed || !isFeatureEnabled) return;
    await _fetchBalanceForAccount(acc, gen: _refreshGen, force: force);
  }

  void _applyBalanceSnapshot(String accountId, Map<String, dynamic> snap) {
    final reason = '${snap['unavailableReason'] ?? ''}';
    if (snap['authenticated'] == false || reason == 'not_authenticated') {
      _updateEntry(
        accountId,
        (e) => e.copyWith(
          balanceStatus: WelfareBalanceStatus.authRequired,
          clearBalancePlanName: true,
          balanceWindows: const [],
        ),
      );
      return;
    }
    if (reason == 'unavailable') {
      _updateEntry(
        accountId,
        (e) => e.copyWith(balanceStatus: WelfareBalanceStatus.unavailable),
      );
      return;
    }
    final rawWindows = extractStartPlanWindows(snap);
    if (rawWindows.isEmpty) {
      _updateEntry(
        accountId,
        (e) => e.copyWith(
          balanceStatus: WelfareBalanceStatus.none,
          clearBalancePlanName: true,
          balanceWindows: const [],
        ),
      );
      return;
    }
    final sub = snap['subscription'];
    String? planName;
    if (sub is Map && sub['details'] is List && (sub['details'] as List).isNotEmpty) {
      final first = (sub['details'] as List).first;
      if (first is Map && first['productName'] is String) {
        final rawName = (first['productName'] as String).trim();
        if (rawName.isNotEmpty) planName = rawName;
      }
    }
    _updateEntry(
      accountId,
      (e) => e.copyWith(
        balanceStatus: WelfareBalanceStatus.available,
        balancePlanName: planName ?? 'Start Plan',
        balanceWindows: [
          for (final w in rawWindows)
            WelfareBalanceBucket(
              label: w.label,
              remainingPercent: w.remainingPercent,
              resetText: w.resetText,
            ),
        ],
      ),
    );
  }

  Future<void> _reconcileNotificationAfterEntries({
    required bool allCleanCheck,
  }) async {
    if (_disposed) return;
    if (!isFeatureEnabled) {
      await notifyServiceProvider?.call()?.cancelWelfare();
      return;
    }
    if (_entries.isEmpty && !allCleanCheck) {
      final accounts = await _dedupedAccounts();
      if (_disposed) return;
      if (accounts.length > 1) {
        final store = _notifyStore;
        if (store == null ||
            store.hasAnyUnresolvedNotified({for (final a in accounts) a.id})) {
          return;
        }
      }
    }
    final hasUncertain = _entries.any(
      (e) =>
          e.touchStatus == WelfareTouchStatus.failed ||
          e.touchStatus == WelfareTouchStatus.loading,
    );
    if (hasUncertain) return;
    final hasPending = _entries.any(
      (e) =>
          e.touchStatus == WelfareTouchStatus.claimable &&
          !e.dismissedInLedger,
    );
    if (!hasPending) {
      await notifyServiceProvider?.call()?.cancelWelfare();
    }
  }

  Future<void> _reportConfirmBestEffort(
    String accountId,
    String campaignId,
  ) async {
    if (_disposed || !isFeatureEnabled) return;
    MarketingApiClient? client;
    try {
      client = await _clientFor(accountId);
      if (_disposed || !isFeatureEnabled) return;
      await client.reportAction(campaignId, confirm: true);
    } catch (_) {
      // 上报仅用于统计，不影响用户体验。
    } finally {
      client?.close();
    }
  }

  void _abortClaimState(String accountId, {required bool deleted}) {
    if (_disposed) return;
    if (deleted) {
      unawaited(onAccountRemoved(accountId));
      return;
    }
    _updateEntry(
      accountId,
      (e) => e.copyWith(claiming: false, clearClaimError: true),
    );
  }

  void _markAccountAuthRequired(String accountId) {
    _updateEntry(
      accountId,
      (e) => e.copyWith(
        touchStatus: WelfareTouchStatus.authRequired,
        balanceStatus: WelfareBalanceStatus.authRequired,
        clearDelivery: true,
        claiming: false,
        claimError: '账号凭据已失效，请重新登录后再领取。',
        claimErrorServerOrigin: false,
      ),
    );
  }

  Future<({bool ok, bool deleted, String? jwtDigest})> _verifyAccountAndJwt(
    String accountId, {
    String? expectedDigest,
  }) async {
    final accounts = await _dedupedAccounts();
    if (!accounts.any((a) => a.id == accountId)) {
      return (ok: false, deleted: true, jwtDigest: null);
    }
    final jwt = await accountStore.readJwtFor(accountId);
    if (jwt == null || jwt.trim().isEmpty) {
      return (ok: false, deleted: false, jwtDigest: null);
    }
    final digest = _digestJwt(jwt);
    if (expectedDigest != null && digest != expectedDigest) {
      return (ok: false, deleted: false, jwtDigest: digest);
    }
    return (ok: true, deleted: false, jwtDigest: digest);
  }

  static String _digestJwt(String jwt) =>
      sha256.convert(utf8.encode(jwt)).toString();

  Future<List<StoredAccount>> _dedupedAccounts() async {
    try {
      final raw = await accountStore.listAccounts();
      final seen = <String>{};
      final out = <StoredAccount>[];
      for (final acc in raw) {
        final id = acc.id.trim();
        if (id.isEmpty || !seen.add(id)) continue;
        out.add(acc);
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  MarketingDelivery? _pickDelivery(List<MarketingDelivery> deliveries) {
    final claimables = deliveries.where((d) => d.claimable);
    for (final d in claimables) {
      if (d.position == 'banner') return d;
    }
    for (final d in claimables) {
      if (d.position == 'popup') return d;
    }
    return null;
  }

  Future<MarketingApiClient> _clientFor(String accountId) async {
    final custom = clientBuilder;
    if (custom != null) return custom(accountId);
    // 测试环境默认传输只放行回环地址：测试不得带测试凭据访问官方服务。
    final origin = originProvider();
    if (!directOriginAllowedByDefault(origin)) {
      return OfflineMarketingApiClient();
    }
    final osName = osNameProvider?.call() ?? 'unknown';
    final osVer = await _safeFact(osVersionProvider);
    final tz = await _safeFact(clientTimezoneProvider);
    return MarketingApiClient(
      origin: origin,
      jwtProvider: () => accountStore.readJwtFor(accountId),
      deviceMid: await deviceMidProvider(),
      locale: _normalizeLocale(localeProvider()),
      appVersion: await appVersionProvider(),
      platform: platformProvider(),
      osName: osName,
      osVersion: '$osName $osVer',
      clientTimezone: tz,
    );
  }

  static Future<String> _safeFact(Future<String> Function()? provider) async {
    try {
      final v = await provider?.call();
      if (v != null && v.trim().isNotEmpty) return v.trim();
    } catch (_) {}
    return 'unknown';
  }

  static String _normalizeLocale(String raw) =>
      raw.toLowerCase().startsWith('en') ? 'en-US' : 'zh-CN';

  void _updateEntry(
    String accountId,
    WelfareAccountEntry Function(WelfareAccountEntry current) update,
  ) {
    if (_disposed) return;
    final idx = _entries.indexWhere((e) => e.account.id == accountId);
    if (idx < 0) return;
    final next = List<WelfareAccountEntry>.of(_entries);
    next[idx] = update(next[idx]);
    _entries = next;
    notifyListeners();
  }
}
