import 'dart:async' show Completer, TimeoutException;
import 'dart:math';

import '../core/l10n.dart' show tr;
import '../transport/z_transport.dart' show AccountV2Profile, DeviceProfile;

/// 套餐「重置额度」纯逻辑（2026-10-26 用户："手机端现在是看不见重置的"）
/// ——桌面端 quota-reset 礼包的手机复刻（usage-stats 通道四方法已透出，
/// refs usageStatsService.ts:133-160）。
///
/// 官方语义（packages/shared coding-plan-reset.ts + bigmodelUsageQuotaProvider
/// :78-110）：状态含 5 小时/周两类可用机会（各带 expire_at）、最近使用
/// 历史；使用=消耗一次机会立即重置对应窗口额度（幂等键防重）；机会=
/// 向服务端申领新礼包（服务端有冷却 next_try_at）。
/// 文案逐字对齐官方 zh-CN.ts:4228-4260。

/// 状态快照（getCodingPlanResetStatus 的手机侧模型）。
class CodingPlanResetStatus {
  /// 可用机会的过期时刻（毫秒 epoch）。
  final List<int> fiveHourExpireAts;
  final List<int> weekExpireAts;

  /// 服务端 latest_{five_hour,week}_reset_history.used_at（毫秒），无历史为
  /// null。核销对账用：与点击前的读数不同即上一次核销已生效。
  final int? latestFiveHourUsedAt;
  final int? latestWeekUsedAt;

  const CodingPlanResetStatus({
    required this.fiveHourExpireAts,
    required this.weekExpireAts,
    this.latestFiveHourUsedAt,
    this.latestWeekUsedAt,
  });

  int get fiveHourCount => fiveHourExpireAts.length;
  int get weekCount => weekExpireAts.length;
  int get totalCount => fiveHourCount + weekCount;
  bool get hasAny => totalCount > 0;

  List<int> expireAtsOf(String resetType) =>
      resetType == 'WEEK' ? weekExpireAts : fiveHourExpireAts;

  int? usedAtOf(String resetType) =>
      resetType == 'WEEK' ? latestWeekUsedAt : latestFiveHourUsedAt;

  /// 两类里最早过期的时刻（无机会为 null）。
  int? get soonestExpireAt {
    final all = [...fiveHourExpireAts, ...weekExpireAts];
    if (all.isEmpty) return null;
    return all.reduce((a, b) => a < b ? a : b);
  }

  /// 通道载荷 → 模型。服务层把 snake_case 映射成 camel 后经通道序列化
  /// （usageStatsService 透传 provider 的 camel 快照）：键为
  /// availableFiveHourResets/availableWeekResets，元素 {expireAt: ms}；
  /// 历史为 latestFiveHourResetHistory/latestWeekResetHistory {usedAt: ms}。
  /// 形状不符按空处理（徽标不显示，比崩溃诚实）。未读位不消费。
  static CodingPlanResetStatus parse(Map<String, dynamic> data) {
    List<int> expireAts(String key) {
      final raw = data[key];
      if (raw is! List) return const [];
      return [
        for (final e in raw)
          if (e is Map && e['expireAt'] is num) (e['expireAt'] as num).toInt(),
      ];
    }

    int? usedAt(String key) {
      final history = data[key];
      return history is Map && history['usedAt'] is num
          ? (history['usedAt'] as num).toInt()
          : null;
    }

    return CodingPlanResetStatus(
      fiveHourExpireAts: expireAts('availableFiveHourResets'),
      weekExpireAts: expireAts('availableWeekResets'),
      latestFiveHourUsedAt: usedAt('latestFiveHourResetHistory'),
      latestWeekUsedAt: usedAt('latestWeekResetHistory'),
    );
  }
}

/// 倒计时人话（官方 codingPlan.quotaReset.countdown.* 四档措辞逐字）。
String formatResetCountdown(int remainingSeconds) {
  final s = remainingSeconds < 0 ? 0 : remainingSeconds;
  final days = s ~/ 86400;
  final hours = (s % 86400) ~/ 3600;
  final minutes = (s % 3600) ~/ 60;
  final seconds = s % 60;
  if (days > 0) {
    return hours > 0 ? '$days 天 $hours 小时' : '$days 天';
  }
  if (hours > 0) {
    return minutes > 0 ? '$hours 小时 $minutes 分' : '$hours 小时';
  }
  if (minutes > 0) {
    return '$minutes 分 $seconds 秒';
  }
  return '$seconds 秒';
}

