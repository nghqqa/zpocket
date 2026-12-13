// 会话页额度请求的套餐归属。
//
// 用户报障「当前使用的模型套餐用量显示经常不全或错误」的页面级红绿：
// - 请求只认当前套餐（官方 requirePreferredProvider＋禁用环境变量 API Key）；
// - 家族看当前会话，不再被排在前面的别家会话带偏；
// - 切了套餐立即按新套餐重拉，旧套餐的慢响应后到也不盖新的。
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'package:zpocket/ui/usage_page.dart';

class _ScopeChannel extends ChannelClient {
  _ScopeChannel() : super(sendBody: (_) {});

  /// 每次 getEntitlementSnapshot 的参数与应答闸门（测试决定谁先回）。
  final calls = <Map<String, dynamic>>[];
  final pending = <Completer<dynamic>>[];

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
        calls.add(first);
        pending.add(completer);
        return completer.future;
      default:
        return Future<dynamic>.value(<String, dynamic>{});
    }
  }
}

class _ScopeBridge implements BridgeSession {
  final scripted = _ScopeChannel();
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
  String? get workspaceKey => 'ws-scope';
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

class _ScopeApp extends AppState {
  final _ScopeBridge _bridge = _ScopeBridge();

  /// 会话状态由测试控制（插入顺序即「扫全部会话」的遍历顺序）。
  final states = <String, ConversationState>{};

  @override
  LinkPhase get phase => LinkPhase.online;
  @override
  BridgeSession? get bridge => _bridge;
  @override
  Map<String, ConversationState> get conversationStates => states;
  @override
  Map<String, dynamic>? get activeWorkspace => const {
    'workspaceIdentity': 'ws-scope',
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
          'title': '套餐归属测试',
          'control': {'phase': 'completed'},
          'usage': {
            'contextWindow': {'usedTokens': 500000, 'maxTokens': 1000000},
          },
        },
        savedAt: DateTime.now().millisecondsSinceEpoch,
        byteSize: 1024,
      );
}

/// 把某个会话的 config.provider 设成 [provider]（模拟选模型／配置落地）。
void _useProvider(_ScopeApp app, String sessionId, String provider) {
  final state = app.states[sessionId] ??= ConversationState();
  final snapshot = state.snapshot ?? const <String, dynamic>{};
  state.snapshot = {
    ...snapshot,
    'config': {...?state.config, 'provider': provider},
  };
}

