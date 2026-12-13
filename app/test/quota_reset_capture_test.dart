// 真字体渲染采集：重置额度的弹层/确认框/失败提示与会话页用量卡的入口，
// 供人工目检（游览管线是方块字，文字需真字体图核对）。
// 字体不可得（CI）时整体跳过采集、断言照常。
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/transport/channel_client.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/rpc_frame_transport.dart';
import 'package:zpocket/transport/z_transport.dart' show AccountV2Profile;
import 'package:zpocket/ui/coding_plan_reset.dart';
import 'package:zpocket/ui/conversation_page.dart';
import 'package:zpocket/ui/usage_page.dart';

import 'real_font_snapshot.dart';

class _CaptureChannel extends ChannelClient {
  _CaptureChannel() : super(sendBody: (_) {});

  Map<String, dynamic>? resetStatus;
  Object? useError;
  Completer<dynamic>? usePending;

  @override
  Future<dynamic> call(
    String channel,
    String method,
    List<Object?> args, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    switch (method) {
      case 'getEntitlementSnapshot':
        return {
          'authenticated': true,
          'quota': {
            'level': 'lite',
            'limits': [
              {
                'type': 'TOKENS_LIMIT',
                'unit': 3,
                'number': 5,
                'percentage': 62,
                'nextResetTime': DateTime.now()
                    .add(const Duration(minutes: 47))
                    .millisecondsSinceEpoch,
              },
              {
                'type': 'TOKENS_LIMIT',
                'unit': 6,
                'number': 1,
                'percentage': 91,
              },
              {
                'type': 'TIME_LIMIT',
                'unit': 5,
                'number': 1,
                'percentage': 10,
              },
            ],
          },
        };
      case 'getCodingPlanUsageSnapshot':
        return {
          'activity': {'summary': <String, dynamic>{}},
        };
      case 'getAppUsageSnapshot':
        return {
          'summary': {'totalTokens': 100, 'activeDays': 2},
          'heatmap': <String, dynamic>{},
        };
      case 'getCodingPlanResetStatus':
        return resetStatus ?? <String, dynamic>{};
      case 'requestCodingPlanResetOpportunity':
        return {'granted': false, 'nextTryAt': null};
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

class _CaptureBridge implements BridgeSession {
  final scripted = _CaptureChannel();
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
  String? get workspaceKey => 'ws-capture';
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

class _UsageApp extends AppState {
  final _CaptureBridge _bridge = _CaptureBridge();
  @override
  BridgeSession? get bridge => _bridge;
}

class _FakeConversationTransport extends ConversationTransport {
  _FakeConversationTransport(BridgeSession session)
    : super(session: session, scope: const {});
}

/// 已接通的会话订阅：采集画面要和真机一致（已完成的会话、无「同步失败」横幅）。
class _FakeSub implements ConversationSubscription {
  _FakeSub(this.sessionId);
  @override
  final String sessionId;
  @override
  final ConversationState state = ConversationState();
  @override
  bool get hasLiveFrames => true;
  @override
  String? get subscriptionId => 'sub-$sessionId';
  @override
  bool get isDisposed => false;
  @override
  String get topic => 'conversation/$sessionId';
  @override
  Future<void> dispose() async {}
}

class _ConversationApp extends AppState {
  final _CaptureBridge _bridge = _CaptureBridge();
  late final _FakeConversationTransport _conv =
      _FakeConversationTransport(_bridge);
  final _FakeSub _sub = _FakeSub('s1');

  _ConversationApp() {
    activeProfile = AccountV2Profile(
      deviceSid: 'd1',
      accountId: 'acc-capture',
      label: '示例电脑',
      addedAt: DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  @override
  LinkPhase get phase => LinkPhase.online;
  @override
  BridgeSession? get bridge => _bridge;
  @override
  ConversationTransport? get conversation => _conv;
  @override
  Map<String, dynamic>? get activeWorkspace => const {
    'workspaceIdentity': 'ws-capture',
    'workspacePath': '/example-workspace',
  };
  @override
  String? get activeProjectId => 'proj-capture';

  @override
  Future<ConversationSubscription> ensureConversation(
    String sessionId, {
    Object? seedCacheEntry,
  }) async {
    _sub.state.applySeed(
      ConversationSeed(
        rows: const [
          {'rowId': 1, 'kind': 'userInput', 'text': '帮我看下这个函数为什么会超时'},
          {'rowId': 2, 'kind': 'turnHeader', 'state': 'completedSuccess'},
          {'rowId': 3, 'kind': 'assistantText', 'state': 'complete', 'text': '循环里每次都重建连接，累计耗时超过了超时阈值。把连接移到循环外即可。'},
        ],
        logEpoch: 'e1',
        seq: 3,
        firstRowId: 1,
        totalCount: 3,
        snapshot: {
          'title': '示例会话',
          'control': {'phase': 'completed'},
          'usage': {
            'contextWindow': {'usedTokens': 500000, 'maxTokens': 1000000},
          },
        },
      ),
    );
    return _sub;
  }
}

Map<String, dynamic> _status() => {
  'availableFiveHourResets': <Object>[],
  'availableWeekResets': [
    {
      'expireAt': DateTime.now()
          .add(const Duration(hours: 2, minutes: 5))
          .millisecondsSinceEpoch,
    },
  ],
};

Map<String, dynamic> _fiveHourStatus() => {
  'availableFiveHourResets': [
    {
      'expireAt': DateTime.now()
          .add(const Duration(hours: 2, minutes: 5))
          .millisecondsSinceEpoch,
    },
  ],
};

final _rejected = ChannelRpcError(
  'coding_plan_reset_api_error:3001 (x-request-id:demo)',
  null,
);

/// 确认框里唯一的实心钮（语言无关，英文采集同样适用）。
Finder _confirmButton() => find.descendant(
  of: find.byType(AlertDialog),
  matching: find.byType(FilledButton),
);

/// 弹层里末位的实心钮=周额度行的「重置」（5 小时行 0 次为禁用钮）。
Finder _weekRowButton() => find.descendant(
  of: find.byType(BottomSheet),
  matching: find.byType(FilledButton),
).last;

Future<void> _pumpFrames(WidgetTester tester, int frames) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Widget _host(ThemeData theme, Widget home) => RepaintBoundary(
  key: realFontShotKey,
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: theme,
    home: home,
  ),
);

Future<_UsageApp> _pumpUsage(
  WidgetTester tester,
  ThemeData theme, {
  required Map<String, dynamic> status,
}) async {
  tester.view.physicalSize = const Size(375, 806);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('companion/timezone'),
    (call) async => 'Asia/Shanghai',
  );
  final app = _UsageApp();
  (app.bridge!.channels as _CaptureChannel).resetStatus = status;
  await tester.pumpWidget(
    AppStateScope(
      app: app,
      child: _host(theme, const UsagePage()),
    ),
  );
  await _pumpFrames(tester, 18);
  await tester.tap(find.byKey(const ValueKey('reset-opportunity-badge')));
  await _pumpFrames(tester, 18);
  return app;
}

/// 会话页：接通订阅、打开用量卡，停在「可重置额度」入口。
Future<(_ConversationApp, _CaptureChannel)> _openUsageCard(
  WidgetTester tester,
  ThemeData theme,
) async {
  tester.view.physicalSize = const Size(375, 806);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final app = _ConversationApp();
  final channel = app.bridge!.channels as _CaptureChannel;
  channel.resetStatus = _fiveHourStatus();
  await tester.pumpWidget(
    AppStateScope(
      app: app,
      child: _host(
        theme,
        const ConversationPage(sessionId: 's1', title: '示例会话'),
      ),
    ),
  );
  await _pumpFrames(tester, 12);
  await tester.tap(find.byKey(const ValueKey('status-dot')));
  await _pumpFrames(tester, 12);
  await tester.ensureVisible(find.text('可重置额度 ×1'));
  await _pumpFrames(tester, 3);
  expect(find.textContaining('同步失败'), findsNothing,
      reason: '采集画面须是已接通的会话');
  return (app, channel);
}

void main() {
  setUpAll(loadRealFonts);
  // 防连点窗口按真实时钟计时，采集流程不等它。
  setUp(() {
    resetConfirmGuardWindow = Duration.zero;
    ResetOpportunityGate.debugClear();
    ResetUseLedger.debugClear();
  });
  tearDown(() {
    resetConfirmGuardWindow = const Duration(milliseconds: 500);
    ResetOpportunityGate.debugClear();
    ResetUseLedger.debugClear();
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    final tag = brightness == Brightness.dark ? 'dark' : 'light';

    testWidgets('渲染·用量页重置弹层→确认框→被拒提示（$tag）', (tester) async {
      final app = await _pumpUsage(
        tester,
        reviewTheme(brightness),
        status: _status(),
      );
      expect(find.text('可重置额度'), findsOneWidget);
      await snapWithRealFonts(tester, 'quota-reset-sheet-$tag');

      await tester.tap(_weekRowButton());
      await _pumpFrames(tester, 18);
      expect(find.text('重置本周额度？'), findsOneWidget);
      expect(find.text('将消耗 1 次重置机会，立即重置本周额度的已用额度。'), findsOneWidget);
      await snapWithRealFonts(tester, 'quota-reset-confirm-$tag');

      (app.bridge!.channels as _CaptureChannel).useError = _rejected;
      await tester.tap(_confirmButton());
      await _pumpFrames(tester, 18);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('可重置额度'), findsNothing);
      expect(find.textContaining('服务端拒绝了本次重置'), findsOneWidget);
      await snapWithRealFonts(tester, 'quota-reset-rejected-$tag');
    });

    testWidgets('渲染·会话页用量卡重置入口→在飞→被拒提示（$tag）', (tester) async {
      final (_, channel) = await _openUsageCard(
        tester,
        reviewTheme(brightness),
      );
      expect(find.text('可重置额度 ×1'), findsOneWidget);
      expect(find.byIcon(Icons.redeem_outlined), findsOneWidget);
      await snapWithRealFonts(tester, 'conv-reset-entry-$tag');

      channel.usePending = Completer<dynamic>();
      await tester.tap(find.text('重置5小时额度'));
      await _pumpFrames(tester, 12);
      await tester.tap(_confirmButton());
      await _pumpFrames(tester, 12);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('重置中…'), findsOneWidget);
      await snapWithRealFonts(tester, 'conv-reset-inflight-$tag');

      channel.usePending!.completeError(
        ChannelRpcError(
          'coding_plan_reset_api_error:3101 (x-request-id:demo)',
          null,
        ),
      );
      await _pumpFrames(tester, 12);
      expect(find.textContaining('当前账号没有可重置的编程套餐'), findsOneWidget);
      expect(find.text('重置5小时额度'), findsOneWidget,
          reason: '失败后入口恢复可点');
      await snapWithRealFonts(tester, 'conv-reset-rejected-$tag');
    });
  }

  testWidgets('渲染·用量页确认框与被拒提示（英文·浅色）', (tester) async {
    L10n.setTestLocale('en-US');
    addTearDown(L10n.resetForTest);
    final app = await _pumpUsage(
      tester,
      reviewTheme(Brightness.light),
      status: _status(),
    );
    // 弹层行副标题：单复数分开，不出现「credit(s)」。
    expect(
      find.textContaining(RegExp(r'^1 reset credit · expires in ')),
      findsOneWidget,
    );
    expect(find.text('No reset credits'), findsOneWidget);
    await tester.tap(_weekRowButton());
    await _pumpFrames(tester, 18);
    expect(find.text('Reset weekly quota?'), findsOneWidget);
    expect(
      find.text(
        'This uses 1 reset credit to restore the weekly quota in full.',
      ),
      findsOneWidget,
    );
    await snapWithRealFonts(tester, 'quota-reset-confirm-en-light');

    (app.bridge!.channels as _CaptureChannel).useError = _rejected;
    await tester.tap(_confirmButton());
    await _pumpFrames(tester, 18);
    expect(
      find.textContaining('The server rejected this reset'),
      findsOneWidget,
    );
    await snapWithRealFonts(tester, 'quota-reset-rejected-en-light');
  });
}
