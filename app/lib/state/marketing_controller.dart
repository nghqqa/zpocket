import 'dart:async';

import 'package:flutter/foundation.dart';

import '../transport/marketing_client.dart';
import '../transport/relay_v2.dart' show RelayV2AuthRequired;
import 'marketing_offline_client.dart';

/// 卡面错误行的呈现分类（UI 据此选文案）。
enum MarketingClaimError {
  /// 服务端明确拒绝（文案透传，卡保留可重试）。
  server,

  /// 凭据缺失——本地文案引导重登，卡保留。
  authRequired,

  /// 传输异常：请求结果未知——卡保留可重试。
  uncertain,

  /// 验证码配置/执行失败或服务端拒绝 proof；重新验证后可手动重试。
  verification,
}

/// 打开官方阿里云验证并返回本次一次性 proof；null=用户取消，不得发 claim。
typedef MarketingCaptchaLauncher = Future<MarketingCaptchaProof?> Function(
  MarketingCaptchaConfig config,
);

/// 首页领取卡状态机（经对抗审查修复批全面加固）。
///
/// 点「领取」=在本机完成官方验证码并提交一次领取（此前的纯
/// 提醒形态已被取代）。拉投放与领取请求上报的版本串/来源头见
/// MarketingApiClient。
///
/// 拉取调度（经审查修复）：
/// - 触发点=冷启动一次+卡片挂载 ensurePulled（经 AppStateScope 通知，
///   频率高）+下拉/顶栏刷新 force——**失败退避**（30s 起指数翻倍封顶
///   10min，成功即重置）挡住通知频率的重试风暴；账号 id 读取 60s 节流
///   缓存（每次 AppState 通知不再做两次 Keystore 往返）；账号变更经
///   [onAccountChanged] 显式失效缓存立即重拉。
/// - 每账号每会话成功一次；无后台轮询（电量红线）。
/// - 拉取失败保旧卡（SWR），但**跨账号的旧卡在拉取前即清**（B 会话不得
///   展示 A 的投放），且 10 分钟无成功按官方
///   marketingTouchController.ts:190-198 语义收卡。
/// - 关闭的上报为 fire-and-forget（官方同款）——不阻塞结果反馈；
/// - suppress 按 `accountId:campaignId` 键控（跨账号不串）。
///
/// 领取语义（官方 marketingTouchController 对齐+审查 M3///）：
/// - claim 入口清一次性通知字段（防上次残留串台）；
/// - claim 前校验当前账号=卡片账号，不一致清卡放弃（跨账号守卫）；
/// - claim 在途的迟到拉取换卡不影响收尾——只清当初点击的那张
///   （identical 判定）；
/// - 成功/关闭的上报为 fire-and-forget（官方同款）——不阻塞结果反馈；
class MarketingController extends ChangeNotifier {
  /// 失败退避起点。
  static const backoffInitial = Duration(seconds: 30);

  /// 失败退避封顶（官方生产轮询间隔量级）。
  static const backoffMax = Duration(minutes: 10);

  /// 账号 id 读取节流间隔（Keystore 往返成本）。
  static const accountRecheckInterval = Duration(seconds: 60);

  /// 无成功拉取的旧卡保留上限（官方 600s 同款）。
  static const staleCardTtl = Duration(minutes: 10);

  final Future<String?> Function() accountIdProvider;
  final Future<String?> Function(String accountId) jwtProvider;

  /// 归属账号显示名（可选注入；备注名优先，与顶栏账号标签同口径）。卡面
  /// 写明这份福利归哪个账号——卡片跟的是「当前账号」（手机直连官方服务
  /// 领取），顶栏显示的是电脑所绑账号，两者可以不同。未注入＝卡面不显示
  /// 归属行。
  final Future<String?> Function(String accountId)? accountLabelProvider;
  final Future<String> Function() deviceMidProvider;
  final String Function() localeProvider;
  final Future<String> Function() appVersionProvider;
  final String Function() platformProvider;
  final Uri Function() originProvider;
  final bool Function()? enabledProvider;

  /// 网络客户端注入缝（与福利中心同形）：测试注入假客户端；未注入时生产
  /// 直连官方服务，flutter test 环境则为零网络客户端。
  final Future<MarketingApiClient> Function(String accountId)? clientBuilder;

  bool get isEnabled => enabledProvider?.call() ?? true;

