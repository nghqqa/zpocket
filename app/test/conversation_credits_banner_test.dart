import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/transport/channel_client.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/rpc_frame_transport.dart';
import 'package:zpocket/ui/conversation_page.dart';

/// 会话页个人额度横幅的真实状态链路：实时 config/control → entitlement →
/// client-config 灰度 → credits → 文案。无加油包能力的旧桌面静默不显示。
class _Call {
  final String channel;
  final String method;
  _Call(this.channel, this.method);
}

class _Channel extends ChannelClient {
  _Channel() : super(sendBody: (_) {});
  final calls = <_Call>[];
  bool rollout = true;
  Map<String, dynamic>? entitlement;
  Map<String, dynamic>? credits;

  @override
  Future<dynamic> call(
    String channel,
    String method,
    List<Object?> args, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    calls.add(_Call(channel, method));
    if (channel == Channels.usageStats && method == 'getEntitlementSnapshot') {
      return entitlement;
    }
    if (channel == Channels.clientConfig && method == 'getSnapshot') {
      return {
        'codingPlanBoosterPack': {'bigmodel': rollout},
      };
    }
    if (channel == Channels.usageStats && method == 'getCodingPlanCredits') {
      return credits;
    }
    return const {};
  }
}

class _Bridge implements BridgeSession {
  final _Channel channel = _Channel();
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
  String? get workspaceKey => 'ws-personal-banner';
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

class _Sub implements ConversationSubscription {
  _Sub(this.state);
  @override
  final ConversationState state;
  @override
  bool get hasLiveFrames => true;
  @override
  String? get subscriptionId => 'sub-personal';
  @override
  bool get isDisposed => false;
  @override
  String get topic => 'conversation/s-personal';
  @override
  Future<void> dispose() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _App extends AppState {
  _App(this.state, this.bridge);
  final ConversationState state;
  @override
  final BridgeSession bridge;
  @override
  LinkPhase get phase => LinkPhase.online;
  @override
  Map<String, ConversationState> get conversationStates => {
    's-personal': state,
  };
  @override
  Future<ConversationSubscription> ensureConversation(
    String sessionId, {
    Object? seedCacheEntry,
  }) async => _Sub(state);
}

ConversationState _state({String? errorCode}) => ConversationState()
  ..applySeed(
    ConversationSeed(
      rows: const [
        {'rowId': 1, 'kind': 'userInput', 'text': '继续'},
      ],
      logEpoch: 'e1',
      seq: 1,
      firstRowId: 1,
      totalCount: 1,
      snapshot: {
        'title': '个人额度',
        'config': {
          'provider': 'account:bigmodel-individual-coding-plan',
          'model': 'glm-5.4',
        },
        'control': {
          'phase': 'completed',
          if (errorCode != null)
            'lastError': {'code': errorCode, 'message': 'quota'},
        },
      },
    ),
  );

Map<String, dynamic> _ent({double used = 100}) => {
  'authenticated': true,
  'provider': {'id': 'account:bigmodel-individual-coding-plan'},
  'subscription': {
    'details': [
      {'productName': 'Coding Pro'},
    ],
  },
  'quota': {
    'limits': [
      {
        'type': 'TOKENS_LIMIT',
        'unit': 3,
        'number': 5,
        'percentage': used,
        'nextResetTime': 1700000000000,
      },
      {
        'type': 'TOKENS_LIMIT',
        'unit': 6,
        'percentage': 50,
      },
    ],
  },
};

Map<String, dynamic> _credits({double percent = 35}) => {
  'balance': {
    'remainingPercent': percent,
    'packageCount': 2,
    'nearestExpireTime': null,
  },
};

Future<void> _open(WidgetTester tester, _App app) async {
  await tester.pumpWidget(
    AppStateScope(
      app: app,
      child: MaterialApp(
        theme: buildAppTheme(),
        home: const ConversationPage(
          sessionId: 's-personal',
          title: '个人额度',
        ),
      ),
    ),
  );
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('真实状态链：耗尽＋有加油包 → 自动使用提示；两次 RPC 各一次', (
    tester,
  ) async {
    final bridge = _Bridge()
      ..channel.entitlement = _ent()
      ..channel.credits = _credits();
    final app = _App(_state(), bridge);
    await _open(tester, app);
    expect(
      find.text('套餐额度已耗尽，自动使用加油包，优先使用即将到期的。'),
      findsOneWidget,
    );
    expect(
      bridge.channel.calls
          .where((c) => c.method == 'getCodingPlanCredits'),
      hasLength(1),
    );
    expect(
      bridge.channel.calls.where((c) => c.method == 'getSnapshot'),
      hasLength(1),
    );
  });

  testWidgets('灰度关：同样耗尽不冒充自动使用加油包；不发 credits RPC', (
    tester,
  ) async {
    final bridge = _Bridge()
      ..channel.rollout = false
      ..channel.entitlement = _ent()
      ..channel.credits = _credits();
    await _open(tester, _App(_state(), bridge));
    expect(find.text('套餐额度已耗尽。'), findsOneWidget);
    expect(find.textContaining('自动使用加油包'), findsNothing);
    expect(
      bridge.channel.calls
          .where((c) => c.method == 'getCodingPlanCredits'),
      isEmpty,
    );
  });

  testWidgets('服务端 1308＋有加油包：余额已知时接管为自动使用提示', (
    tester,
  ) async {
    final bridge = _Bridge()
      ..channel.entitlement = _ent(used: 50)
      ..channel.credits = _credits();
    await _open(tester, _App(_state(errorCode: '1308'), bridge));
    expect(
      find.text('套餐额度已耗尽，自动使用加油包，优先使用即将到期的。'),
      findsOneWidget,
    );
  });

  testWidgets('旧桌面没有加油包方法：额度横幅仍按原样，不显示协议错误', (
    tester,
  ) async {
    final bridge = _Bridge()
      ..channel.rollout = false
      ..channel.entitlement = _ent(used: 50);
    await _open(tester, _App(_state(), bridge));
    expect(find.textContaining('加油包'), findsNothing);
    expect(find.textContaining('coding_plan_credits'), findsNothing);
  });
}
