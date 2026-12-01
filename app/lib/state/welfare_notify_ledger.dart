import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../core/l10n.dart';

/// 同一账号同一活动复推最小冷却间隔（避免打扰用户）。
const kWelfareReNotifyCooldown = Duration(hours: 4);

/// 同一账号同一活动最多推送次数，达到即停止复推。
const kWelfareMaxNotifyCount = 3;

/// 回前台 / 冷启动触发全账号福利检查的最小冷却间隔。
const kWelfareCheckCooldown = Duration(minutes: 30);

const _kMaxRecords = 200;
const _kMaxRecordAgeMs = 90 * 24 * 3600 * 1000;

/// 无歧义长度前缀键：`u` + `a:b` 与 `u:a` + `b` 不撞车。
String welfareLedgerKey(String accountId, String campaignId) =>
    '${accountId.length}:$accountId$campaignId';

/// 夜间免打扰窗口（23:00–07:59）：已有推送记录后夜间不再复推。
bool isWelfareQuietHour(DateTime localNow) =>
    localNow.hour >= 23 || localNow.hour < 8;

/// 单账号单活动的持久化通知状态记录（绝不保存 JWT 或其他敏感凭据）。
class WelfareCampaignRecord {
  const WelfareCampaignRecord({
    required this.accountId,
    required this.campaignId,
    required this.firstSeenAt,
    required this.lastNotifiedAt,
    required this.notifyCount,
    required this.dismissed,
    required this.claimed,
  });

  final String accountId;
  final String campaignId;
  final int firstSeenAt;
  final int lastNotifiedAt;
  final int notifyCount;
  final bool dismissed;
  final bool claimed;

  WelfareCampaignRecord copyWith({
    int? firstSeenAt,
    int? lastNotifiedAt,
    int? notifyCount,
    bool? dismissed,
    bool? claimed,
  }) => WelfareCampaignRecord(
    accountId: accountId,
    campaignId: campaignId,
    firstSeenAt: firstSeenAt ?? this.firstSeenAt,
    lastNotifiedAt: lastNotifiedAt ?? this.lastNotifiedAt,
    notifyCount: notifyCount ?? this.notifyCount,
    dismissed: dismissed ?? this.dismissed,
    claimed: claimed ?? this.claimed,
  );

  Map<String, dynamic> toJson() => {
    'accountId': accountId,
    'campaignId': campaignId,
    'firstSeenAt': firstSeenAt,
    'lastNotifiedAt': lastNotifiedAt,
    'notifyCount': notifyCount,
    'dismissed': dismissed,
    'claimed': claimed,
  };

  static WelfareCampaignRecord? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final accId = '${raw['accountId'] ?? ''}'.trim();
    final cmpId = '${raw['campaignId'] ?? ''}'.trim();
    if (accId.isEmpty || cmpId.isEmpty) return null;
    final first = (raw['firstSeenAt'] as num?)?.toInt() ?? 0;
    final last = (raw['lastNotifiedAt'] as num?)?.toInt() ?? 0;
    final count = (raw['notifyCount'] as num?)?.toInt() ?? 0;
    return WelfareCampaignRecord(
      accountId: accId,
      campaignId: cmpId,
      firstSeenAt: first < 0 ? 0 : first,
      lastNotifiedAt: last < 0 ? 0 : last,
      notifyCount: count < 0 ? 0 : count,
      dismissed: raw['dismissed'] == true,
      claimed: raw['claimed'] == true,
    );
  }
}

/// 一条可领取福利的候选通知项（供合并汇总决策使用）。
class WelfareClaimableCandidate {
  const WelfareClaimableCandidate({
    required this.accountId,
    required this.accountDisplayName,
    required this.campaignId,
    required this.campaignTitle,
  });

  final String accountId;
  final String accountDisplayName;
  final String campaignId;
  final String campaignTitle;
}

/// 福利推送决策结果。
class WelfareNotifyDecision {
  const WelfareNotifyDecision({
    required this.shouldPost,
    required this.shouldCancelStale,
    this.title = '',
    this.body = '',
    this.notifiedItems = const [],
  });

  final bool shouldPost;
  final bool shouldCancelStale;
  final String title;
  final String body;
  final List<WelfareClaimableCandidate> notifiedItems;
}