  /// 总开关关闭纪元：关闭时递增，作废所有在飞拉取/领取回包。
  int _featureGen = 0;

  /// 可注入时钟（退避测试）。
  @visibleForTesting
  DateTime Function() clock;

  MarketingController({
    required this.accountIdProvider,
    required this.jwtProvider,
    required this.deviceMidProvider,
    required this.localeProvider,
    required this.appVersionProvider,
    required this.platformProvider,
    required this.originProvider,
    this.enabledProvider,
    this.accountLabelProvider,
    this.osNameProvider,
    this.osVersionProvider,
    this.clientTimezoneProvider,
    this.onClaimed,
    this.onDismissed,
    this.onUndoDismissed,
    this.clientBuilder,
    this.clock = _defaultClock,
  });

  /// 与福利中心通知台账联动的回调（领取/忽略/撤销时通知台账与通知栏同步停推/恢复）。
  void Function(String accountId, String campaignId)? onClaimed;
  void Function(String accountId, String campaignId)? onDismissed;
  void Function(String accountId, String campaignId)? onUndoDismissed;

  static DateTime _defaultClock() => DateTime.now();

  /// 当前展示的领取卡（null=不出卡）。
  MarketingCard? card;

  /// 当前卡的归属账号显示名：未注入解析器、尚未解析或账号已不在手机里
  /// 时为 null（卡面不显示归属行）。
  String? get cardAccountLabel {
    final current = card;
    if (current == null) return null;
    final label = _labelByAccount[current.accountId];
    return (label == null || label.isEmpty) ? null : label;
  }

  final _labelByAccount = <String, String?>{};

  /// 账号改名后让缓存的显示名失效并立即重解析（与顶栏账号标签同一步
  /// 刷新）；当前卡不属于这个账号时只清缓存。
  void invalidateAccountLabel(String accountId) {
    _labelByAccount.remove(accountId);
    if (card?.accountId != accountId) return;
    notifyListeners();
    unawaited(_resolveCardLabel(accountId));
  }

  /// 出卡时解析一次归属账号显示名；失败只是不显示归属行，不影响卡。
  Future<void> _resolveCardLabel(String accountId) async {
    final provider = accountLabelProvider;
    if (provider == null || _labelByAccount.containsKey(accountId)) return;
    String? label;
    try {
      label = (await provider(accountId))?.trim();
    } catch (_) {
      label = null;
    }
    _labelByAccount[accountId] = label;
    if (card?.accountId == accountId) notifyListeners();
  }

  /// 领取进行中（按钮转圈、防重复点击、拉取避让）。
  bool claiming = false;

  /// 拉取进行中（UI 不阻塞，仅诊断）。
  bool pulling = false;

  /// 卡面错误行（非终态失败；下次动作清空）。
  MarketingClaimError? errorKind;

  /// [MarketingClaimError.server] 的服务端文案（已翻译且已截断，可空）。
  String? serverErrorMessage;

  /// 成功领取的权益名（UI 弹一次性 snackbar 后置回 null）。
  List<String>? lastClaimedNames;

  /// 终态失败文案（UI 弹一次性 snackbar 后置回 null；空串=用本地兜底）。
  String? lastTerminalMessage;

  /// 收起态（早前批次，用户拍板「我现在不想领想晚点
  /// 领」）：键=账号+投放（见 [_key]）——**campaign 级延期语义**：同投放
  /// 跨 force 拉取/中间换投放后再投同 campaign 均保持收起（同一活动不
  /// 反复打扰）；换账号（键含账号）或重启回展开；会话级视图态不落盘
  /// 不上报（既非确认也非取消，官方无此概念）。与 dismiss 互不影响：
  /// dismiss 走 suppress+cancel 上报。
  String? _collapsedKey;

  /// 当前在展卡是否处于收起态。
  bool get isCollapsed {
    final current = card;
    return current != null &&
        _collapsedKey == _key(current.accountId, current.delivery.campaignId);
  }

  /// 收起[expected]这张卡（仅视图态；claiming 中禁用——与 UI 禁用同
  /// 口径；identical 校验防陈旧点击打到换卡后的新投放，审查发现）。
  void collapse(MarketingCard expected) {
    final current = card;
    if (current == null || claiming || !identical(current, expected)) return;
    _collapsedKey = _key(current.accountId, current.delivery.campaignId);
    notifyListeners();
  }