/// 徽标文案：官方多机会用 openDialog 固定句「获得{count}次重置额度」，
/// 单机会用 opportunity 句「{count} 次重置额度」+「剩余 {time}」。
/// 只计未过期的机会（官方：机会过期后立即隐藏）。
String resetBadgeLabel(CodingPlanResetStatus status, DateTime now) {
  final usable = usableResetExpireAts(
    [...status.fiveHourExpireAts, ...status.weekExpireAts],
    now,
  );
  if (usable.isEmpty) return '';
  if (usable.length > 1) return '获得${usable.length}次重置额度';
  final soonest = usable.reduce((a, b) => a < b ? a : b);
  final remaining = (soonest - now.millisecondsSinceEpoch) ~/ 1000;
  // 倒计时片段拼接前先 tr（pattern 锚点夹在串中间、
  // 占位不递归——预译后整串由 custom pattern 译出）。
  return '${usable.length} 次重置额度 · 剩余 ${tr(formatResetCountdown(remaining))}';
}

/// 弹层行副标题：{count} 次 · 最快 {time}后过期（官方 itemCount/
/// expiresInSoonest）。只计未过期的机会。
String resetRowSubtitle(List<int> expireAts, DateTime now) {
  final usable = usableResetExpireAts(expireAts, now);
  if (usable.isEmpty) return '0 次';
  final soonest = usable.reduce((a, b) => a < b ? a : b);
  final remaining = (soonest - now.millisecondsSinceEpoch) ~/ 1000;
  return '${usable.length} 次 · 最快 ${tr(formatResetCountdown(remaining))}后过期';
}

/// 重置确认框的防连点窗口（官方同款 500ms）：行内「重置」的连点第二下
/// 可能落在刚弹出的确认框按钮上，直接核销一张不可撤回的机会。
///
/// 用真实时钟判定；widget 测试里的 pump 不推进真实时间，而机器负载高时
/// 两次 pump 之间可能超过窗口——测试按需把它设为零或更长。
Duration resetConfirmGuardWindow = const Duration(milliseconds: 500);

/// 幂等键：纯 UUIDv4（官方 createIdempotencyKey 同构，36 字符小写）。
///
/// 服务端按 UUID 校验这个字段。这里曾在 UUID 后再拼一段 base36 时间戳
/// （45 字符），桌面端日志实证带后缀的 POST /opportunity 与 /use 一律
/// 被服务端拒绝（400 / code 3001 参数错误），而同鉴权的 GET /status
/// 正常——手机端从此申领不到新机会、也核销不了已有机会。
String createResetIdempotencyKey(Random random) {
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
      '${hex.substring(20)}';
}

/// 未过期的机会（expireAt 晚于当前）。快照有 60s 缓存，弹层停留期间
/// 机会可能到期——过期的机会不得再核销（官方「是否仍可核销」同口径）。
List<int> usableResetExpireAts(Iterable<int> expireAts, DateTime now) =>
    expireAts.where((e) => e > now.millisecondsSinceEpoch).toList();

int usableResetCount(Iterable<int> expireAts, DateTime now) =>
    usableResetExpireAts(expireAts, now).length;

/// 通道原始快照里某一类未过期机会的数量（直接吃原始 Map 的入口用）。
int usableResetCountIn(
  Map<String, dynamic>? raw,
  String resetType,
  DateTime now,
) => raw == null
    ? 0
    : usableResetCount(
        CodingPlanResetStatus.parse(raw).expireAtsOf(resetType),
        now,
      );

/// 用量页确认框标题（中文原文）：数字开头的窗口名前留空格。英文由词表
/// 整句翻译，不拼半句译文。
String resetConfirmTitle(String typeLabel) => typeLabel.startsWith(RegExp(r'\d'))
    ? '重置 $typeLabel？'
    : '重置$typeLabel？';

/// 服务端业务码：通道错误信息形如 coding_plan_reset_api_error:3001。
/// 取不到返回 null（网络/超时/本地拒绝等）。
int? resetApiErrorCode(Object error) {
  final match = RegExp(r'coding_plan_reset_api_error:(\d+)').firstMatch('$error');
  return match == null ? null : int.parse(match.group(1)!);
}