const _codingSnapshot = {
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

void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<_ScopeChannel> pumpPage(WidgetTester tester, _ScopeApp app) async {
    // 用量卡限高 55% 屏高：调高测试表面免去卡内滚动。
    await tester.binding.setSurfaceSize(const Size(412, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const ConversationPage(sessionId: 's1', title: '套餐归属测试'),
        ),
      ),
    );
    await settle(tester);
    return (app.bridge!.channels) as _ScopeChannel;
  }

  /// 点状态环（用量卡开关）。
  Future<void> tapStatusDot(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('status-dot')));
    await settle(tester);
  }

  testWidgets('额度请求只认当前套餐：档位按 provider 认，带官方必带的两项', (tester) async {
    final app = _ScopeApp();
    _useProvider(app, 's1', 'account:bigmodel-team-coding-plan');
    final ch = await pumpPage(tester, app);

    expect(ch.calls, hasLength(1));
    final args = ch.calls.single;
    // 团队版不再被当成个人版去查。
    expect(args['preferredProviderId'], 'account:bigmodel-team-coding-plan');
    expect(args['accountAccess'], {
      'type': 'zhipu-account',
      'accountType': 'bigmodel',
      'mode': 'team-coding-plan',
      'entitled': true,
    });
    expect(args['includeSubscription'], isTrue);
    // 官方每个额度查询都带：不回退到别的来源、不拿环境变量里的用量
    // API Key 冒充套餐额度。
    expect(args['requirePreferredProvider'], isTrue);
    expect(args['allowEnvApiKey'], isFalse);
  });

  testWidgets('家族看当前会话：排在前面的别家会话不会把请求带偏', (tester) async {
    final app = _ScopeApp();
    // 「别的会话」先插入——旧实现扫全部会话取第一个命中，会查成 BigModel。
    _useProvider(app, 'other', 'account:bigmodel-individual-coding-plan');
    _useProvider(app, 's1', 'account:zai-individual-coding-plan');
    final ch = await pumpPage(tester, app);

    expect(
      ch.calls.single['preferredProviderId'],
      'account:zai-individual-coding-plan',
    );
    expect((ch.calls.single['accountAccess'] as Map)['accountType'], 'zai');
  });

  testWidgets('切了套餐立即按新套餐重拉；旧套餐的慢响应后到也不盖新的', (tester) async {
    final app = _ScopeApp();
    _useProvider(app, 's1', 'account:bigmodel-individual-coding-plan');
    final ch = await pumpPage(tester, app);
    // 个人版的请求在途（弱网：迟迟不回）。
    expect(ch.calls, hasLength(1));

    // 用户选了 Start Plan 的模型 → 打开用量卡（页面重建）。
    _useProvider(app, 's1', 'account:bigmodel-start-plan');
    await tapStatusDot(tester);

    // 不等旧响应，马上按新套餐再发一次。
    expect(ch.calls, hasLength(2));
    expect(ch.calls[1]['preferredProviderId'], 'account:bigmodel-start-plan');

    // 新套餐先回：卡片按 Start Plan 画。
    ch.pending[1].complete(_startSnapshot);
    await settle(tester);
    expect(find.text('今日余额'), findsOneWidget);
    expect(find.text('GLM-5.4'), findsOneWidget);

    // 旧套餐的慢响应后到：必须丢弃，不得把卡片换回个人版的额度。
    ch.pending[0].complete(_codingSnapshot);
    await settle(tester);
    expect(find.text('今日余额'), findsOneWidget);
    expect(find.text('5 小时'), findsNothing);
    expect(ch.calls, hasLength(2), reason: '旧响应不得再触发一轮重拉');
  });

  testWidgets('已有旧套餐快照时切套餐：作废旧快照并按新套餐重拉', (tester) async {
    final app = _ScopeApp();
    _useProvider(app, 's1', 'account:bigmodel-individual-coding-plan');
    final ch = await pumpPage(tester, app);
    ch.pending[0].complete(_codingSnapshot);
    await settle(tester);
    await tapStatusDot(tester);
    expect(find.text('5 小时'), findsOneWidget);
    expect(find.textContaining('42.0%'), findsOneWidget);

    _useProvider(app, 's1', 'account:bigmodel-start-plan');
    await tapStatusDot(tester); // 关
    await tapStatusDot(tester); // 开：发现套餐变了

    expect(ch.calls, hasLength(2));
    expect(ch.calls[1]['preferredProviderId'], 'account:bigmodel-start-plan');
    ch.pending[1].complete(_startSnapshot);
    await settle(tester);
    expect(find.text('今日余额'), findsOneWidget);
    expect(find.text('5 小时'), findsNothing);
  });

  testWidgets('用量页：按正在看的会话定家族与档位（团队版），请求只认这一档', (tester) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('companion/timezone'),
      (call) async => 'Asia/Shanghai',
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        const MethodChannel('companion/timezone'),
        null,
      ),
    );
    final app = _ScopeApp();
    // 另一个 BigModel 个人版会话排在前面；正在看的是 Z.AI 团队版会话。
    _useProvider(app, 'other', 'account:bigmodel-individual-coding-plan');
    _useProvider(app, 's1', 'account:zai-team-coding-plan');
    app.viewingSessionId = 's1';
    app.uiPrefs.debugMarkLoadedForTest();
    final ch = app.bridge!.channels as _ScopeChannel;
    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: const MaterialApp(home: UsagePage()),
      ),
    );
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 300));
      // 没开通 → 回 no_plan → 页面落错误态。
      if (ch.calls.isNotEmpty) {
        for (final c in ch.pending) {
          if (!c.isCompleted) {
            c.complete(const {'unavailableReason': 'no_plan'});
          }
        }
      }
      if (find.text('暂无有效编程套餐。').evaluate().isNotEmpty) break;
    }

    expect(ch.calls, isNotEmpty);
    expect(
      ch.calls.first['preferredProviderId'],
      'account:zai-team-coding-plan',
      reason: '此前团队版被归成个人版、家族取扫到的第一个会话',
    );
    expect(ch.calls.first['requirePreferredProvider'], isTrue);
    expect(ch.calls.first['allowEnvApiKey'], isFalse);
    expect(find.text('暂无有效编程套餐。'), findsOneWidget);
    // 错误态下档位切换行仍在（用量页 Start Plan 档切换），且团队档已被选中。
    final teamChip = find.byKey(
      const ValueKey('plan-kind-error-team-coding-plan'),
    );
    expect(teamChip, findsOneWidget);
    expect(
      tester.widget<ChoiceChip>(teamChip).selected,
      isTrue,
      reason: '正在看的会话是团队版，首载应落在团队档',
    );
    expect(
      find.byKey(const ValueKey('plan-kind-error-individual-coding-plan')),
      findsOneWidget,
    );
  });
}