  /// 展开当前卡（claiming 中也允许——展开后三钮全禁用，安全且对称
  /// 口径留痕：收起防跳变、展开无副作用）。
  void expand() {
    if (_collapsedKey == null) return;
    _collapsedKey = null;
    notifyListeners();
  }

  /// 会话内抑制：键=[_key]（账号+投放，长度前缀编码——见 [_key]；用户
  /// 关闭后该账号本会话不再打扰；不落盘——重启后若服务端仍投则再提醒）。
  final Set<String> _suppressed = <String>{};

  /// 每账号每会话已成功拉取过一次的账号集合。
  final Set<String> _pulledAccounts = <String>{};

  DateTime _nextAttemptAfter = DateTime.fromMillisecondsSinceEpoch(0);
  Duration _backoff = backoffInitial;
  DateTime _lastSuccessAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// 领取请求来源头所需的设备事实：操作系统名、系统版本串、
  /// IANA 时区，由 AppState 注入；读不到时各回 unknown，不阻断领取。
  String Function()? osNameProvider;
  Future<String> Function()? osVersionProvider;
  Future<String> Function()? clientTimezoneProvider;

  Future<String> _fact(Future<String> Function()? provider) async {
    try {
      final value = await provider?.call();
      if (value != null && value.trim().isNotEmpty) return value.trim();
    } catch (_) {
      // 读不到设备事实不阻断领取，用占位值继续。
    }
    return 'unknown';
  }

  // 账号缓存（审查发现：避免每次 AppState 通知两次 Keystore 读）。
  String? _cachedAccountId;
  bool _cachedAccountValid = false;
  DateTime _accountReadAt = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void>? _inFlight;
  int? _inFlightGen;
  bool _pendingForce = false;

  /// 拉取入口（并发合并；在飞期间到达的 force 记待办，完成后重跑——
  /// 审查发现：force 不被普通在飞吸收；关闭再开切换代数时不复用旧代挂起任务）。
  Future<void> pull({bool force = false}) {
    if (!isEnabled) {
      _pendingForce = false;
      return Future<void>.value();
    }
    final running = _inFlight;
    if (running != null && _inFlightGen == _featureGen) {
      if (force) _pendingForce = true;
      return running;
    }
    final gen = _featureGen;
    late final Future<void> task;
    task = _pull(force: force, gen: gen).whenComplete(() {
      if (identical(_inFlight, task)) {
        _inFlight = null;
        _inFlightGen = null;
      }
      if (gen == _featureGen) {
        if (_pendingForce && isEnabled) {
          _pendingForce = false;
          unawaited(pull(force: true));
        } else {
          _pendingForce = false;
        }
      }
    });
    _inFlight = task;
    _inFlightGen = gen;
    return task;
  }

  /// 关闭福利总开关时立刻作废在飞拉取/领取并清空卡片与通知字段。
  void resetForDisabled() {
    _featureGen++;
    _inFlight = null;
    _inFlightGen = null;
    _pendingForce = false;
    card = null;
    claiming = false;
    pulling = false;
    errorKind = null;
    serverErrorMessage = null;
    lastClaimedNames = null;
    lastTerminalMessage = null;
    _collapsedKey = null;
    _lastDismissed = null;
    _pulledAccounts.clear();
    _nextAttemptAfter = DateTime.fromMillisecondsSinceEpoch(0);
    _backoff = backoffInitial;
    notifyListeners();
  }

  /// 开启福利总开关时清除旧拉取记忆与退避，允许立即重新拉取。
  void onFeatureEnabled() {
    _pulledAccounts.clear();
    _cachedAccountValid = false;
    _nextAttemptAfter = DateTime.fromMillisecondsSinceEpoch(0);
    _backoff = backoffInitial;
    notifyListeners();
  }

  /// 卡片挂载时的轻量入口：退避/每账号闸/60s 账号节流内零成本跳过。
  Future<void> ensurePulled() => pull(force: false);

  /// 账号变更钩子（AccountStore save/setLastUsed/removeAccount 后由
  /// AppState 调用）：失效账号缓存与退避，触发立即重拉。
  void onAccountChanged() {
    _cachedAccountValid = false;
    _nextAttemptAfter = DateTime.fromMillisecondsSinceEpoch(0);
    notifyListeners();
  }