/// 核销/申领失败原因的人话（完整句子，可直接上屏；码表对齐官方
/// coding-plan-quota-reset-ui.md 错误处理表）。原始错误串只进日志。
String resetFailureHint(Object error) {
  if (error is TimeoutException) {
    return '重置请求超时，请检查网络后重试';
  }
  final text = '$error';
  if (text.contains('coding_plan_reset_opportunity_throttled')) {
    return '操作太频繁，请稍后再试';
  }
  if (text.contains('coding_plan_reset_invalid_idempotency_key')) {
    return '重置请求编号无效，请重试';
  }
  if (text.contains('coding_plan_reset_account_access_required') ||
      text.contains('coding_plan_reset_zcode_jwt_required') ||
      text.contains('coding_plan_reset_maas_jwt_required')) {
    return '电脑端未登录编程套餐账号，请先在电脑端登录后重试';
  }
  if (text.contains('no_bigmodel_api_key')) {
    return '电脑端没有可用的编程套餐账号';
  }
  switch (resetApiErrorCode(error)) {
    case 3001:
      return '服务端拒绝了本次重置，请下拉刷新额度后重试；仍失败请在电脑端确认套餐登录状态';
    case 3002:
      return '操作太频繁，请稍后再试';
    case 3101:
      return '当前账号没有可重置的编程套餐，请到电脑端确认套餐状态';
    case 401:
      return '登录已失效，请在电脑端重新登录后重试';
    case 2001:
    case 2002:
    case 2007:
      return '额度服务暂不可用，稍后重试。';
  }
  if (text.contains('Socket') || text.contains('Connection') || text.contains('Network')) {
    return '网络连接不可用，请检查网络';
  }
  return '重置失败，请重试';
}

/// 瞬时错误（网络/超时/业务码 2007）：申领失败后 5 分钟复用同一幂等键
/// 重试；其余（业务拒绝、限流、本地拒绝）10 分钟换新键。官方协调器
/// isOpportunityTransientError 同口径。
bool isTransientResetError(Object error) {
  if (error is TimeoutException) return true;
  final text = '$error'.toLowerCase();
  if (text.contains('coding_plan_reset_api_error:2007')) return true;
  return const [
    'failed to fetch',
    'network error',
    'network request failed',
    'timeout',
    'timed out',
    'econnreset',
    'econnrefused',
    'enotfound',
    'etimedout',
    'eai_again',
  ].any(text.contains);
}

/// 档案所属的账号（只有 V2 账号档案带；其余为 null）。
String? resetAccountId(DeviceProfile? profile) =>
    profile is AccountV2Profile ? profile.accountId : null;

/// 节流与核销轨迹的分桶键：账号 + 套餐来源。官方协调器按登录会话 + scope
/// 分桶——换账号后，旧账号的冷却与幂等键不得带进新账号。
String resetScopeKey(Map<String, dynamic> scope, {String? accountId}) {
  final access = scope['accountAccess'];
  final accessParts = <String>[
    if (access is Map)
      for (final e in access.entries) '${e.key}=${e.value}',
  ]..sort();
  return [
    accountId ?? '-',
    '${scope['preferredProviderId']}',
    ...accessParts,
  ].join('|');
}

/// 申领节流（官方协调器 requestCodingPlanResetOpportunityWhenDue 同构）。
///
/// 进程级、按账号与套餐来源分桶：用量页每次进入都是新路由，节流若挂在页面
/// 状态上，退出再进就绕开了。上一次申领还没返回时并入它（等它结束再返回，
/// 让随后的状态查询能看到它的结果，不连发）；成功后按 granted / next_try_at
/// 定下次可问的时刻；失败按错误类别冷却。
class ResetOpportunityGate {
  ResetOpportunityGate({DateTime Function()? now})
    : _now = now ?? DateTime.now;

  static final Map<String, ResetOpportunityGate> _byScope = {};
  static ResetOpportunityGate forScope(String scopeKey) =>
      _byScope.putIfAbsent(scopeKey, ResetOpportunityGate.new);
  static void debugClear() => _byScope.clear();

  static const minRetry = Duration(minutes: 5);
  static const defaultCooldown = Duration(minutes: 10);

  /// 请求超时 15 秒；在飞超过这个时长仍没收尾的视为遗失，放行新请求。
  static const _lostInflight = Duration(minutes: 2);

