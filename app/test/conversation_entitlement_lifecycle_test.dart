// 会话页套餐额度取数的生命周期。
//
// 覆盖 plan_scope 定归属之后的取数时序问题：
// - 切套餐作废旧快照时没清「新鲜判据」，失败退避被压住最长 10 分钟；
// - 重置机会状态没有代际守卫，旧套餐的慢响应写回新套餐的卡；
// - 档位/家族推断不对称（缓存预渲、无 provider 兜底、闲时/高速派生 provider）；
// - 上次失败且无缓存时发现不了套餐变化；
// - 冷启首帧抢跑一次错套餐请求。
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
import 'package:zpocket/ui/conversation_page.dart';

class _LifecycleChannel extends ChannelClient {
  _LifecycleChannel() : super(sendBody: (_) {});

  /// 每次请求的参数与应答闸门（测试决定谁先回）。
  final entitlementCalls = <Map<String, dynamic>>[];
  final entitlementPending = <Completer<dynamic>>[];
  final resetCalls = <Map<String, dynamic>>[];
  final resetPending = <Completer<dynamic>>[];

  @override
  Future<dynamic> call(
    String channel,
    String method,
    List<Object?> args, {
    Duration timeout = const Duration(seconds: 30),
  }) {
    final first = args.isNotEmpty && args.first is Map
        ? Map<String, dynamic>.from(args.first as Map)
        : <String, dynamic>{};
    switch (method) {
      case 'getEntitlementSnapshot':
        final completer = Completer<dynamic>();
        entitlementCalls.add(first);
        entitlementPending.add(completer);
        return completer.future;
      case 'getCodingPlanResetStatus':
        final completer = Completer<dynamic>();
        resetCalls.add(first);
        resetPending.add(completer);
        return completer.future;
      default:
        return Future<dynamic>.value(<String, dynamic>{});
    }
  }
}

class _LifecycleBridge implements BridgeSession {
  final scripted = _LifecycleChannel();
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
  String? get workspaceKey => 'ws-lifecycle';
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

class _LifecycleApp extends AppState {
  _LifecycleApp({this.cacheConfig});

  final _LifecycleBridge _bridge = _LifecycleBridge();

  /// 缓存预渲层（snapshotControl）里额外携带的 config；null＝不带。
  final Map<String, dynamic>? cacheConfig;

  /// 会话状态由测试控制。
  final states = <String, ConversationState>{};

  @override
  LinkPhase get phase => LinkPhase.online;
  @override
  BridgeSession? get bridge => _bridge;
  @override
  Map<String, ConversationState> get conversationStates => states;
  @override
  Map<String, dynamic>? get activeWorkspace => const {
    'workspaceIdentity': 'ws-lifecycle',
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
          'title': '额度生命周期测试',
          'control': {'phase': 'completed'},
          if (cacheConfig != null) 'config': cacheConfig,
          'usage': {
            'contextWindow': {'usedTokens': 500000, 'maxTokens': 1000000},
          },
        },
        savedAt: DateTime.now().millisecondsSinceEpoch,
        byteSize: 1024,
      );
}

/// 把某个会话的 config.provider 设成 [provider]（模拟选模型／配置落地）。
void _useProvider(_LifecycleApp app, String sessionId, String provider) {
  final state = app.states[sessionId] ??= ConversationState();
  final snapshot = state.snapshot ?? const <String, dynamic>{};
  state.snapshot = {
    ...snapshot,
    'config': {...?state.config, 'provider': provider},
  };
}

const _individualSnapshot = {
  'provider': {
    'id': 'account:bigmodel-individual-coding-plan',
    'name': 'BigModel - Coding Plan',
  },
  'quota': {
    'limits': [
      {'type': 'TOKENS_LIMIT', 'unit': 3, 'number': 5, 'percentage': 58},
    ],
  },
};

const _teamSnapshot = {
  'provider': {
    'id': 'account:bigmodel-team-coding-plan',
    'name': 'BigModel - Team Coding Plan',
  },
  'quota': {
    'limits': [
      {'type': 'TOKENS_LIMIT', 'unit': 3, 'number': 5, 'percentage': 20},
    ],
  },
};