  Future<String?> _resolveAccount({bool fresh = false}) async {
    final now = clock();
    if (!fresh &&
        _cachedAccountValid &&
        now.difference(_accountReadAt) < accountRecheckInterval) {
      return _cachedAccountId;
    }
    try {
      _cachedAccountId = await accountIdProvider();
      _cachedAccountValid = true;
      _accountReadAt = now;
    } catch (_) {
      // Keystore 读异常（华为机型不罕见）：保旧值，退避由 pull 兜。
    }
    return _cachedAccountId;
  }

  Future<void> _pull({required bool force, required int gen}) async {
    if (!isEnabled || gen != _featureGen) return;
    if (claiming) return; // claiming 中不拉取。
    final now = clock();
    // 失败退避闸（force 绕过——下拉/顶栏刷新语义）。
    if (!force && now.isBefore(_nextAttemptAfter)) return;
    final accountId = await _resolveAccount(fresh: force);
    if (!isEnabled || gen != _featureGen) return;
    if (accountId == null || accountId.isEmpty) {
      // 无账号（未登录）——清卡静默。
      if (card != null) {
        card = null;
        notifyListeners();
      }
      return;
    }
    // 跨账号陈旧卡：拉取前即清（B 会话不得留 A 的卡——审查发现）。
    if (card != null && card!.accountId != accountId) {
      card = null;
      errorKind = null;
      serverErrorMessage = null;
      notifyListeners();
    }
    if (!force && _pulledAccounts.contains(accountId)) return;
    pulling = true;
    notifyListeners();
    MarketingApiClient? client;
    var succeeded = false;
    try {
      client = await _clientFor(accountId);
      if (!isEnabled || gen != _featureGen) return;
      // marketing-diag-1：拉取起点（账号哈希前 8 位，无 PII）。
      // ignore: avoid_print
      print(
        '[marketing] pull 发起 acc=${accountId.hashCode.toRadixString(16).padLeft(8, '0')}',
      );
      final snapshot = await client.touch();
      if (!isEnabled || gen != _featureGen) return;
      succeeded = true;
      // ignore: avoid_print
      print(
        '[marketing] pull 成功 candidates=${snapshot.deliveries.where((d) => d.claimable).length} '
        'suppressed=${_suppressed.length}',
      );
      _pulledAccounts.add(accountId);
      // SWR 语义：拉到新快照才换卡（在途失败保旧卡）。
      final candidates = snapshot.deliveries
          .where(
            (d) =>
                d.claimable &&
                !_suppressed.contains(_key(accountId, d.campaignId)),
          )
          .toList();
      // banner 优先（带图资产概率最高），其次 popup；官方按
      // resource_position 去重已保证各至多一条。
      MarketingDelivery? chosen;
      for (final d in candidates) {
        if (d.position == 'banner') {
          chosen = d;
          break;
        }
      }
      if (chosen == null) {
        for (final d in candidates) {
          if (d.position == 'popup') {
            chosen = d;
            break;
          }
        }
      }
      if (chosen == null) {
        card = null;
      } else {
        // 同 campaign 重选不清错误提示。
        final sameCampaign =
            card != null && card!.delivery.campaignId == chosen.campaignId;
        if (!sameCampaign) {
          errorKind = null;
          serverErrorMessage = null;
        }
        card = MarketingCard(accountId: accountId, delivery: chosen);
        unawaited(_resolveCardLabel(accountId));
      }
    } on RelayV2AuthRequired {
      // 凭据缺失/失效：不出卡不报错（账号管理有自己的引导）。
      // ignore: avoid_print
      print('[marketing] pull 失败=AuthRequired');
    } on MarketingUnavailable catch (e) {
      // 增益面：静默保旧卡（marketing-diag-1：失败原因上 logcat）。
      // ignore: avoid_print
      print('[marketing] pull 失败=$e');
    } catch (e) {
      // 未知异常同静默——首页永不因营销卡抛错（含 provider 抛错，
      // 审查发现：不得让 pulling 卡死或异常裸奔）。
      // ignore: avoid_print
      print('[marketing] pull 未知异常=$e');
    } finally {
      client?.close();
      if (!isEnabled || gen != _featureGen) {
        if (!isEnabled) {
          pulling = false;
          notifyListeners();
        }
      } else {
        pulling = false;
        if (succeeded) {
          _backoff = backoffInitial;
          _lastSuccessAt = now;
          notifyListeners();
        } else {
          // 失败退避：30s 起指数翻倍封顶 10min（成功重置）。
          _nextAttemptAfter = now.add(_backoff);
          _backoff = Duration(
            milliseconds: (_backoff.inMilliseconds * 2).clamp(
              0,
              backoffMax.inMilliseconds,
            ),
          );
          // 官方 10min 无成功收卡语义（审查发现）。
          if (card != null &&
              _lastSuccessAt.millisecondsSinceEpoch > 0 &&
              now.difference(_lastSuccessAt) > staleCardTtl) {
            card = null;
            errorKind = null;
            serverErrorMessage = null;
          }
          notifyListeners();
        }
      }
    }
  }