/// 纯函数决策：结合持久化台账、4 小时冷却、3 次上限、夜间免打扰与多账号合并规则。
WelfareNotifyDecision decideWelfareNotify({
  required List<WelfareClaimableCandidate> candidates,
  required WelfareNotifyStore store,
  required DateTime now,
  required bool allAccountsCheckedCleanly,
}) {
  final nowMs = now.millisecondsSinceEpoch;
  final quiet = isWelfareQuietHour(now);
  final seenAccounts = <String>{};
  final eligible = <WelfareClaimableCandidate>[];
  var hasPendingUndismissed = false;

  for (final c in candidates) {
    if (c.accountId.trim().isEmpty || c.campaignId.trim().isEmpty) continue;
    final rec = store.recordFor(c.accountId, c.campaignId);
    final isDone = rec != null && (rec.claimed || rec.dismissed);
    if (isDone) continue;
    hasPendingUndismissed = true;

    if (!seenAccounts.add(c.accountId)) continue;
    if (rec != null) {
      if (rec.notifyCount >= kWelfareMaxNotifyCount) continue;
      if (rec.notifyCount >= 1) {
        if (nowMs - rec.lastNotifiedAt <
            kWelfareReNotifyCooldown.inMilliseconds) {
          continue;
        }
        if (quiet) continue;
      }
    }
    eligible.add(c);
  }

  if (eligible.isEmpty) {
    return WelfareNotifyDecision(
      shouldPost: false,
      shouldCancelStale: allAccountsCheckedCleanly && !hasPendingUndismissed,
    );
  }

  if (eligible.length == 1) {
    final only = eligible.single;
    final campaignName = only.campaignTitle.trim();
    final body = campaignName.isNotEmpty
        ? '${only.accountDisplayName} · $campaignName'
        : '${only.accountDisplayName} · ${tr('有可领取的官方福利，点按前往福利中心')}';
    return WelfareNotifyDecision(
      shouldPost: true,
      shouldCancelStale: false,
      title: tr('官方福利待领取'),
      body: body,
      notifiedItems: List.unmodifiable(eligible),
    );
  }

  return WelfareNotifyDecision(
    shouldPost: true,
    shouldCancelStale: false,
    title: tr('有 ${eligible.length} 个账号有待领取福利'),
    body: tr('点按前往福利中心逐账号查看与领取'),
    notifiedItems: List.unmodifiable(eligible),
  );
}

/// 福利通知持久化台账（应用支持目录独立 JSON，原子写 + 写链串行）。
class WelfareNotifyStore {
  WelfareNotifyStore(this.baseDir, {int Function()? nowMs})
    : _nowMs = nowMs ?? _defaultNowMs,
      _persistEnabled = true;

  /// 纯内存模式（供 `testWidgets` 的 FakeAsync 域使用，避免真实磁盘 IO）。
  @visibleForTesting
  WelfareNotifyStore.inMemory({int Function()? nowMs})
    : baseDir = Directory.systemTemp,
      _nowMs = nowMs ?? _defaultNowMs,
      _persistEnabled = false;

  static Future<WelfareNotifyStore> createDefault() async {
    final dir = await getApplicationSupportDirectory();
    final root = Directory('${dir.path}${Platform.pathSeparator}notify');
    await root.create(recursive: true);
    return WelfareNotifyStore(root);
  }

  final Directory baseDir;
  final int Function() _nowMs;
  final bool _persistEnabled;
  static int _defaultNowMs() => DateTime.now().millisecondsSinceEpoch;

  File get _file => File(
    '${baseDir.path}${Platform.pathSeparator}welfare-notify-ledger.json',
  );

  final Map<String, WelfareCampaignRecord> _records = {};
  bool _loaded = false;
  bool _closing = false;
  Future<void> _writeChain = Future<void>.value();
  int _tmpSeq = 0;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    if (!_persistEnabled) return;
    try {
      if (!await _file.exists()) return;
      final raw = await _file.readAsString();
      if (raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final rawRecords = decoded['records'];
      if (rawRecords is! List) return;
      for (final item in rawRecords) {
        final rec = WelfareCampaignRecord.fromJson(item);
        if (rec != null) {
          _records[welfareLedgerKey(rec.accountId, rec.campaignId)] = rec;
        }
      }
      _prune(_nowMs());
    } catch (_) {
      // 读失败退回空台账，不阻塞启动与福利检测。
    }
  }

  WelfareCampaignRecord? recordFor(String accountId, String campaignId) =>
      _records[welfareLedgerKey(accountId, campaignId)];

  bool hasPendingUndismissed(
    Iterable<({String accountId, String campaignId})> activeCandidates,
  ) {
    for (final c in activeCandidates) {
      final rec = recordFor(c.accountId, c.campaignId);
      if (rec == null || (!rec.claimed && !rec.dismissed)) {
        return true;
      }
    }
    return false;
  }

