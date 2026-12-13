import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/cache_policy.dart';
import 'package:zpocket/transport/channel_client.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/rpc_frame_transport.dart';
import 'package:zpocket/ui/conversation_page.dart';
import 'package:zpocket/ui/coding_plan_reset.dart';

/// 会话页用量详情卡的「重置额度」行（2026-12-02 用户："手机端看不到
/// 官方的重置按钮"）。根因=状态点开卡只拉额度快照、从不拉重置机会
/// （getCodingPlanResetStatus 只在「卡开着时切模型」才触发）→ 可用数
/// 恒 0、重置行永不渲染（上游 v1.0.2 起的缺陷）。本文件锁：
/// (1)首次开卡即拉状态并出重置行 (2)过期机会不计入 (3)核销入参契约
/// （FIVE_HOUR + 幂等键 <64 字符 + 套餐 scope）(4)仅 `used: true` 才报
/// 成功并双刷额度与状态 (5)核销在飞期间重复确认不二次发 RPC
/// (6)窄屏 320dp + en-US + 1.3x 字号零溢出、零缺译、按钮触控达标。

/// 5 小时窗口额度（官方 TOKENS_LIMIT unit=3 number=5）快照。
Map<String, dynamic> _entitlement(int nextResetMs) => {
  'authenticated': true,
  'quota': {
    'level': 'Pro',
    'limits': [
      {
        'type': 'TOKENS_LIMIT',
        'unit': 3,
        'number': 5,
        'percentage': 9,
        'nextResetTime': nextResetMs,
      },
    ],
  },
};

class _ResetChannel extends ChannelClient {
  _ResetChannel({required int nextResetMs})
    : entitlement = _entitlement(nextResetMs),
      super(sendBody: (_) {});

  Map<String, dynamic> entitlement;

  /// getCodingPlanResetStatus 的载荷（可变：核销后刷新场景）。
  Map<String, dynamic> resetStatus = <String, dynamic>{};

  /// useCodingPlanReset 的回复；Exception 形态=抛出。
  Object? useResult = const <String, dynamic>{'used': true};

  /// 挂起 useCodingPlanReset 的回复（busy 锁测试用）。
  Completer<dynamic>? usePending;

  final List<String> methods = [];
  final List<List<Object?>> useArgs = [];

  int count(String method) => methods.where((m) => m == method).length;

  @override
  Future<dynamic> call(
    String channel,
    String method,
    List<Object?> args, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    methods.add(method);
    switch (method) {
      case 'getEntitlementSnapshot':
        return entitlement;
      case 'getCodingPlanResetStatus':
        return resetStatus;
      case 'requestCodingPlanResetOpportunity':
        return const {'granted': false, 'nextTryAt': null};
      case 'useCodingPlanReset':
        useArgs.add(args);
        final pending = usePending;
        if (pending != null) return pending.future;
        final result = useResult;
        if (result is Exception) throw result;
        return result;
      default:
        return <String, dynamic>{};
    }
  }
}

class _ResetBridge implements BridgeSession {
  _ResetBridge(this.channel);
  final _ResetChannel channel;

  @override
  Map<String, dynamic>? get projectIntent => null;
  @override
  Map<String, dynamic>? get taskIntent => null;
  @override
  final ValueNotifier<String?> degraded = ValueNotifier(null);
  @override
  final ValueNotifier<int> recovered = ValueNotifier(0);
  @override
  Future<void> waitHealthy({
    Duration timeout = const Duration(seconds: 45),
  }) async {}
  @override
  Map<String, dynamic> get bridge => const {};
  @override
  RpcFrameTransport get transport => throw UnimplementedError();
  @override
  ChannelClient get channels => channel;
  @override
  String? get workspaceKey => 'ws-reset';
  @override
  String? get initialTaskId => null;
  @override
  ConversationTransport conversation(
    Map<String, dynamic> scope, {
    void Function(String line)? onLog,
  }) => throw UnimplementedError();
  @override
  void dispose() {}
}

class _ResetApp extends AppState {
  _ResetApp(this.channel);
  final _ResetChannel channel;