  /// claim 账号读取超时（审查发现；测试可注入缩短）。
  @visibleForTesting
  Duration claimAccountReadTimeout = const Duration(seconds: 8);

  /// claim 放弃收尾：仅在在展卡仍是原卡时清卡；账号不符/读取超时共用。
  void _abortClaim(MarketingCard current) {
    if (identical(card, current)) {
      card = null;
      errorKind = null;
      serverErrorMessage = null;
    }
    claiming = false;
    notifyListeners();
  }

  /// 验证前后各做一次真实账号核对；任何 await 都可能跨账号切换。
  Future<bool> _claimAccountMatches(MarketingCard current, int gen) async {
    final String? accountId;
    try {
      accountId = await _resolveAccount(fresh: true)
          .timeout(claimAccountReadTimeout);
    } on TimeoutException {
      if (!isEnabled || gen != _featureGen) return false;
      _abortClaim(current);
      return false;
    }
    if (!isEnabled || gen != _featureGen) return false;
    if (accountId == null || accountId != current.accountId) {
      _abortClaim(current);
      return false;
    }
    return true;
  }

  /// 验证页自身为 120s；控制器多留 5s 让页面正常取消与返回。
  @visibleForTesting
  Duration claimVerificationTimeout = const Duration(seconds: 125);