  final DateTime Function() _now;
  DateTime? _nextCheckAt;
  String? _retryKey;
  DateTime? _beganAt;
  Future<void>? _inflight;

  /// 申领一次，返回是否真正发出了请求。冷却期内直接跳过；上一次还没返回
  /// 时并入它（等它结束）。瞬时失败后的重试复用上一次的幂等键，拿到明确
  /// 业务结果后换新键。请求失败按错误类别记账后原样抛出。
  Future<bool> request(
    Random random,
    Future<Object?> Function(String idempotencyKey) send,
  ) async {
    final now = _now();
    final running = _inflight;
    final began = _beganAt;
    if (running != null &&
        began != null &&
        now.difference(began) < _lostInflight) {
      await running;
      return false;
    }
    final next = _nextCheckAt;
    if (next != null && now.isBefore(next)) return false;
    final key = _retryKey ?? createResetIdempotencyKey(random);
    final done = Completer<void>();
    _inflight = done.future;
    _beganAt = now;
    try {
      final res = await send(key);
      // 冷却到 next_try_at（服务端限流边界）与 5 分钟里较晚的那个；
      // 没拿到 next_try_at 一律 10 分钟。
      final settled = _now();
      var wait = defaultCooldown;
      final nextTryAt = res is Map && res['nextTryAt'] is num
          ? (res['nextTryAt'] as num).toInt()
          : null;
      if (res is Map &&
          res['granted'] != true &&
          nextTryAt != null &&
          nextTryAt > 0) {
        final serverAt = DateTime.fromMillisecondsSinceEpoch(nextTryAt);
        final earliest = settled.add(minRetry);
        wait = serverAt.isAfter(earliest)
            ? serverAt.difference(settled)
            : minRetry;
      }
      _nextCheckAt = settled.add(wait);
      _retryKey = null;
      return true;
    } catch (e) {
      // 网络/超时/2007 五分钟后复用同一键重试；限流、鉴权与业务拒绝
      // 冷却 10 分钟换新键（稳定错误不高频空转）。
      final text = '$e';
      final throttled = text.contains(
            'coding_plan_reset_opportunity_throttled',
          ) ||
          text.contains('coding_plan_reset_api_error:429');
      final transient = !throttled && isTransientResetError(e);
      _nextCheckAt = _now().add(transient ? minRetry : defaultCooldown);
      _retryKey = transient ? key : null;
      rethrow;
    } finally {
      _inflight = null;
      done.complete();
    }
  }
}

/// 核销被拦下时的人话原因。
const resetUseHintInFlight = '上一次重置还在处理中，请稍候';
const resetUseHintUnconfirmed = '暂时无法确认上一次重置的结果，请稍后重试';
const resetUseHintDone = '上一次重置已生效，无需重复操作';
const resetUseHintExhausted = '重置机会已用完或已过期，已更新额度状态';

/// 核销前的放行结论：放行时带本次该用的幂等键，拦下时带原因。
class ResetUseAdmission {
  const ResetUseAdmission._(this.idempotencyKey, this.hint);
  const ResetUseAdmission.admitted(String key) : this._(key, null);
  const ResetUseAdmission.blocked(String hint) : this._(null, hint);

  final String? idempotencyKey;
  final String? hint;
  bool get admitted => idempotencyKey != null;
}

/// 对账结论：none=还没有核销过；pending=结果未明（使用记录没变、机会还在）；
/// completed=上一次已生效（读到新的 used_at）；exhausted=机会已不在（用完或过期）。
enum ResetUseResolution { none, pending, completed, exhausted }

/// 手动核销的幂等键轨迹（官方 use 幂等契约与 manualResetAttemptByService）。
///
/// 核销不可撤回。请求超时/断网时服务端可能已经处理——用户再点一次若带新键，
/// 就又是一次核销，会多扣一张机会。契约（官方 coding-plan-quota-reset-ui.md）：
/// 新的一次核销生成新 UUID；同一次请求失败保留 UUID；用户重试复用原 UUID；
/// used=true 才清除。另加核销前对账：上一次结果未明时先强制刷新状态，对账
/// 有了结论（已生效 / 已无机会）就不再发，结果仍未明才复用原键发出。
///
/// 进程级、按账号 + 套餐来源 + 窗口类型分桶：用量页与会话页两个入口共用，
/// 与官方「跨入口防双核销」同口径。
class ResetUseLedger {
  ResetUseLedger({DateTime Function()? now}) : _now = now ?? DateTime.now;