  @override
  LinkPhase get phase => LinkPhase.online;
  @override
  BridgeSession? get bridge => _ResetBridge(channel);
  @override
  Map<String, dynamic>? get activeWorkspace => const {
    'workspaceIdentity': 'ws-reset',
    'workspacePath': '/example-workspace',
  };
  @override
  Future<SessionCacheEntry?> readSessionCache(String id) async =>
      SessionCacheEntry(
        deviceSid: 'd1',
        sessionId: id,
        rows: const [
          {'rowId': 1, 'kind': 'userInput', 'text': 'hi'},
        ],
        logEpoch: 'e1',
        lastSeq: 1,
        firstRowId: 1,
        totalCount: 1,
        snapshotControl: {
          'title': '重置测试',
          'control': {'phase': 'completed'},
          'usage': {
            'contextWindow': {'usedTokens': 500000, 'maxTokens': 1000000},
          },
        },
        savedAt: DateTime.now().millisecondsSinceEpoch,
        byteSize: 1024,
      );
}

Future<void> _pump(WidgetTester tester, AppState app) async {
  await tester.pumpWidget(
    AppStateScope(
      app: app,
      child: MaterialApp(
        theme: buildAppTheme(),
        home: const ConversationPage(sessionId: 's1', title: '重置测试'),
      ),
    ),
  );
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tick(WidgetTester tester, [int frames = 8]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// 状态点开卡 → 等额度与重置状态两路 RPC 落地。
Future<void> _openCard(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('status-dot')));
  await _tick(tester);
}

/// 点卡内「重置5小时额度」→ 确认框点「重置」。
Future<void> _confirmReset(WidgetTester tester) async {
  await tester.tap(find.text('重置5小时额度'));
  await _tick(tester, 6);
  expect(find.text('重置额度？'), findsOneWidget, reason: '二次确认框已出');
  await tester.tap(find.text('重置'));
  await _tick(tester);
}

