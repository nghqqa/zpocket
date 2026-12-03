import 'dart:math';

import '../core/l10n.dart' show tr;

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

  const CodingPlanResetStatus({
    required this.fiveHourExpireAts,
    required this.weekExpireAts,
  });

  int get fiveHourCount => fiveHourExpireAts.length;
  int get weekCount => weekExpireAts.length;
  int get totalCount => fiveHourCount + weekCount;
  bool get hasAny => totalCount > 0;

  /// 两类里最早过期的时刻（无机会为 null）。
  int? get soonestExpireAt {
    final all = [...fiveHourExpireAts, ...weekExpireAts];
    if (all.isEmpty) return null;
    return all.reduce((a, b) => a < b ? a : b);
  }

  /// 通道载荷 → 模型。服务层把 snake_case 映射成 camel 后经通道序列化
  /// （usageStatsService 透传 provider 的 camel 快照）：键为
  /// availableFiveHourResets/availableWeekResets，元素 {expireAt: ms}。
  /// 形状不符按空处理（徽标不显示，比崩溃诚实）。历史/未读位 v1 不消费。
  ///
  /// 过期过滤（官方 codingPlanQuotaReset 机会筛选同构：仅保留
  /// `expireAt > now`，等于 now 视为过期）：服务端 /status 会原样带回已
  /// 过期机会，桌面端展示前剔除——手机端三入口（会话页用量卡/用量速览
  /// 弹层/订阅用量页）共用本解析，不滤会把过期机会当可用（徽标显示
  /// 「剩余 0 秒」、核销必失败）。`now` 可注入供测试钉时钟。
  static CodingPlanResetStatus parse(
    Map<String, dynamic> data, {
    DateTime? now,
  }) {
    final nowMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
    List<int> expireAts(String key) {
      final raw = data[key];
      if (raw is! List) return const [];
      final out = <int>[];
      for (final e in raw) {
        if (e is! Map) continue;
        final expireAt = e['expireAt'];
        // 非有限数（NaN/∞）toInt 会抛——官方 Number.isFinite 同款守卫。
        if (expireAt is! num || !expireAt.isFinite) continue;
        final ms = expireAt.toInt();
        if (ms > nowMs) out.add(ms);
      }
      return out;
    }

    return CodingPlanResetStatus(
      fiveHourExpireAts: expireAts('availableFiveHourResets'),
      weekExpireAts: expireAts('availableWeekResets'),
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
String resetBadgeLabel(CodingPlanResetStatus status, DateTime now) {
  if (!status.hasAny) return '';
  final count = status.totalCount;
  if (count > 1) return '获得$count次重置额度';
  final soonest = status.soonestExpireAt!;
  final remaining = (soonest - now.millisecondsSinceEpoch) ~/ 1000;
  // 倒计时片段拼接前先 tr（pattern 锚点夹在串中间、
  // 占位不递归——预译后整串由 custom pattern 译出）。
  return '$count 次重置额度 · 剩余 ${tr(formatResetCountdown(remaining))}';
}

/// 弹层行副标题：{count} 次 · 最快 {time}后过期（官方 itemCount/expiresInSoonest）。
String resetRowSubtitle(int count, List<int> expireAts, DateTime now) {
  if (count <= 0) return '0 次';
  final soonest = expireAts.reduce((a, b) => a < b ? a : b);
  final remaining = (soonest - now.millisecondsSinceEpoch) ~/ 1000;
  return '$count 次 · 最快 ${tr(formatResetCountdown(remaining))}后过期';
}

/// 幂等键：纯 UUIDv4（36 字符小写），与官方桌面端主路径逐字同构
/// （`crypto.randomUUID()`）。**不得追加任何后缀**：此前在 UUID 后拼
/// base36 时间戳（45 字符），官方服务端只认标准 UUID，带后缀的键一律以
/// 业务码 3001 拒绝（2026-12-03 真机日志：手机发起的 7 次 /opportunity
/// 与 3 次 /use 全部 3001，同期桌面发起的同接口 235 次全部成功，两种
/// 请求仅幂等键不同）。`now` 保留在签名里只为调用方稳定，不再参与取值。
String createResetIdempotencyKey(Random random, DateTime now) {
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