  static final Map<String, ResetUseLedger> _byKey = {};
  static ResetUseLedger of(String scopeKey, String resetType) => _byKey
      .putIfAbsent('$scopeKey|$resetType', ResetUseLedger.new);
  static void debugClear() => _byKey.clear();

  final DateTime Function() _now;
  final _random = Random();
  String? _idempotencyKey;
  bool inFlight = false;
  DateTime? _attemptedAt;
  DateTime? _inFlightSince;

  /// 点击前的最近使用历史读数：之后读到不同的 used_at 即上一次已生效
  /// （官方同款基线判定，不受手机与服务端时钟偏差影响）。
  int? _baselineUsedAt;

  ResetUseResolution _lastResolution = ResetUseResolution.none;

  /// 上一次核销尚未了结。
  bool get pending => _attemptedAt != null;

  /// 最近一次核销的对账结论（见 [ResetUseResolution]）。请求没拿到 used=true
  /// 时，调用方先刷新状态对账，再读它决定怎么向用户交代。
  ResetUseResolution get lastResolution => _lastResolution;

  /// 核销前放行。
  Future<ResetUseAdmission> admit({
    required Future<CodingPlanResetStatus?> Function() reconcile,
    required String resetType,
  }) async {
    final since = _inFlightSince;
    if (inFlight &&
        since != null &&
        _now().difference(since) < const Duration(minutes: 2)) {
      return const ResetUseAdmission.blocked(resetUseHintInFlight);
    }
    if (pending) {
      final CodingPlanResetStatus? status;
      try {
        status = await reconcile();
      } catch (_) {
        return const ResetUseAdmission.blocked(resetUseHintUnconfirmed);
      }
      if (status == null) {
        return const ResetUseAdmission.blocked(resetUseHintUnconfirmed);
      }
      final resolution = observe(status, resetType, _now());
      if (resolution != ResetUseResolution.pending) {
        // 对账有了结论就不再发：已生效说明这次重置的意图已经达成——哪怕
        // 还有余量，也留给用户明确再点一次；已无机会则无从核销。
        return ResetUseAdmission.blocked(
          resolution == ResetUseResolution.completed
              ? resetUseHintDone
              : resetUseHintExhausted,
        );
      }
      // 结果仍未明：复用上一次的键，服务端按键去重，不会多扣。
    }
    return ResetUseAdmission.admitted(
      _idempotencyKey ??= createResetIdempotencyKey(_random),
    );
  }

  /// 发出核销。
  void begin({required int? baselineUsedAt}) {
    inFlight = true;
    _inFlightSince = _now();
    _attemptedAt = _now();
    _baselineUsedAt = baselineUsedAt;
    _lastResolution = ResetUseResolution.pending;
  }

  /// 请求收尾（成败都调）。失败时键与轨迹保留，供重试复用。
  void end() => inFlight = false;

  /// used=true：这一次核销了结，下一次点击是新的一次。
  void complete() => _finish(ResetUseResolution.completed);

  void _finish(ResetUseResolution resolution) {
    _idempotencyKey = null;
    _attemptedAt = null;
    _baselineUsedAt = null;
    _lastResolution = resolution;
  }

  /// 用一份新状态对账上一次核销：读到新的 used_at 即已生效；机会已不在
  /// （已核销或过期）则轨迹了结——之后再来的机会是新的一次；两者都不是则
  /// 结果仍未明，键与轨迹保留。没有未了结的核销时只回最近一次的结论，不改状态。
  ResetUseResolution observe(
    CodingPlanResetStatus status,
    String resetType,
    DateTime now,
  ) {
    if (!pending) return _lastResolution;
    final usedAt = status.usedAtOf(resetType);
    if (usedAt != null && usedAt != _baselineUsedAt) {
      _finish(ResetUseResolution.completed);
      return ResetUseResolution.completed;
    }
    if (usableResetCount(status.expireAtsOf(resetType), now) == 0) {
      _finish(ResetUseResolution.exhausted);
      return ResetUseResolution.exhausted;
    }
    _lastResolution = ResetUseResolution.pending;
    return ResetUseResolution.pending;
  }
}
