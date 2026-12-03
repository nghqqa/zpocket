import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/ui/coding_plan_reset.dart';

/// 套餐「重置额度」纯逻辑（2026-10-26 用户："手机端现在是看不见重置的"）
/// ——解析/倒计时/徽标文案/幂等键四件。通道四方法（status/use/opportunity/
/// markHistoryRead）已在协议矩阵登记；WebView/真机旅程无——纯通道 RPC。
void main() {
  final now = DateTime.fromMillisecondsSinceEpoch(1_800_000_000_000);

  group('parseCodingPlanResetStatus（通道 camelCase 快照）', () {
    test('两类机会解析；形状不符按空处理', () {
      // 显式传 now：钉死时钟，防用例随真实时间漂移把样本滤成「已过期」。
      final s = CodingPlanResetStatus.parse({
        'availableFiveHourResets': [
          {'expireAt': 1800000100000},
          {'expireAt': 1800000200000},
        ],
        'availableWeekResets': [
          {'expireAt': 1800500000000},
        ],
        'latestFiveHourResetHistory': null,
        'hasUnreadHistory': false,
      }, now: now);
      expect(s.fiveHourCount, 2);
      expect(s.weekCount, 1);
      expect(s.totalCount, 3);
      expect(s.soonestExpireAt, 1800000100000);
    });

    test('畸形载荷（非数组/缺字段/元素残缺）→ 空状态不抛', () {
      for (final bad in [
        <String, dynamic>{},
        {'availableFiveHourResets': 'oops'},
        {
          'availableFiveHourResets': [null, 42, {}],
        },
      ]) {
        final s = CodingPlanResetStatus.parse(bad, now: now);
        expect(s.hasAny, isFalse, reason: '载荷 $bad');
      }
    });

    group('过期机会过滤（官方 expireAt > now 同构）', () {
      final nowMs = now.millisecondsSinceEpoch;

      test('全过期 → hasAny 为假、两类计数归零、soonestExpireAt 为 null', () {
        final s = CodingPlanResetStatus.parse({
          'availableFiveHourResets': [
            {'expireAt': nowMs - 1},
            {'expireAt': nowMs - 3600 * 1000},
          ],
          'availableWeekResets': [
            {'expireAt': nowMs - 86400 * 1000},
          ],
        }, now: now);
        expect(s.fiveHourCount, 0);
        expect(s.weekCount, 0);
        expect(s.hasAny, isFalse);
        expect(s.soonestExpireAt, isNull);
      });

      test('混合：仅保留未过期项，顺序保持、soonest 取幸存项最早者', () {
        final s = CodingPlanResetStatus.parse({
          'availableFiveHourResets': [
            {'expireAt': nowMs - 1},
            {'expireAt': nowMs + 90 * 1000},
            {'expireAt': nowMs + 3600 * 1000},
          ],
          'availableWeekResets': [
            {'expireAt': nowMs + 86400 * 1000},
            {'expireAt': nowMs - 1},
          ],
        }, now: now);
        expect(s.fiveHourExpireAts, [nowMs + 90 * 1000, nowMs + 3600 * 1000]);
        expect(s.weekExpireAts, [nowMs + 86400 * 1000]);
        expect(s.hasAny, isTrue);
        expect(s.soonestExpireAt, nowMs + 90 * 1000);
      });

      test('边界：expireAt == now 视为过期，now + 1ms 保留', () {
        final s = CodingPlanResetStatus.parse({
          'availableFiveHourResets': [
            {'expireAt': nowMs},
          ],
          'availableWeekResets': [
            {'expireAt': nowMs + 1},
          ],
        }, now: now);
        expect(s.fiveHourCount, 0, reason: '等于 now 即过期（官方严格大于）');
        expect(s.weekCount, 1);
      });

      test('单类全过期、另一类有幸存 → hasAny 仍真且只数幸存类', () {
        final s = CodingPlanResetStatus.parse({
          'availableFiveHourResets': [
            {'expireAt': nowMs - 1},
          ],
          'availableWeekResets': [
            {'expireAt': nowMs + 60 * 1000},
          ],
        }, now: now);
        expect(s.fiveHourCount, 0);
        expect(s.weekCount, 1);
        expect(s.hasAny, isTrue);
      });

      test('缺省 now 取真实时钟：远未来样本存活、远古样本被滤', () {
        final s = CodingPlanResetStatus.parse({
          'availableFiveHourResets': [
            {'expireAt': nowMs + 365 * 86400 * 1000},
            {'expireAt': 1},
          ],
          'availableWeekResets': [
            {'expireAt': double.nan},
            {'expireAt': double.infinity},
          ],
        });
        expect(s.fiveHourCount, 1);
        expect(s.weekCount, 0, reason: 'NaN/∞ 非有限数按形状不符剔除，不抛');
      });
    });
  });

  group('formatResetCountdown（官方 zh-CN 四档措辞逐字）', () {
    test('天时/天/时分/时/分秒/秒 六形态', () {
      expect(formatResetCountdown(2 * 86400 + 3 * 3600 + 120), '2 天 3 小时');
      expect(formatResetCountdown(2 * 86400), '2 天');
      expect(formatResetCountdown(3 * 3600 + 5 * 60), '3 小时 5 分');
      expect(formatResetCountdown(3 * 3600), '3 小时');
      expect(formatResetCountdown(5 * 60 + 9), '5 分 9 秒');
      expect(formatResetCountdown(42), '42 秒');
    });

    test('负数钳 0', () {
      expect(formatResetCountdown(-5), '0 秒');
    });
  });

  group('resetBadgeLabel / resetRowSubtitle（官方徽标措辞）', () {
    test('多机会=获得 N 次；单机会=次数+剩余倒计时', () {
      final multi = CodingPlanResetStatus(
        fiveHourExpireAts: [now.millisecondsSinceEpoch + 90 * 1000],
        weekExpireAts: [now.millisecondsSinceEpoch + 86400000],
      );
      expect(resetBadgeLabel(multi, now), '获得2次重置额度');

      final single = CodingPlanResetStatus(
        fiveHourExpireAts: [now.millisecondsSinceEpoch + 90 * 1000],
        weekExpireAts: const [],
      );
      expect(resetBadgeLabel(single, now), '1 次重置额度 · 剩余 1 分 30 秒');

      expect(
        resetBadgeLabel(const CodingPlanResetStatus(fiveHourExpireAts: [], weekExpireAts: []), now),
        '',
      );
    });

    test('弹层行副标题=次数+最快过期', () {
      expect(
        resetRowSubtitle(2, [
          now.millisecondsSinceEpoch + 86400000,
          now.millisecondsSinceEpoch + 3 * 3600 * 1000,
        ], now),
        '2 次 · 最快 3 小时后过期',
      );
      expect(resetRowSubtitle(0, const [], now), '0 次');
    });
  });

  test('幂等键：标准 UUIDv4（与官方 crypto.randomUUID 同构），两次生成不重复', () {
    final r = Random(42);
    final a = createResetIdempotencyKey(r, now);
    final b = createResetIdempotencyKey(r, now);
    expect(a, isNot(b));
    // 官方服务端只认标准 UUID：旧实现在 UUID 后拼 base36 时间戳（45
    // 字符），真机上 /opportunity 与 /use 一律被业务码 3001 拒绝
    // （2026-12-03）。钉死与官方 crypto.randomUUID() 同构的 36 字符
    // UUIDv4：8-4-4-4-12 小写 hex、版本位 4、变体位 8/9/a/b。
    expect(
      a,
      matches(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      ),
    );
    expect(a.length, 36);
  });
}
