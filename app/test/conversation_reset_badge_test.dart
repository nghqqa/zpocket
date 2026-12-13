import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/cache_policy.dart';
import 'package:zpocket/transport/channel_client.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/rpc_frame_transport.dart';
import 'package:zpocket/ui/coding_plan_reset.dart';
import 'package:zpocket/ui/conversation_page.dart';

/// 会话页用量卡里的「可重置额度」入口：开卡时状态要加载、核销请求的
/// 幂等键要是纯 UUID、在飞期间入口禁用、失败原因要看得懂。
///
/// 背景：此前开卡从不拉重置机会状态（只在开卡期间切套餐才拉），入口
/// 实际从不出现；核销请求的幂等键也不是 UUID，服务端会按参数错误拒绝。
///
/// 核销不可撤回：机会到期后不得再点；结果未明（超时）时重试复用原键、
/// 先对账，上一次已生效就不再发（官方 use 幂等契约，与用量页入口同桶）。

final RegExp _uuidV4 = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

class _BadgeChannel extends ChannelClient {
  _BadgeChannel() : super(sendBody: (_) {});

  Map<String, dynamic>? resetStatus;
  Object? useError;
  Completer<dynamic>? usePending;

  final calls = <({String method, Map<String, dynamic> args})>[];

  Iterable<Map<String, dynamic>> argsOf(String method) =>
      calls.where((c) => c.method == method).map((c) => c.args);

  @override
  Future<dynamic> call(
    String channel,
    String method,
    List<Object?> args, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final first = args.isNotEmpty && args.first is Map
        ? Map<String, dynamic>.from(args.first as Map)
        : <String, dynamic>{};
    calls.add((method: method, args: first));
    switch (method) {
      case 'getEntitlementSnapshot':
        // 额度卡只在实际用到套餐限额时渲染「剩余额度」区——重置入口
        // 挂在这个区里，所以必须带一条 5 小时限额。
        return {
          'quota': {
            'limits': [
              {
                'type': 'TOKENS_LIMIT',
                'unit': 3,
                'number': 5,
                'percentage': 58,
              },
            ],
          },
        };
      case 'getCodingPlanResetStatus':
        return resetStatus ?? <String, dynamic>{};
      case 'useCodingPlanReset':
        final pending = usePending;
        if (pending != null) return pending.future;
        if (useError != null) throw useError!;
        return {'used': true};
      default:
        return <String, dynamic>{};
    }
  }
}

class _BadgeBridge implements BridgeSession {
  final scripted = _BadgeChannel();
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
  ChannelClient get channels => scripted;
  @override
  String? get workspaceKey => 'ws-badge';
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

class _BadgeApp extends AppState {
  final _BadgeBridge _bridge = _BadgeBridge();
  @override
  LinkPhase get phase => LinkPhase.online;
  @override
  BridgeSession? get bridge => _bridge;
  @override
  Map<String, dynamic>? get activeWorkspace => const {
    'workspaceIdentity': 'ws-badge',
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

void main() {
  // 核销轨迹与申领节流是进程级的（跨页面实例保持）：用例之间要清干净。
  setUp(() {
    ResetUseLedger.debugClear();
    ResetOpportunityGate.debugClear();
  });
  tearDown(() {
    ResetUseLedger.debugClear();
    ResetOpportunityGate.debugClear();
  });

  /// 连续推进帧，等异步加载与弹层动画收尾。
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }


  Future<_BadgeChannel> pumpPage(
    WidgetTester tester, {
    Map<String, dynamic>? resetStatus,
  }) async {
    // 用量卡限高 55% 屏高：调高测试表面免去卡内滚动。
    await tester.binding.setSurfaceSize(const Size(412, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = _BadgeApp();
    final channel = app.bridge!.channels as _BadgeChannel;
    channel.resetStatus = resetStatus;
    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const ConversationPage(sessionId: 's1', title: '重置测试'),
        ),
      ),
    );
    await settle(tester);
    return channel;
  }