  /// 是否仍有任意有效账号存在「已推送过但既未领取也未忽略」的活动记录。
  bool hasAnyUnresolvedNotified(Set<String> validAccountIds) =>
      _records.values.any(
        (r) =>
            validAccountIds.contains(r.accountId) &&
            r.notifyCount > 0 &&
            !r.claimed &&
            !r.dismissed,
      );

  void ensureSeen(String accountId, String campaignId, int nowMs) {
    final key = welfareLedgerKey(accountId, campaignId);
    if (_records.containsKey(key)) return;
    _records[key] = WelfareCampaignRecord(
      accountId: accountId,
      campaignId: campaignId,
      firstSeenAt: nowMs,
      lastNotifiedAt: 0,
      notifyCount: 0,
      dismissed: false,
      claimed: false,
    );
    _schedulePersist();
  }

  void recordNotified(List<WelfareClaimableCandidate> items, int nowMs) {
    if (items.isEmpty) return;
    for (final item in items) {
      final key = welfareLedgerKey(item.accountId, item.campaignId);
      final prev = _records[key];
      if (prev == null) {
        _records[key] = WelfareCampaignRecord(
          accountId: item.accountId,
          campaignId: item.campaignId,
          firstSeenAt: nowMs,
          lastNotifiedAt: nowMs,
          notifyCount: 1,
          dismissed: false,
          claimed: false,
        );
      } else {
        _records[key] = prev.copyWith(
          lastNotifiedAt: nowMs,
          notifyCount: prev.notifyCount + 1,
        );
      }
    }
    _prune(nowMs);
    _schedulePersist();
  }

  void markClaimed(String accountId, String campaignId, int nowMs) {
    final key = welfareLedgerKey(accountId, campaignId);
    final prev = _records[key];
    _records[key] = prev == null
        ? WelfareCampaignRecord(
            accountId: accountId,
            campaignId: campaignId,
            firstSeenAt: nowMs,
            lastNotifiedAt: 0,
            notifyCount: 0,
            dismissed: false,
            claimed: true,
          )
        : prev.copyWith(claimed: true);
    _schedulePersist();
  }

  void markDismissed(String accountId, String campaignId, int nowMs) {
    final key = welfareLedgerKey(accountId, campaignId);
    final prev = _records[key];
    _records[key] = prev == null
        ? WelfareCampaignRecord(
            accountId: accountId,
            campaignId: campaignId,
            firstSeenAt: nowMs,
            lastNotifiedAt: 0,
            notifyCount: 0,
            dismissed: true,
            claimed: false,
          )
        : prev.copyWith(dismissed: true);
    _schedulePersist();
  }

  void unmarkDismissed(String accountId, String campaignId) {
    final key = welfareLedgerKey(accountId, campaignId);
    final prev = _records[key];
    if (prev == null || !prev.dismissed) return;
    _records[key] = prev.copyWith(dismissed: false);
    _schedulePersist();
  }

  void removeAccount(String accountId) {
    final before = _records.length;
    _records.removeWhere((_, rec) => rec.accountId == accountId);
    if (_records.length != before) {
      _schedulePersist();
    }
  }

  void _prune(int nowMs) {
    _records.removeWhere(
      (_, rec) => nowMs - rec.firstSeenAt > _kMaxRecordAgeMs,
    );
    if (_records.length <= _kMaxRecords) return;
    final entries = _records.entries.toList()
      ..sort((a, b) => b.value.firstSeenAt.compareTo(a.value.firstSeenAt));
    _records
      ..clear()
      ..addEntries(entries.take(_kMaxRecords));
  }

  void _schedulePersist() {
    if (_closing || !_persistEnabled) return;
    unawaited(flush());
  }

  Future<void> flush() {
    if (_closing || !_persistEnabled) return _writeChain;
    final task = _writeChain.then((_) => _writeFile());
    _writeChain = task.then((_) {}, onError: (Object _) {});
    return task;
  }

  /// 等待在途写盘收尾并停止新排程（退出与测试清理必调，防 Windows 锁文件）。
  Future<void> close() async {
    _closing = true;
    await _writeChain;
  }

  Future<void> _writeFile() async {
    try {
      if (!await baseDir.exists()) {
        await baseDir.create(recursive: true);
      }
      _prune(_nowMs());
      final tmp = File('${_file.path}.${_tmpSeq++}.tmp');
      final payload = jsonEncode({
        'version': 1,
        'records': [for (final r in _records.values) r.toJson()],
      });
      await tmp.writeAsString(payload, flush: true);
      await tmp.rename(_file.path);
    } catch (_) {
      // 写失败不影响主流程与内存态。
    }
  }

  @visibleForTesting
  Future<void> debugDrainWrites() => _writeChain;
}