const _startSnapshot = {
  'provider': {
    'id': 'account:bigmodel-start-plan',
    'name': 'BigModel - Start Plan',
  },
  'quota': {
    'level': 'Start',
    'limits': [
      {
        'type': 'ent-a',
        'number': 1000,
        'remaining': 400,
        'usageDetails': [
          {'modelCode': 'glm-5.4', 'displayName': 'GLM-5.4'},
        ],
      },
    ],
  },
};

Map<String, dynamic> _resetSnapshot() => {
  'availableFiveHourResets': [
    {
      'expireAt': DateTime.now()
          .add(const Duration(hours: 2))
          .millisecondsSinceEpoch,
    },
  ],
};

void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  var pumpSeq = 0;

  /// 每次 pump 换一个 title（widget 不相等才会走重建；同 key 保 State）。
  Future<void> pumpPage(WidgetTester tester, _LifecycleApp app) async {
    await tester.binding.setSurfaceSize(const Size(412, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: ConversationPage(
            sessionId: 's1',
            title: '额度生命周期 ${pumpSeq++}',
          ),
        ),
      ),
    );
    await settle(tester);
  }

  /// 强制整页重建（模拟父层/状态通知触发的下一帧）。
  Future<void> rebuildPage(WidgetTester tester, _LifecycleApp app) async {
    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: ConversationPage(
            sessionId: 's1',
            title: '额度生命周期 ${pumpSeq++}',
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> tapStatusDot(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('status-dot')));
    await settle(tester);
  }

  _LifecycleChannel channelOf(_LifecycleApp app) =>
      app.bridge!.channels as _LifecycleChannel;

  tearDown(() => ConversationPage.debugEntitlementNow = null);

  testWidgets('切套餐后首次拉取失败：失败退避仍能重拉（不被 10 分钟新鲜判据压住）', (
    tester,
  ) async {
    final app = _LifecycleApp();
    _useProvider(app, 's1', 'account:bigmodel-individual-coding-plan');
    await pumpPage(tester, app);
    final ch = channelOf(app);

    // 首次成功：打下 loadedAt（新鲜判据生效）。
    expect(ch.entitlementCalls, hasLength(1));
    ch.entitlementPending[0].complete(_individualSnapshot);
    await settle(tester);

    // 切到另一个套餐的模型 → 旧快照作废并按新套餐重拉。
    _useProvider(app, 's1', 'account:bigmodel-start-plan');
    await rebuildPage(tester, app);
    expect(ch.entitlementCalls, hasLength(2));
    expect(
      ch.entitlementCalls[1]['preferredProviderId'],
      'account:bigmodel-start-plan',
    );

    // 这次失败：卡片挂着「稍后自动重试」，退避应从这一刻起算。
    ch.entitlementPending[1].completeError(StateError('weak network'));
    await settle(tester);

    // 过了退避间隔（1 分钟）后的下一帧应当重拉；若清快照时没清
    // loadedAt，旧的「成功」还在 10 分钟新鲜窗口内，这里会一直不拉。
    ConversationPage.debugEntitlementNow = () =>
        DateTime.now().add(const Duration(seconds: 61));
    await rebuildPage(tester, app);

    expect(
      ch.entitlementCalls,
      hasLength(3),
      reason: '套餐变化的失败后，退避到点必须重拉，不能被旧 loadedAt 压住',
    );
    expect(
      ch.entitlementCalls[2]['preferredProviderId'],
      'account:bigmodel-start-plan',
    );
  });

  testWidgets('切套餐时在途的重置机会旧响应不写回新套餐卡片', (tester) async {
    final app = _LifecycleApp();
    _useProvider(app, 's1', 'account:bigmodel-individual-coding-plan');
    await pumpPage(tester, app);
    final ch = channelOf(app);

    ch.entitlementPending[0].complete(_individualSnapshot);
    await settle(tester);
    // 开卡：拉一次重置机会（旧套餐，响应压住不回）。
    await tapStatusDot(tester);
    expect(ch.resetCalls, hasLength(1));
    expect(
      ch.resetCalls.single['preferredProviderId'],
      'account:bigmodel-individual-coding-plan',
    );

    // 卡开着切套餐。
    _useProvider(app, 's1', 'account:bigmodel-start-plan');
    await rebuildPage(tester, app);
    expect(ch.entitlementCalls, hasLength(2));

    // 新套餐的额度先回来（卡片四档区渲染出来，重置行才有落点）。
    ch.entitlementPending[1].complete(_startSnapshot);
    await settle(tester);
    expect(find.text('今日余额'), findsOneWidget);

    // 旧套餐的那次重置状态现在才回来。
    ch.resetPending[0].complete(_resetSnapshot());
    await settle(tester);

    expect(
      find.textContaining('可重置额度'),
      findsNothing,
      reason: '旧套餐的重置机会不得写进新套餐的卡',
    );
  });

  testWidgets('挂起的模型选择接入额度请求（页面级接线）', (tester) async {
    final app = _LifecycleApp();
    _useProvider(app, 's1', 'account:bigmodel-individual-coding-plan');
    await pumpPage(tester, app);
    final ch = channelOf(app);

    ch.entitlementPending[0].complete(_individualSnapshot);
    await settle(tester);
    await tapStatusDot(tester);

    // 模型弹层选型（onDraftModel 等价接线：挂起 + 触发刷新）。
    final pageState = tester.state(find.byType(ConversationPage)) as dynamic;
    pageState.debugDraftModelForTest('account:bigmodel-start-plan', 'glm-5.4');
    await settle(tester);

    expect(ch.entitlementCalls, hasLength(2));
    expect(
      ch.entitlementCalls.last['preferredProviderId'],
      'account:bigmodel-start-plan',
      reason: '挂起的模型选择必须进入额度请求',
    );
    expect(
      (ch.entitlementCalls.last['accountAccess'] as Map)['mode'],
      'start-plan',
    );
  });

  testWidgets('没有任何 provider 的页面：其余会话的 Start Plan 兜底并画今日余额', (
    tester,
  ) async {
    final app = _LifecycleApp();
    // 当前页没有任何 provider；其余会话里有一个 Start Plan。
    _useProvider(app, 'other', 'account:bigmodel-start-plan');
    await pumpPage(tester, app);
    final ch = channelOf(app);

    expect(
      ch.entitlementCalls.single['preferredProviderId'],
      'account:bigmodel-start-plan',
      reason: '档位与家族都要走其余会话兜底',
    );
    expect(
      (ch.entitlementCalls.single['accountAccess'] as Map)['mode'],
      'start-plan',
    );

    ch.entitlementPending[0].complete(_startSnapshot);
    await settle(tester);
    await tapStatusDot(tester);
    expect(
      find.text('今日余额'),
      findsOneWidget,
      reason: '兜底档位要传给卡片，不能是 null 静音',
    );
  });

  testWidgets('闲时派生 provider：回 not_configured 就换下一档，查到为止（最多三发）', (
    tester,
  ) async {
    final app = _LifecycleApp();
    _useProvider(app, 's1', 'account:bigmodel-offpeak-idle-plan');
    await pumpPage(tester, app);
    final ch = channelOf(app);

    // 派生入口没有独立档位，也没有其余会话可参照：先按个人档查。
    expect(
      ch.entitlementCalls.single['preferredProviderId'],
      'account:bigmodel-individual-coding-plan',
    );
    ch.entitlementPending[0].complete(const {
      'unavailableReason': 'not_configured',
    });
    await settle(tester);

    // 个人档不是账号的当前套餐 → 换下一档（Start），再不是才轮到团队。
    expect(ch.entitlementCalls, hasLength(2));
    expect(
      ch.entitlementCalls[1]['preferredProviderId'],
      'account:bigmodel-start-plan',
    );
    ch.entitlementPending[1].complete(const {
      'unavailableReason': 'not_configured',
    });
    await settle(tester);

    expect(ch.entitlementCalls, hasLength(3));
    expect(
      ch.entitlementCalls[2]['preferredProviderId'],
      'account:bigmodel-team-coding-plan',
    );
    ch.entitlementPending[2].complete(_teamSnapshot);
    await settle(tester);

    await tapStatusDot(tester);
    expect(
      find.text('5 小时'),
      findsOneWidget,
      reason: '按团队档拿到的数据要按四档画出来；到点后不再发第四发',
    );
    expect(ch.entitlementCalls, hasLength(3));
  });

  testWidgets('闲时派生 provider：其余会话给的是 Start Plan 而账号实际是团队——逐档重查到团队档', (
    tester,
  ) async {
    final app = _LifecycleApp();
    // 其余会话还留着 Start Plan 的旧选型；当前页是闲时模型。
    _useProvider(app, 'other', 'account:bigmodel-start-plan');
    _useProvider(app, 's1', 'account:bigmodel-offpeak-idle-plan');
    await pumpPage(tester, app);
    final ch = channelOf(app);

    // 先按其余会话给的 Start Plan 查。
    expect(
      ch.entitlementCalls.single['preferredProviderId'],
      'account:bigmodel-start-plan',
    );
    ch.entitlementPending[0].complete(const {
      'unavailableReason': 'not_configured',
    });
    await settle(tester);

    // 账号的当前套餐是团队：不能停在「Start Plan 未开通」，要换下一档
    // 查到为止。
    expect(ch.entitlementCalls, hasLength(2));
    expect(
      ch.entitlementCalls[1]['preferredProviderId'],
      'account:bigmodel-team-coding-plan',
    );
    ch.entitlementPending[1].complete(_teamSnapshot);
    await settle(tester);

    await tapStatusDot(tester);
    expect(find.text('5 小时'), findsOneWidget);
  });

  testWidgets('缓存预渲层带 config：首条请求就按预渲层的套餐发', (tester) async {
    final app = _LifecycleApp(
      cacheConfig: const {'provider': 'account:bigmodel-start-plan'},
    );
    // 活状态里没有 provider（config 尚未回填）。
    await pumpPage(tester, app);
    final ch = channelOf(app);

    expect(ch.entitlementCalls, hasLength(1));
    expect(
      ch.entitlementCalls.single['preferredProviderId'],
      'account:bigmodel-start-plan',
      reason: '首帧没有活 config 时按缓存预渲层的套餐查，不能先抢跑发一条个人档',
    );
  });

  testWidgets('普通的额度重拉不打断在途的重置机会（仍会上屏）', (tester) async {
    final app = _LifecycleApp();
    _useProvider(app, 's1', 'account:bigmodel-individual-coding-plan');
    await pumpPage(tester, app);
    final ch = channelOf(app);

    ch.entitlementPending[0].complete(_individualSnapshot);
    await settle(tester);
    // 开卡：重置机会在途，压住不回。
    await tapStatusDot(tester);
    expect(ch.resetCalls, hasLength(1));

    // 额度过了新鲜期 → 普通重拉（套餐没变）。
    ConversationPage.debugEntitlementNow = () =>
        DateTime.now().add(const Duration(minutes: 11));
    await rebuildPage(tester, app);
    expect(ch.entitlementCalls, hasLength(2));
    ch.entitlementPending[1].complete(_individualSnapshot);
    await settle(tester);

    // 在途的那次重置机会现在回来：套餐没变，照常上屏。
    ch.resetPending[0].complete(_resetSnapshot());
    await settle(tester);

    expect(
      find.textContaining('可重置额度'),
      findsWidgets,
      reason: '只有套餐/归属变了才作废在途的重置机会；普通重拉不该把它丢掉',
    );
  });

  testWidgets('上次失败且无缓存：切套餐后立即按新套餐重拉', (tester) async {
    final app = _LifecycleApp();
    _useProvider(app, 's1', 'account:bigmodel-individual-coding-plan');
    await pumpPage(tester, app);
    final ch = channelOf(app);

    // 首次请求失败：无缓存、不在 loading。
    ch.entitlementPending[0].completeError(StateError('offline'));
    await settle(tester);
    expect(ch.entitlementCalls, hasLength(1));

    // 切到另一个套餐：失败退避远未到点，但套餐变了必须立即重拉。
    _useProvider(app, 's1', 'account:bigmodel-start-plan');
    await rebuildPage(tester, app);

    expect(ch.entitlementCalls, hasLength(2));
    expect(
      ch.entitlementCalls[1]['preferredProviderId'],
      'account:bigmodel-start-plan',
    );
  });
}