  /// 打开用量卡（状态环是开关）。
  Future<void> openCard(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('status-dot')));
    await settle(tester);
  }

  Map<String, dynamic> fiveHourOpportunity() => {
    'availableFiveHourResets': [
      {
        'expireAt': DateTime.now()
            .add(const Duration(hours: 1))
            .millisecondsSinceEpoch,
      },
    ],
  };

  Finder confirmButton() => find.descendant(
    of: find.byType(AlertDialog),
    matching: find.widgetWithText(FilledButton, '重置'),
  );

  /// 入口钮（TextButton.icon 的运行时类型是子类）；在飞期间文字变「重置中…」。
  Finder entryButton([String label = '重置5小时额度']) => find.ancestor(
    of: find.text(label),
    matching: find.byWidgetPredicate((w) => w is TextButton),
  );

  void noGuard() {
    resetConfirmGuardWindow = Duration.zero;
    addTearDown(
      () => resetConfirmGuardWindow = const Duration(milliseconds: 500),
    );
  }

  testWidgets('开卡即加载重置机会状态，入口出现', (tester) async {
    final channel = await pumpPage(
      tester,
      resetStatus: fiveHourOpportunity(),
    );
    expect(find.textContaining('可重置额度'), findsNothing,
        reason: '前置：卡未开');
    await openCard(tester);
    expect(channel.argsOf('getCodingPlanResetStatus'), hasLength(1),
        reason: '开卡要拉一次重置机会状态——此前从不拉，入口从不出现');
    expect(find.text('可重置额度 ×1'), findsOneWidget);
    // 与用量页徽标同一个图标：emoji 在部分机型缺字形，会显示成方块。
    expect(find.byIcon(Icons.redeem_outlined), findsOneWidget);
    expect(find.text('重置5小时额度'), findsOneWidget);
  });

  testWidgets('机会已到期：入口不再显示', (tester) async {
    final expired = DateTime.now()
        .subtract(const Duration(seconds: 5))
        .millisecondsSinceEpoch;
    final channel = await pumpPage(
      tester,
      resetStatus: {
        'availableFiveHourResets': [
          {'expireAt': expired},
        ],
      },
    );
    await openCard(tester);
    expect(channel.argsOf('getCodingPlanResetStatus'), hasLength(1),
        reason: '前置：状态已加载');
    expect(find.textContaining('可重置额度'), findsNothing,
        reason: '卡片没有周期刷新，到期的那张不得继续算作可用');
  });

  testWidgets('核销请求带纯 UUID 幂等键与 FIVE_HOUR 类型', (tester) async {
    noGuard();
    final channel = await pumpPage(
      tester,
      resetStatus: fiveHourOpportunity(),
    );
    await openCard(tester);
    await tester.tap(find.text('重置5小时额度'));
    await settle(tester);
    expect(find.text('重置额度？'), findsOneWidget);
    await tester.tap(confirmButton());
    await settle(tester);

    final use = channel.argsOf('useCodingPlanReset').toList();
    expect(use, hasLength(1));
    expect(
      use.single['idempotencyKey'],
      matches(_uuidV4),
      reason: '服务端按 UUID 校验幂等键',
    );
    expect(use.single['resetType'], 'FIVE_HOUR');
    expect(find.text('已重置，额度刷新中'), findsOneWidget);
  });

  testWidgets('核销在飞期间入口禁用；完成后恢复', (tester) async {
    noGuard();
    final channel = await pumpPage(
      tester,
      resetStatus: fiveHourOpportunity(),
    );
    await openCard(tester);
    await tester.tap(find.text('重置5小时额度'));
    await settle(tester);
    channel.usePending = Completer<dynamic>();
    await tester.tap(confirmButton());
    // 等确认框的收起动画走完；核销请求仍挂起。
    await settle(tester);

    expect(
      tester.widget<TextButton>(entryButton('重置中…')).onPressed,
      isNull,
      reason: '在飞期再点会带新幂等键多扣一张机会',
    );
    // 确认框已收起，重复点击无入口可达。
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('重置中…'), findsOneWidget,
        reason: '在飞状态文字与图标一起变，只转圈不够明显');
    expect(
      tester
          .widget<TextButton>(entryButton('重置中…'))
          .style
          ?.foregroundColor
          ?.resolve({WidgetState.disabled}),
      isNotNull,
      reason: '在飞是进行中不是不可用：保持原色，不用禁用态的浅灰',
    );
    expect(
      tester
          .widget<CircularProgressIndicator>(find.byType(CircularProgressIndicator))
          .color,
      isNotNull,
      reason: '进度环不跟按钮前景色走，须显式给色才与同排文字同色',
    );

    channel.usePending!.complete({'used': true});
    await settle(tester);
    expect(channel.argsOf('useCodingPlanReset'), hasLength(1));
    expect(find.text('重置5小时额度'), findsOneWidget);
    expect(tester.widget<TextButton>(entryButton()).onPressed, isNotNull);
  });

  testWidgets('核销被服务端拒绝：失败原因用人话上屏', (tester) async {
    noGuard();
    final channel = await pumpPage(
      tester,
      resetStatus: fiveHourOpportunity(),
    );
    channel.useError = ChannelRpcError(
      'coding_plan_reset_api_error:3101 (x-request-id:demo)',
      null,
    );
    await openCard(tester);
    await tester.tap(find.text('重置5小时额度'));
    await settle(tester);
    await tester.tap(confirmButton());
    await settle(tester);
    expect(find.textContaining('当前账号没有可重置的编程套餐'), findsOneWidget);
    expect(find.textContaining('ChannelRpcError'), findsNothing,
        reason: '原始错误串不上屏');
  });

  testWidgets('确认框防连点：窗口内的点击按取消处理', (tester) async {
    final channel = await pumpPage(
      tester,
      resetStatus: fiveHourOpportunity(),
    );
    resetConfirmGuardWindow = const Duration(hours: 1);
    addTearDown(
      () => resetConfirmGuardWindow = const Duration(milliseconds: 500),
    );
    await openCard(tester);
    await tester.tap(find.text('重置5小时额度'));
    await settle(tester);
    await tester.tap(confirmButton());
    await settle(tester);
    expect(channel.argsOf('useCodingPlanReset'), isEmpty,
        reason: '连点穿透不得核销');
    expect(find.byType(AlertDialog), findsNothing, reason: '按取消收起');
  });

  testWidgets('核销超时后重试：复用上一次的幂等键', (tester) async {
    noGuard();
    final channel = await pumpPage(
      tester,
      resetStatus: fiveHourOpportunity(),
    );
    // 请求超时：服务端可能其实已经处理，带新键重试会多扣一张机会。
    channel.useError = TimeoutException('use rpc timed out');
    await openCard(tester);
    await tester.tap(find.text('重置5小时额度'));
    await settle(tester);
    await tester.tap(confirmButton());
    await settle(tester);
    expect(find.text('重置请求超时，请检查网络后重试'), findsOneWidget);
    final firstKey =
        channel.argsOf('useCodingPlanReset').single['idempotencyKey'];
    // 让失败提示条（6s）先走完，后面的提示才不会排在它后面。
    await tester.pump(const Duration(seconds: 7));

    channel.useError = null;
    await tester.tap(find.text('重置5小时额度'));
    await settle(tester);
    await tester.tap(confirmButton());
    await settle(tester);
    final use = channel.argsOf('useCodingPlanReset').toList();
    expect(use, hasLength(2));
    expect(use[1]['idempotencyKey'], firstKey);
    expect(find.text('已重置，额度刷新中'), findsOneWidget);
  });

  testWidgets('核销超时但服务端其实已处理：按成功提示，不叫用户重试', (tester) async {
    noGuard();
    final channel = await pumpPage(
      tester,
      resetStatus: fiveHourOpportunity(),
    );
    channel.useError = TimeoutException('use rpc timed out');
    await openCard(tester);
    await tester.tap(find.text('重置5小时额度'));
    await settle(tester);
    // 请求超时，但服务端已经核销：机会没了、使用历史多了新的一条。
    channel.resetStatus = {
      'availableFiveHourResets': <Object>[],
      'latestFiveHourResetHistory': {
        'usedAt': DateTime.now().millisecondsSinceEpoch,
      },
    };
    await tester.tap(confirmButton());
    await settle(tester);
    // 此前照旧提示「重置请求超时，请检查网络后重试」——用户照提示再点，
    // 就是又扣一张。
    expect(find.text('已重置，额度刷新中'), findsOneWidget);
    expect(find.text('重置请求超时，请检查网络后重试'), findsNothing);
    expect(channel.argsOf('useCodingPlanReset'), hasLength(1));
    expect(find.textContaining('可重置额度'), findsNothing,
        reason: '机会已用掉，入口消失');
  });

  testWidgets('超时后对账显示上一次已生效且仍有余量：重试被拦下，不多扣', (tester) async {
    noGuard();
    final two = {
      'availableFiveHourResets': [
        for (var i = 1; i <= 2; i++)
          {
            'expireAt': DateTime.now()
                .add(Duration(hours: 1 + i))
                .millisecondsSinceEpoch,
          },
      ],
    };
    final channel = await pumpPage(tester, resetStatus: two);
    channel.useError = TimeoutException('use rpc timed out');
    await openCard(tester);
    await tester.tap(find.text('重置5小时额度'));
    await settle(tester);
    await tester.tap(confirmButton());
    await settle(tester);
    expect(find.text('重置请求超时，请检查网络后重试'), findsOneWidget);
    expect(channel.argsOf('useCodingPlanReset'), hasLength(1));
    await tester.pump(const Duration(seconds: 7));

    // 重试时对账读到：上一次已生效，还剩一张——不得再发。
    final remaining =
        two['availableFiveHourResets']![1] as Map<String, dynamic>;
    channel.resetStatus = {
      'availableFiveHourResets': [remaining],
      'latestFiveHourResetHistory': {
        'usedAt': DateTime.now().millisecondsSinceEpoch,
      },
    };
    await tester.tap(find.text('重置5小时额度'));
    await settle(tester);
    await tester.tap(confirmButton());
    await settle(tester);
    expect(channel.argsOf('useCodingPlanReset'), hasLength(1));
    expect(find.text('上一次重置已生效，无需重复操作'), findsOneWidget);
    expect(find.text('可重置额度 ×1'), findsOneWidget, reason: '余下一张照常显示');
  });

  testWidgets('核销超时后对账显示上一次已生效：不再发第二次核销', (tester) async {
    noGuard();
    final channel = await pumpPage(
      tester,
      resetStatus: fiveHourOpportunity(),
    );
    channel.useError = TimeoutException('use rpc timed out');
    await openCard(tester);
    await tester.tap(find.text('重置5小时额度'));
    await settle(tester);
    await tester.tap(confirmButton());
    await settle(tester);
    // 服务端其实已经核销：机会没了、使用历史多了新的一条。入口还停在
    // 旧快照上（卡片没有周期刷新），这一下点击必须先对账。
    await tester.pump(const Duration(seconds: 7)); // 失败提示条走完
    channel.resetStatus = {
      'availableFiveHourResets': <Object>[],
      'latestFiveHourResetHistory': {
        'usedAt': DateTime.now().millisecondsSinceEpoch,
      },
    };
    await tester.tap(find.text('重置5小时额度'));
    await settle(tester);
    await tester.tap(confirmButton());
    await settle(tester);
    expect(channel.argsOf('useCodingPlanReset'), hasLength(1),
        reason: '上一次已生效，不得再发');
    expect(find.text('上一次重置已生效，无需重复操作'), findsOneWidget);
  });
}