  /// 执行领取（卡片按钮）：先完成官方阿里云验证，再提交一次 claim。
  /// null proof=用户取消；任何配置/验证/账号守卫失败都不得裸发。
  Future<void> claim({
    MarketingCard? expected,
    MarketingCaptchaLauncher? captchaLauncher,
  }) async {
    if (!isEnabled) return;
    final gen = _featureGen;
    final current = card;
    if (current == null || claiming) return;
    if (expected != null && !identical(current, expected)) return;
    final planId = current.delivery.claimPlanId;
    if (planId == null || planId.isEmpty) return;
    // 入口清一次性通知字段，防上次残留跨挂载/跨投放串台。
    lastClaimedNames = null;
    lastTerminalMessage = null;
    if (isCollapsed) expand();
    claiming = true;
    errorKind = null;
    serverErrorMessage = null;
    notifyListeners();
    if (!await _claimAccountMatches(current, gen)) return;
    if (!isEnabled || gen != _featureGen) return;
    if (captchaLauncher == null) {
      errorKind = MarketingClaimError.verification;
      claiming = false;
      notifyListeners();
      return;
    }
    MarketingApiClient? client;
    var submitted = false;
    var stage = 'config';
    try {
      client = await _clientFor(current.accountId);
      if (!isEnabled || gen != _featureGen) return;
      final config = await client.captchaConfig();
      if (!isEnabled || gen != _featureGen) return;
      // 真机取证打点（marketing-native-captcha-2）：只记阶段/业务码/长度
      // 与服务端已本地化文案，不记 proof/令牌。
      // ignore: avoid_print
      print('[marketing] claim 验证配置就绪 region=${config.region}');
      stage = 'verify';
      if (!identical(card, current)) return;
      final proof = await captchaLauncher(
        config,
      ).timeout(claimVerificationTimeout);
      if (!isEnabled || gen != _featureGen) return;
      // 用户主动取消不是错误，也不能发 claim。
      if (proof == null || proof.verifyParam.trim().isEmpty) {
        // ignore: avoid_print
        print('[marketing] claim 验证取消/无 proof——不提交');
        return;
      }
      // 验证结束后重新核对卡、总开关与账号，防止长 await 期间上下文变化或停用。
      if (!isEnabled || gen != _featureGen) return;
      if (!identical(card, current)) return;
      if (!await _claimAccountMatches(current, gen)) return;
      if (!isEnabled || gen != _featureGen) return;
      submitted = true;
      stage = 'submit';
      final result = await client.claim(
        planId,
        captchaVerifyParam: proof.verifyParam,
        captchaRegion: proof.region,
      );
      if (!isEnabled || gen != _featureGen) return;
      // ignore: avoid_print
      print(
        '[marketing] claim 返回 success=${result.success} '
        'code=${result.code} terminal=${result.terminal} '
        '权益=${result.entitlements.map((e) => e.showName).toList()} '
        '文案=${result.message}',
      );
      if (result.success) {
        lastClaimedNames = [
          for (final e in result.entitlements)
            if (e.showName.isNotEmpty) e.showName,
        ];
        _finish(current, reportConfirm: true);
      } else if (result.terminal) {
        lastTerminalMessage = result.message;
        _finish(current, reportConfirm: false);
      } else {
        errorKind = MarketingClaimError.server;
        serverErrorMessage = result.message;
        claiming = false;
        notifyListeners();
      }
    } on TimeoutException {
      if (!isEnabled || gen != _featureGen) return;
      // ignore: avoid_print
      print('[marketing] claim 阶段=$stage 超时');
      errorKind = MarketingClaimError.verification;
      notifyListeners();
    } on MarketingCaptchaRejected catch (e) {
      if (!isEnabled || gen != _featureGen) return;
      // ignore: avoid_print
      print(
        '[marketing] claim 验证被拒 http=${e.httpStatus} '
        'code=${e.code} 文案=${e.message}',
      );
      errorKind = MarketingClaimError.verification;
      serverErrorMessage = e.message;
      notifyListeners();
    } on MarketingClaimRejected catch (e) {
      if (!isEnabled || gen != _featureGen) return;
      // 服务端明确拒绝（已读业务信封）：终态码收卡，其余卡面可重试——
      // 与 2xx 信封内的 code 分支同口径，不误报「结果未知」。
      // ignore: avoid_print
      print(
        '[marketing] claim 被服务端拒绝 http=${e.httpStatus} '
        'code=${e.code} 文案=${e.message}',
      );
      if (MarketingApiClient.terminalClaimCodes.contains(e.code)) {
        lastTerminalMessage = e.message;
        _finish(current, reportConfirm: false);
      } else {
        errorKind = MarketingClaimError.server;
        serverErrorMessage = e.message;
        notifyListeners();
      }
    } on RelayV2AuthRequired {
      if (!isEnabled || gen != _featureGen) return;
      errorKind = MarketingClaimError.authRequired;
      notifyListeners();
    } on MarketingUnavailable catch (e) {
      if (!isEnabled || gen != _featureGen) return;
      // ignore: avoid_print
      print('[marketing] claim 不可用 submitted=$submitted 阶段=$stage $e');
      // 配置/验证阶段尚未提交，不得误报「领取结果未知」。
      errorKind = submitted
          ? MarketingClaimError.uncertain
          : MarketingClaimError.verification;
      notifyListeners();
    } catch (e) {
      if (!isEnabled || gen != _featureGen) return;
      // ignore: avoid_print
      print('[marketing] claim 未知异常 submitted=$submitted 阶段=$stage $e');
      errorKind = submitted
          ? MarketingClaimError.uncertain
          : MarketingClaimError.verification;
      notifyListeners();
    } finally {
      client?.close();
      if (gen == _featureGen) {
        claiming = false;
        notifyListeners();
      }
    }
  }

  /// 最近一次 dismiss 的快照（撤销用——审查发现：X 误触不可逆代价）。
  MarketingCard? _lastDismissed;

  /// 用户主动关闭卡片。
  Future<void> dismiss(MarketingCard expected) async {
    if (!isEnabled) return;
    final current = card;
    // identical 校验防陈旧点击 suppress/上报错投放（审查发现）。
    if (current == null || claiming || !identical(current, expected)) return;
    _suppressed.add(_key(current.accountId, current.delivery.campaignId));
    _lastDismissed = current;
    card = null;
    errorKind = null;
    serverErrorMessage = null;
    notifyListeners();
    onDismissed?.call(current.accountId, current.delivery.campaignId);
    unawaited(_report(current, confirm: false));
  }