void main() {
  final nextResetMs = DateTime.now().millisecondsSinceEpoch + 3600 * 1000;
  final validMs = DateTime.now().millisecondsSinceEpoch + 1800 * 1000;
  final expiredMs = DateTime.now().millisecondsSinceEpoch - 60 * 1000;

  // 上游 v1.1.x 的核销账本与申领节流是进程级静态（冷却跨页面保持）：
  // 每个用例前后清空，否则上一个用例留下的「结果未明」轨迹会拦下下一个
  // 用例的核销（与上游 conversation_reset_badge_test 同款纪律）。
  // 确认框 500ms 防连点比较的是真实时钟，而 pump 只推进假时钟——常驻
  // 用例关掉该窗口（防连点本身由上游 conversation_reset_badge_test 覆盖）。
  setUp(() {
    ResetUseLedger.debugClear();
    ResetOpportunityGate.debugClear();
    resetConfirmGuardWindow = Duration.zero;
  });
  tearDown(() {
    ResetUseLedger.debugClear();
    ResetOpportunityGate.debugClear();
    resetConfirmGuardWindow = const Duration(milliseconds: 500);
  });

  testWidgets('首次开卡即拉重置状态并出重置行；核销 used:true → 双刷', (tester) async {
    final ch = _ResetChannel(nextResetMs: nextResetMs)
      ..resetStatus = {
        'availableFiveHourResets': [
          {'expireAt': validMs},
        ],
      };
    final app = _ResetApp(ch);
    await _pump(tester, app);
    expect(ch.count('getCodingPlanResetStatus'), 0, reason: '卡未开不拉');
    expect(find.text('重置5小时额度'), findsNothing);

    await _openCard(tester);
    expect(ch.count('getEntitlementSnapshot'), 1);
    expect(ch.count('getCodingPlanResetStatus'), 1, reason: '根因修复：开卡即拉');
    // 合并上游 v1.1.1 后会话页只反映已有机会、不主动申领（申领在用量页
    // 与桌面端「到期自动申领」）——v1.9.0 我方开卡并发申领一次的行为
    // 由上游方案取代。
    expect(
      ch.count('requestCodingPlanResetOpportunity'),
      0,
      reason: '会话页开卡不申领机会',
    );
    // 上游把礼物 emoji 换成与用量页一致的图标（部分机型 emoji 缺字形）。
    expect(find.text('可重置额度 ×1'), findsOneWidget);
    expect(find.text('重置5小时额度'), findsOneWidget);
    // 触控纪律：常规字号下命中区短边 ≥48dp（design_guard 口径）。
    expect(
      tester
          .getSize(find.byKey(const ValueKey('usage-card-reset')))
          .shortestSide,
      greaterThanOrEqualTo(48),
      reason: '核销按钮命中区短边须 ≥48dp',
    );

    await _confirmReset(tester);
    expect(ch.useArgs, hasLength(1));
    final args = ch.useArgs.single.single as Map;
    expect(args['resetType'], 'FIVE_HOUR');
    final key = '${args['idempotencyKey']}';
    expect(
      key,
      matches(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      ),
      reason: '幂等键须为标准 UUIDv4——服务端拒收带后缀的键（业务码 3001）',
    );
    expect(
      args['preferredProviderId'],
      'account:bigmodel-individual-coding-plan',
      reason: '与会话页额度快照同一套餐 scope',
    );
    expect(find.text('已重置，额度刷新中'), findsOneWidget);
    expect(ch.count('getEntitlementSnapshot'), 2, reason: '核销后刷新额度');
    expect(ch.count('getCodingPlanResetStatus'), 2, reason: '核销后刷新机会数');
    expect(tester.takeException(), isNull);
  });

  testWidgets('核销 used:false → 提示失败、不刷新、绝不报成功', (tester) async {
    final ch = _ResetChannel(nextResetMs: nextResetMs)
      ..resetStatus = {
        'availableFiveHourResets': [
          {'expireAt': validMs},
        ],
      }
      ..useResult = const <String, dynamic>{'used': false};
    final app = _ResetApp(ch);
    await _pump(tester, app);
    await _openCard(tester);
    await _confirmReset(tester);

    expect(ch.useArgs, hasLength(1));
    expect(find.text('重置失败，请重试'), findsOneWidget);
    expect(find.text('已重置，额度刷新中'), findsNothing);
    expect(ch.count('getEntitlementSnapshot'), 1, reason: '未核销不刷新额度');
    // 上游 v1.1.1：失败先对账一次——读到新的使用记录=其实已生效，按成功
    // 交代（否则用户照提示重试就是又一次核销）。
    expect(ch.count('getCodingPlanResetStatus'), 2, reason: '开卡 1 次 + 失败后对账 1 次');
    expect(tester.takeException(), isNull);
  });

  testWidgets('核销 RPC 抛异常 → 明确失败提示（带原因），不误报成功', (tester) async {
    final ch = _ResetChannel(nextResetMs: nextResetMs)
      ..resetStatus = {
        'availableFiveHourResets': [
          {'expireAt': validMs},
        ],
      }
      ..useResult = Exception('coding_plan_reset_throttled');
    final app = _ResetApp(ch);
    await _pump(tester, app);
    await _openCard(tester);
    await _confirmReset(tester);

    expect(find.textContaining('重置失败'), findsOneWidget);
    expect(find.text('已重置，额度刷新中'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('机会全过期 → 不出重置行', (tester) async {
    final ch = _ResetChannel(nextResetMs: nextResetMs)
      ..resetStatus = {
        'availableFiveHourResets': [
          {'expireAt': expiredMs},
        ],
      };
    final app = _ResetApp(ch);
    await _pump(tester, app);
    await _openCard(tester);
    expect(ch.count('getCodingPlanResetStatus'), 1);
    expect(find.textContaining('可重置额度'), findsNothing, reason: '全过期不显示');
    expect(find.text('重置5小时额度'), findsNothing);
  });

  testWidgets('混合：3 条里仅 1 条未过期 → 只计 1', (tester) async {
    // 服务端 /status 会带回过期项，桌面端展示前剔除（expireAt > now），
    // 手机端走同一公共解析。
    final ch = _ResetChannel(nextResetMs: nextResetMs)
      ..resetStatus = {
        'availableFiveHourResets': [
          {'expireAt': expiredMs},
          {'expireAt': validMs},
          {'expireAt': expiredMs},
        ],
      };
    final app = _ResetApp(ch);
    await _pump(tester, app);
    await _openCard(tester);
    expect(find.text('可重置额度 ×1'), findsOneWidget);
    expect(find.text('可重置额度 ×3'), findsNothing);
  });

  testWidgets('核销在飞期间重复点击不二次发 RPC（busy 锁）', (tester) async {
    final ch = _ResetChannel(nextResetMs: nextResetMs)
      ..resetStatus = {
        'availableFiveHourResets': [
          {'expireAt': validMs},
        ],
      }
      ..usePending = Completer<dynamic>();
    final app = _ResetApp(ch);
    await _pump(tester, app);
    await _openCard(tester);

    await _confirmReset(tester);
    expect(ch.useArgs, hasLength(1));
    // 上游 v1.1.1：在飞期间入口禁用并显示「重置中…」（原色不置灰）。
    expect(find.text('重置中…'), findsOneWidget);

    // 首次核销仍在飞：再点卡内按钮——在飞互斥直接返回，连确认框都不出，
    // 不发第二个 RPC（按钮已禁用，点击落空属预期）。
    await tester.tap(
      find.byKey(const ValueKey('usage-card-reset')),
      warnIfMissed: false,
    );
    await _tick(tester, 6);
    expect(find.text('重置额度？'), findsNothing, reason: '在飞期间拦截，不出确认框');
    expect(ch.useArgs, hasLength(1), reason: '在飞期间重复点击不得二次核销');
    expect(find.text('已重置，额度刷新中'), findsNothing);

    ch.usePending!.complete(const <String, dynamic>{'used': true});
    await _tick(tester);
    expect(find.text('已重置，额度刷新中'), findsOneWidget);
    expect(find.text('重置5小时额度'), findsOneWidget, reason: '完成后入口恢复');
    expect(ch.count('getEntitlementSnapshot'), 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏 320dp + en-US + 1.3x 字号：重置行零溢出、零缺译、按钮触控达标', (tester) async {
    // 宽度是本用例的变量（重置行横向布局）；高度取 1000：测试字体每个
    // 字符全宽，英文文案比真机宽约一倍，上游 v1.1.1 的用量卡加上重置行在
    // 320×800 下会纵向多出 10px（真机英文只占一半宽度，不会触发）。
    tester.view.physicalSize = const Size(320, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    L10n.resetForTest();
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    addTearDown(L10n.resetForTest);

    final ch = _ResetChannel(nextResetMs: nextResetMs)
      ..resetStatus = {
        'availableFiveHourResets': [
          {'expireAt': validMs},
        ],
      };
    final app = _ResetApp(ch);
    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(
          theme: buildAppTheme(),
          // 与 design_guard_test 同款：MaterialApp.builder 注入 1.3 字号。
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(1.3)),
            child: child!,
          ),
          home: const ConversationPage(sessionId: 's1', title: '重置测试'),
        ),
      ),
    );
    await _tick(tester, 12);
    final missingBefore = L10n.missingTranslations.toSet();
    await tester.tap(find.byKey(const ValueKey('status-dot')));
    await _tick(tester);

    expect(find.text('Resettable quota ×1'), findsOneWidget);
    // design_guard 口径：可点元素命中区域短边 ≥48dp（按钮量整体，含
    // 框架 _InputPadding 垫层）。
    final button = find.widgetWithText(TextButton, 'Reset 5-hour quota');
    expect(button, findsOneWidget);
    final size = tester.getSize(button);
    expect(
      size.shortestSide,
      greaterThanOrEqualTo(48),
      reason: '重置按钮命中区短边须 ≥48dp，实测 $size',
    );
    // 开卡（含重置行）新增的缺译为零——会话页其余文案不在本用例
    // 守卫范围，故只断言增量。
    final added = L10n.missingTranslations.difference(missingBefore);
    expect(added, isEmpty, reason: '用量详情卡英文未命中：${added.join(' | ')}');
    expect(tester.takeException(), isNull, reason: '320dp + 1.3x 零溢出');
  });
}
