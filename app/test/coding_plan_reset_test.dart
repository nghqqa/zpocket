import 'dart:async' show Completer, TimeoutException;
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/ui/coding_plan_reset.dart';

/// 套餐「重置额度」纯逻辑（2026-10-26 用户："手机端现在是看不见重置的"）
/// ——解析/倒计时/徽标文案/幂等键四件。通道四方法（status/use/opportunity/
/// markHistoryRead）属纯通道 RPC，无 WebView/页面旅程。
void main() {
  final now = DateTime.fromMillisecondsSinceEpoch(1_800_000_000_000);

  group('parseCodingPlanResetStatus（通道 camelCase 快照）', () {
    test('两类机会解析；形状不符按空处理', () {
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
      });
      expect(s.fiveHourCount, 2);
      expect(s.weekCount, 1);
      expect(s.totalCount, 3);
      expect(s.soonestExpireAt, 1800000100000);
    });

    test('畸形载荷（非数组/缺字段/元素残缺）→ 空状态不抛', () {
      for (final bad in [
        <String, dynamic>{},
        {'availableFiveHourResets': 'oops'},
        {'availableFiveHourResets': [null, 42, {}]},
      ]) {
        final s = CodingPlanResetStatus.parse(bad);
        expect(s.hasAny, isFalse, reason: '载荷 $bad');
      }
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

    test('弹层行副标题=未过期次数+最快过期', () {
      expect(
        resetRowSubtitle([
          now.millisecondsSinceEpoch + 86400000,
          now.millisecondsSinceEpoch + 3 * 3600 * 1000,
        ], now),
        '2 次 · 最快 3 小时后过期',
      );
      expect(resetRowSubtitle(const [], now), '0 次');
    });

    test('已过期的机会不计入：过期一张后只剩未过期的那张', () {
      final expired = now.millisecondsSinceEpoch - 1000;
      final alive = now.millisecondsSinceEpoch + 2 * 3600 * 1000;
      expect(usableResetCount([expired, alive], now), 1);
      expect(usableResetCount([expired], now), 0);
      expect(resetRowSubtitle([expired, alive], now), '1 次 · 最快 2 小时后过期');
      expect(resetRowSubtitle([expired], now), '0 次');
    });

    test('徽标文案同样只认未过期机会：全部到期返回空串（徽标隐藏）', () {
      final expired = CodingPlanResetStatus(
        fiveHourExpireAts: [now.millisecondsSinceEpoch - 1],
        weekExpireAts: [now.millisecondsSinceEpoch - 86400000],
      );
      expect(resetBadgeLabel(expired, now), '');
      expect(
        resetBadgeLabel(
          CodingPlanResetStatus(
            fiveHourExpireAts: [now.millisecondsSinceEpoch - 1],
            weekExpireAts: [now.millisecondsSinceEpoch + 90 * 1000],
          ),
          now,
        ),
        '1 次重置额度 · 剩余 1 分 30 秒',
      );
    });
  });

  test('幂等键：纯 UUIDv4（官方 crypto.randomUUID 同构），两次生成不重复', () {
    final r = Random(42);
    final a = createResetIdempotencyKey(r);
    final b = createResetIdempotencyKey(r);
    expect(a, isNot(b));
    // 服务端按 UUID 校验该字段：带任何后缀都会被拒（400 / code 3001）。
    expect(
      a,
      matches(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      ),
      reason: '必须是 36 字符小写 UUIDv4，不带时间戳等后缀',
    );
    expect(a.length, 36);
  });

  group('失败原因与服务端业务码', () {
    test('从通道错误串里取业务码；取不到为 null', () {
      expect(
        resetApiErrorCode(
          'ChannelRpcError: coding_plan_reset_api_error:3001 (x-request-id:abc)',
        ),
        3001,
      );
      expect(resetApiErrorCode(Exception('usage rpc down')), isNull);
    });

    test('常见失败各给人话，未知错误回落到通用重试', () {
      expect(
        resetFailureHint('coding_plan_reset_api_error:3001 (x-request-id:1)'),
        '服务端拒绝了本次重置，请下拉刷新额度后重试；仍失败请在电脑端确认套餐登录状态',
      );
      expect(
        resetFailureHint('coding_plan_reset_api_error:3101'),
        '当前账号没有可重置的编程套餐，请到电脑端确认套餐状态',
      );
      expect(
        resetFailureHint('coding_plan_reset_opportunity_throttled'),
        '操作太频繁，请稍后再试',
      );
      expect(
        resetFailureHint(Exception('coding_plan_reset_zcode_jwt_required')),
        '电脑端未登录编程套餐账号，请先在电脑端登录后重试',
      );
      expect(
        resetFailureHint(TimeoutException('xx')),
        '重置请求超时，请检查网络后重试',
      );
      expect(resetFailureHint(Exception('boom')), '重置失败，请重试');
    });

    test('瞬时错误判定：网络/超时/2007 为瞬时，业务拒绝与限流不是', () {
      expect(isTransientResetError(TimeoutException('x')), isTrue);
      expect(
        isTransientResetError('coding_plan_reset_api_error:2007'),
        isTrue,
      );
      expect(isTransientResetError(Exception('fetch timed out')), isTrue);
      expect(
        isTransientResetError('coding_plan_reset_api_error:3001'),
        isFalse,
      );
      expect(
        isTransientResetError('coding_plan_reset_opportunity_throttled'),
        isFalse,
      );
      expect(
        isTransientResetError(Exception('coding_plan_reset_account_access_required')),
        isFalse,
      );
    });
  });

  group('确认框标题与分桶键', () {
    test('确认框标题：中文原文整句，数字开头的窗口名前留空格', () {
      expect(resetConfirmTitle('本周额度'), '重置本周额度？');
      expect(resetConfirmTitle('5 小时额度'), '重置 5 小时额度？');
    });

    test('分桶键：账号或套餐来源不同即不同桶，accountAccess 键序不影响', () {
      const a = {
        'preferredProviderId': 'account:bigmodel-individual-coding-plan',
        'accountAccess': {
          'type': 'zhipu-account',
          'mode': 'individual-coding-plan',
        },
      };
      final reordered = {
        'preferredProviderId': a['preferredProviderId'],
        'accountAccess': {
          'mode': 'individual-coding-plan',
          'type': 'zhipu-account',
        },
      };
      expect(
        resetScopeKey(a, accountId: 'acc-1'),
        resetScopeKey(reordered, accountId: 'acc-1'),
        reason: '两个入口构造 scope 的字面顺序不同，仍须落同一个桶',
      );
      expect(
        resetScopeKey(a, accountId: 'acc-1'),
        isNot(resetScopeKey(a, accountId: 'acc-2')),
        reason: '换账号后旧账号的轨迹不得带进新账号',
      );
      expect(
        resetScopeKey(a),
        isNot(resetScopeKey({
          ...a,
          'preferredProviderId': 'account:bigmodel-start-plan',
        })),
        reason: '切档后另起一个桶',
      );
    });

    test('最近使用历史 used_at 解析；缺失或形状不符为 null', () {
      final s = CodingPlanResetStatus.parse({
        'availableFiveHourResets': <Object>[],
        'availableWeekResets': <Object>[],
        'latestFiveHourResetHistory': {'usedAt': 1800000050000},
        'latestWeekResetHistory': 'oops',
      });
      expect(s.usedAtOf('FIVE_HOUR'), 1800000050000);
      expect(s.usedAtOf('WEEK'), isNull);
    });
  });

  group('ResetOpportunityGate（官方申领协调器同构）', () {
    final uuid = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    );

    setUp(ResetOpportunityGate.debugClear);
    tearDown(ResetOpportunityGate.debugClear);

    late DateTime now;
    final rnd = Random(1);

    setUp(() {
      now = DateTime.fromMillisecondsSinceEpoch(1_800_000_000_000);
    });

    test('在飞期间并入同一次请求（等它结束）不连发；成功后冷却', () async {
      final gate = ResetOpportunityGate(now: () => now);
      final pending = Completer<Object?>();
      final keys = <String>[];
      Future<Object?> send(String key) {
        keys.add(key);
        return pending.future;
      }

      final first = gate.request(rnd, send);
      final merged = gate.request(rnd, send);
      expect(keys, hasLength(1), reason: '上一次申领还没返回');

      pending.complete({'granted': false, 'nextTryAt': null});
      expect(await first, isTrue);
      expect(await merged, isFalse, reason: '并入的那一次不发新请求');
      expect(keys, hasLength(1));
      expect(keys.single, matches(uuid));

      expect(await gate.request(rnd, send), isFalse, reason: '成功后 10 分钟冷却');
      expect(keys, hasLength(1));

      now = now.add(const Duration(minutes: 11));
      expect(await gate.request(rnd, send), isTrue);
      expect(keys, hasLength(2));
      expect(keys.last, isNot(keys.first), reason: '拿到明确业务结果后换新键');
    });

    test('瞬时失败 5 分钟后复用同一键；明确拒绝 10 分钟后换新键', () async {
      final gate = ResetOpportunityGate(now: () => now);
      final keys = <String>[];
      Object failure = TimeoutException('x');
      Future<Object?> send(String key) async {
        keys.add(key);
        throw failure;
      }

      await expectLater(gate.request(rnd, send), throwsA(isA<TimeoutException>()));
      final first = keys.single;
      expect(first, matches(uuid));

      now = now.add(const Duration(minutes: 4));
      expect(await gate.request(rnd, send), isFalse, reason: '冷却中');
      expect(keys, hasLength(1));

      now = now.add(const Duration(minutes: 2));
      await expectLater(gate.request(rnd, send), throwsA(anything));
      expect(keys.last, first, reason: '网络/超时复用原键');

      // 重试再次超时：冷却从这次重试起算（仍是 5 分钟）。
      now = now.add(const Duration(minutes: 4));
      expect(await gate.request(rnd, send), isFalse, reason: '仍在冷却中');
      expect(keys, hasLength(2));

      failure = 'coding_plan_reset_api_error:3001';
      now = now.add(const Duration(minutes: 2));
      await expectLater(gate.request(rnd, send), throwsA(anything));
      expect(keys.last, first, reason: '被明确拒绝之前一直是同一次重试');

      // 明确拒绝：冷却 10 分钟并换新键。
      now = now.add(const Duration(minutes: 9));
      expect(await gate.request(rnd, send), isFalse, reason: '明确拒绝冷却 10 分钟');
      expect(keys, hasLength(3));
      now = now.add(const Duration(minutes: 2));
      await expectLater(gate.request(rnd, send), throwsA(anything));
      expect(keys.last, isNot(first), reason: '冷却后换新键');
    });

    test('限流不是瞬时错误：冷却 10 分钟并换新键', () async {
      final gate = ResetOpportunityGate(now: () => now);
      final keys = <String>[];
      Future<Object?> send(String key) async {
        keys.add(key);
        throw Exception('coding_plan_reset_opportunity_throttled');
      }

      await expectLater(gate.request(rnd, send), throwsA(anything));
      final first = keys.single;
      now = now.add(const Duration(minutes: 6));
      expect(await gate.request(rnd, send), isFalse);
      expect(keys, hasLength(1));
      now = now.add(const Duration(minutes: 5));
      await expectLater(gate.request(rnd, send), throwsA(anything));
      expect(keys.last, isNot(first));
    });

    test('3301 的 next_try_at 晚于 5 分钟时按服务端边界冷却', () async {
      final gate = ResetOpportunityGate(now: () => now);
      var calls = 0;
      Future<Object?> send(String key) async {
        calls++;
        return {
          'granted': false,
          'nextTryAt': now.add(const Duration(hours: 1)).millisecondsSinceEpoch,
        };
      }

      expect(await gate.request(rnd, send), isTrue);
      now = now.add(const Duration(minutes: 30));
      expect(await gate.request(rnd, send), isFalse,
          reason: '服务端说一小时后才能再问');
      expect(calls, 1);
      now = now.add(const Duration(minutes: 31));
      expect(await gate.request(rnd, send), isTrue);
      expect(calls, 2);
    });

    test('按套餐来源分桶且跨实例保持：一个档位的冷却不挡另一个档位', () async {
      Future<Object?> send(String key) async => {'granted': false, 'nextTryAt': null};
      expect(await ResetOpportunityGate.forScope('acc|plan-a').request(rnd, send), isTrue);
      // 重新进入页面拿到的是同一个桶——退出再进绕不开冷却。
      expect(await ResetOpportunityGate.forScope('acc|plan-a').request(rnd, send), isFalse);
      expect(
        await ResetOpportunityGate.forScope('acc|plan-b').request(rnd, send),
        isTrue,
        reason: '切档后另起一个桶',
      );
    });
  });

  group('ResetUseLedger（官方 use 幂等契约与核销前对账）', () {
    setUp(ResetUseLedger.debugClear);
    tearDown(ResetUseLedger.debugClear);

    final alive = DateTime.now().add(const Duration(hours: 2)).millisecondsSinceEpoch;

    CodingPlanResetStatus status({
      List<int> expireAts = const [],
      int? usedAt,
    }) => CodingPlanResetStatus(
      fiveHourExpireAts: expireAts,
      weekExpireAts: const [],
      latestFiveHourUsedAt: usedAt,
    );

    /// 对账桩：[reconcile] 为 null 且 [down] 为真表示刷新抛错。
    Future<ResetUseAdmission> admit(
      ResetUseLedger ledger, {
      CodingPlanResetStatus? Function()? reconcile,
      bool down = false,
    }) => ledger.admit(
      reconcile: () async {
        if (down) throw Exception('status rpc down');
        return reconcile?.call();
      },
      resetType: 'FIVE_HOUR',
    );

    test('首次核销发新键；结果未明的重试复用同一键；成功后才换新键', () async {
      final ledger = ResetUseLedger.of('acc|scope', 'FIVE_HOUR');
      final first = await admit(ledger);
      expect(first.admitted, isTrue);
      ledger.begin(baselineUsedAt: null);
      ledger.end(); // 请求超时：服务端可能已经处理
      expect(ledger.lastResolution, ResetUseResolution.pending);

      final retry = await admit(
        ledger,
        reconcile: () => status(expireAts: [alive]),
      );
      expect(
        retry.idempotencyKey,
        first.idempotencyKey,
        reason: '带新键重试就是又一次核销，会多扣一张机会',
      );
      ledger.begin(baselineUsedAt: null);
      ledger.end();
      ledger.complete(); // used=true
      expect(ledger.lastResolution, ResetUseResolution.completed);

      final next = await admit(ledger);
      expect(next.admitted, isTrue);
      expect(next.idempotencyKey, isNot(first.idempotencyKey));
    });

    test('上一次仍在飞：直接拦下，不对账也不发', () async {
      final ledger = ResetUseLedger.of('acc|scope', 'FIVE_HOUR');
      await admit(ledger);
      ledger.begin(baselineUsedAt: null);
      var reconciled = 0;
      final blocked = await admit(
        ledger,
        reconcile: () {
          reconciled++;
          return status(expireAts: [alive]);
        },
      );
      expect(blocked.admitted, isFalse);
      expect(blocked.hint, resetUseHintInFlight);
      expect(reconciled, 0);
      ledger.end();
    });

    test('对账读到新的 used_at 且已无机会：上一次已生效，不再发', () async {
      final ledger = ResetUseLedger.of('acc|scope', 'FIVE_HOUR');
      final first = await admit(ledger);
      ledger.begin(baselineUsedAt: 1000);
      ledger.end(); // 结果未明

      final blocked = await admit(ledger, reconcile: () => status(usedAt: 2000));
      expect(blocked.admitted, isFalse);
      expect(blocked.hint, resetUseHintDone);
      expect(ledger.pending, isFalse);

      // 之后再有机会：是新的一次核销，用新键。
      final next = await admit(ledger);
      expect(next.admitted, isTrue);
      expect(next.idempotencyKey, isNot(first.idempotencyKey));
    });

    test('对账读到新的 used_at 但仍有余量：同样拦下——这次重置的意图已达成', () async {
      final ledger = ResetUseLedger.of('acc|scope', 'FIVE_HOUR');
      await admit(ledger);
      ledger.begin(baselineUsedAt: 1000);
      ledger.end();
      final blocked = await admit(
        ledger,
        reconcile: () => status(expireAts: [alive, alive + 1000], usedAt: 2000),
      );
      expect(blocked.admitted, isFalse,
          reason: '用户是在重试上一次，不是要再重置一次；再发就是多扣一张');
      expect(blocked.hint, resetUseHintDone);
      expect(ledger.pending, isFalse);
    });

    test('对账后机会已不在但读数没变：说明已用完或过期', () async {
      final ledger = ResetUseLedger.of('acc|scope', 'FIVE_HOUR');
      await admit(ledger);
      ledger.begin(baselineUsedAt: 1000);
      ledger.end();
      final blocked = await admit(ledger, reconcile: () => status(usedAt: 1000));
      expect(blocked.admitted, isFalse);
      expect(blocked.hint, resetUseHintExhausted);
    });

    test('对账后机会还在且读数没变：结果仍未明，复用原键发出', () async {
      final ledger = ResetUseLedger.of('acc|scope', 'FIVE_HOUR');
      final first = await admit(ledger);
      ledger.begin(baselineUsedAt: 1000);
      ledger.end();
      final go = await admit(
        ledger,
        reconcile: () => status(expireAts: [alive], usedAt: 1000),
      );
      expect(go.admitted, isTrue);
      expect(go.idempotencyKey, first.idempotencyKey);
    });

    test('对账刷新抛错或形状不符：无法确认结果，不放行', () async {
      final ledger = ResetUseLedger.of('acc|scope', 'FIVE_HOUR');
      await admit(ledger);
      ledger.begin(baselineUsedAt: null);
      ledger.end();
      final threw = await admit(ledger, down: true);
      expect(threw.admitted, isFalse);
      expect(threw.hint, resetUseHintUnconfirmed);
      final malformed = await admit(ledger); // 刷新返回空
      expect(malformed.admitted, isFalse);
      expect(malformed.hint, resetUseHintUnconfirmed);
    });

    test('请求在飞期间被别的刷新对上账、随后请求超时：结论仍是已生效', () async {
      final ledger = ResetUseLedger.of('acc|scope', 'FIVE_HOUR');
      await admit(ledger);
      ledger.begin(baselineUsedAt: 1000);
      // 请求还没返回，页面的周期刷新先读到了新的使用记录。
      expect(
        ledger.observe(status(expireAts: [alive], usedAt: 2000), 'FIVE_HOUR', DateTime.now()),
        ResetUseResolution.completed,
      );
      ledger.end(); // 随后请求超时
      expect(ledger.lastResolution, ResetUseResolution.completed,
          reason: '失败分支据此按成功交代，不叫用户重试');
      expect(ledger.pending, isFalse);
    });

    test('页面刷新顺手对账：读到新的 used_at 即了结，下次点击不再拦', () async {
      final ledger = ResetUseLedger.of('acc|scope', 'FIVE_HOUR');
      await admit(ledger);
      ledger.begin(baselineUsedAt: 1000);
      ledger.end();
      expect(
        ledger.observe(status(expireAts: [alive], usedAt: 2000), 'FIVE_HOUR', DateTime.now()),
        ResetUseResolution.completed,
      );
      expect(ledger.pending, isFalse);
      // 已了结后再对账不改状态，只回最近一次的结论。
      expect(
        ledger.observe(status(expireAts: [alive], usedAt: 5000), 'FIVE_HOUR', DateTime.now()),
        ResetUseResolution.completed,
      );
      // 读数没变则不误判：上一次仍算未明。
      ledger.begin(baselineUsedAt: 2000);
      ledger.end();
      expect(
        ledger.observe(status(expireAts: [alive], usedAt: 2000), 'FIVE_HOUR', DateTime.now()),
        ResetUseResolution.pending,
      );
      expect(ledger.pending, isTrue);
      expect(ledger.lastResolution, ResetUseResolution.pending);
    });

    test('同桶共享、跨实例保持：两个入口共用一条轨迹，账号不同不串', () {
      expect(
        identical(
          ResetUseLedger.of('acc-1|scope', 'FIVE_HOUR'),
          ResetUseLedger.of('acc-1|scope', 'FIVE_HOUR'),
        ),
        isTrue,
      );
      expect(
        identical(
          ResetUseLedger.of('acc-1|scope', 'FIVE_HOUR'),
          ResetUseLedger.of('acc-2|scope', 'FIVE_HOUR'),
        ),
        isFalse,
      );
    });
  });
}