  /// 撤销最近一次 dismiss（SnackBar 动作）：恢复卡片并解除本会话抑制。
  /// cancel 上报已发出、不补发 confirm——分析数据容忍单向误差（决策记录
  /// 留痕）；若期间已换账号/出新卡则不恢复（只解除抑制，等下次拉取）。
  void undoDismiss() {
    if (!isEnabled) return;
    final last = _lastDismissed;
    if (last == null) return;
    _lastDismissed = null;
    _suppressed.remove(_key(last.accountId, last.delivery.campaignId));
    if (card == null && !claiming) {
      card = last;
      errorKind = null;
      serverErrorMessage = null;
    }
    onUndoDismissed?.call(last.accountId, last.delivery.campaignId);
    notifyListeners();
  }

  /// 从福利中心领取/忽略后同步首页卡状态，防止回首页卡面仍残留。
  void markClaimedExternally(String accountId, String campaignId) {
    _suppressed.add(_key(accountId, campaignId));
    if (_lastDismissed?.accountId == accountId &&
        _lastDismissed?.delivery.campaignId == campaignId) {
      _lastDismissed = null;
    }
    final current = card;
    if (current != null &&
        current.accountId == accountId &&
        current.delivery.campaignId == campaignId) {
      card = null;
      errorKind = null;
      serverErrorMessage = null;
      notifyListeners();
    }
  }

  void markDismissedExternally(String accountId, String campaignId) {
    markClaimedExternally(accountId, campaignId);
  }

  /// 收卡收尾：suppress+清卡（仅当在展卡仍是当初点击的那张：在途拉取
  /// 换出的新卡不得被吞）；上报 fire-and-forget（官方同款，不阻塞结果
  /// 反馈）。
  void _finish(MarketingCard current, {required bool reportConfirm}) {
    _suppressed.add(_key(current.accountId, current.delivery.campaignId));
    if (identical(card, current)) {
      card = null;
      errorKind = null;
      serverErrorMessage = null;
    }
    claiming = false;
    notifyListeners();
    if (reportConfirm) {
      onClaimed?.call(current.accountId, current.delivery.campaignId);
      unawaited(_report(current, confirm: true));
    }
  }

  Future<void> _report(MarketingCard current, {required bool confirm}) async {
    if (!isEnabled) return;
    try {
      final client = await _clientFor(current.accountId);
      if (!isEnabled) {
        client.close();
        return;
      }
      try {
        await client.reportAction(
          current.delivery.campaignId,
          confirm: confirm,
        );
      } finally {
        client.close();
      }
    } catch (_) {
      // 分析上报失败不影响任何用户可见行为（官方 fire-and-forget）。
    }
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
    return MarketingApiClient(
      origin: origin,
      jwtProvider: () => jwtProvider(accountId),
      deviceMid: await deviceMidProvider(),
      locale: _normalizeLocale(localeProvider()),
      appVersion: await appVersionProvider(),
      platform: platformProvider(),
      // 领取请求的来源头设备事实；系统版本串与真机验证成功的
      // 形态一致=`<系统名> <Platform.operatingSystemVersion>`。
      osName: osName,
      osVersion: '$osName ${await _fact(osVersionProvider)}',
      clientTimezone: await _fact(clientTimezoneProvider),
    );
  }

  /// 官方 SUPPORTED_LOCALES 含 ja/ru/ko，本应用只有中英两档——
  /// 非英文一律报中文（服务端按此返回已翻译文案）。localeProvider 生产
  /// 接 L10n.resolvedLocale（仅 en-US/zh-CN 两值）；若未来接入原始系统
  /// locale 须先收窄此归一（审查发现 留痕）。
  static String _normalizeLocale(String raw) =>
      raw.toLowerCase().startsWith('en') ? 'en-US' : 'zh-CN';

  /// 键去歧义（早前批次 审查发现）：accountId/campaignId 均为服务端
  /// 可控任意串，`:` 拼接可造歧义键（u + a:b ≡ u:a + b）——长度前缀
  /// 编码无歧义；suppress 与收起共用本函数同步受益。
  static String _key(String accountId, String campaignId) =>
      '${accountId.length}:$accountId$campaignId';
}

/// 在展福利提醒卡：投放 + 归属账号（账号切换判定用）。
class MarketingCard {
  final String accountId;
  final MarketingDelivery delivery;
  const MarketingCard({required this.accountId, required this.delivery});
}
