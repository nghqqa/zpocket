// 用量页首载自动种子回落（2026-12-07）。
//
// 背景：`uiPrefs.lastModel` 是全局单键、不分账号。账号 A 里选过 Start Plan
// 模型，切到个人套餐的账号 B 打开用量页，首载会被 seed 成 Start Plan；
// `_loadPlan` 的旧回退只换家族不换档，页面停在 Start Plan 档并显示
// 「当前账号未开通 Start Plan」。
//
// 口径：种子组合拿到 not_configured/no_plan 时按「换另一家族 → 各家族的
// 个人档」顺序回落，哪个组合先拿到数据就用它并把 chip 选中态一起改过去；
// 全部失败回到最初 seed 的档位与家族；用户手动点过 chip 后绝不自动改档。
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/ui_prefs.dart';
import 'package:zpocket/transport/channel_client.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/rpc_frame_transport.dart';
import 'package:zpocket/ui/usage_page.dart';

/// 只覆写 `lastModel` 的偏好（全局单键，正是种子会猜错档的原因）。
class _SeedPrefs extends UiPrefs {
  _SeedPrefs(this._model);

  final String? _model;

  @override
  String? get lastModel => _model;
}

typedef _EntitlementAnswer =
    Map<String, dynamic>? Function(String providerId);

class _SeedChannel extends ChannelClient {
  _SeedChannel(this.answer) : super(sendBody: (_) {});

  final _EntitlementAnswer answer;

  /// 按发生顺序记录的 preferredProviderId（钉住首请求与回落顺序）。
  final List<String> entitlementRequests = [];

  @override
  Future<dynamic> call(
    String channel,
    String method,
    List<Object?> args, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    switch (method) {
      case 'getEntitlementSnapshot':
        final raw = args.isNotEmpty && args.first is Map
            ? args.first as Map
            : const <Object?, Object?>{};
        final providerId = '${raw['preferredProviderId'] ?? ''}';
        entitlementRequests.add(providerId);
        return answer(providerId);
      case 'getCodingPlanUsageSnapshot':
        return {
          'activity': {'summary': <String, dynamic>{}},
        };
      default:
        return <String, dynamic>{};
    }
  }
}

class _SeedBridge implements BridgeSession {
  _SeedBridge(this.channel);

  final _SeedChannel channel;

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
  String? get workspaceKey => 'ws-seed';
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

class _SeedApp extends AppState {
  _SeedApp(
    _EntitlementAnswer answer, {
    String? lastModel,
    Map<String, ConversationState>? sessions,
  }) : channel = _SeedChannel(answer),
       _sessions = sessions ?? const {},
       super(uiPrefs: _SeedPrefs(lastModel));

  final _SeedChannel channel;
  final Map<String, ConversationState> _sessions;
  late final _SeedBridge _bridge = _SeedBridge(channel);

  @override
  BridgeSession? get bridge => _bridge;

  @override
  Map<String, ConversationState> get conversationStates => _sessions;
}

Map<String, dynamic> _individualData() => {
  'authenticated': true,
  'quota': {
    'level': 'pro',
    'limits': [
      {'type': 'TOKENS_LIMIT', 'unit': 3, 'number': 5, 'percentage': 40},
    ],
  },
};

Map<String, dynamic> _notConfigured() => {
  'authenticated': true,
  'unavailableReason': 'not_configured',
};

Future<void> _pumpUsagePage(WidgetTester tester, _SeedApp app) async {
  await tester.binding.setSurfaceSize(const Size(412, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const timezone = MethodChannel('companion/timezone');
  messenger.setMockMethodCallHandler(timezone, (call) async => 'Asia/Shanghai');
  addTearDown(() => messenger.setMockMethodCallHandler(timezone, null));
  app.uiPrefs.debugMarkLoadedForTest();
  await tester.pumpWidget(
    AppStateScope(
      app: app,
      child: MaterialApp(
        theme: buildAppTheme(),
        home: const UsagePage(),
      ),
    ),
  );
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// 某张额度卡（按标签找到最近的卡片容器）里是否写着这个值。
bool _cardShows(WidgetTester tester, String label, String value) {
  for (final element in find.text(label).evaluate()) {
    final card = find
        .ancestor(
          of: find.byWidget(element.widget),
          matching: find.byType(Container),
        )
        .first;
    final texts = tester
        .widgetList<Text>(find.descendant(of: card, matching: find.byType(Text)))
        .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '');
    if (texts.contains(value)) return true;
  }
  return false;
}

ChoiceChip _chip(WidgetTester tester, String key) =>
    tester.widget<ChoiceChip>(find.byKey(ValueKey(key)));

void main() {
  testWidgets('种子猜成 Start Plan 而账号是个人套餐：自动回落到个人档并出额度卡', (
    tester,
  ) async {
    final app = _SeedApp(
      (pid) => pid == 'account:bigmodel-individual-coding-plan'
          ? _individualData()
          : _notConfigured(),
      lastModel: 'account:bigmodel-start-plan/glm-5.4',
    );
    await _pumpUsagePage(tester, app);

    expect(
      _chip(tester, 'plan-kind-individual-coding-plan').selected,
      isTrue,
      reason: '首载 seed=Start Plan，但账号数据在个人档：chip 要跟着落到个人套餐',
    );
    expect(_chip(tester, 'plan-kind-start-plan').selected, isFalse);
    expect(
      _cardShows(tester, '5 小时', '60.0%'),
      isTrue,
      reason: '回落成功后按个人档四卡渲染',
    );
    expect(
      app.channel.entitlementRequests,
      [
        'account:bigmodel-start-plan',
        'account:zai-start-plan',
        'account:bigmodel-individual-coding-plan',
      ],
      reason: '先换家族同档，再试各家族个人档',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('首请求仍优先「上次选的模型」：不会被排在前面的别家会话带偏', (tester) async {
    final bigmodelStart = ConversationState()
      ..snapshot = {
        'config': {'provider': 'account:bigmodel-start-plan'},
      };
    final app = _SeedApp(
      (_) => _individualData(),
      lastModel: 'account:zai-individual-coding-plan/glm-4.6',
      sessions: {'s1': bigmodelStart},
    );
    await _pumpUsagePage(tester, app);

    expect(app.channel.entitlementRequests.first,
        'account:zai-individual-coding-plan');
    expect(_chip(tester, 'plan-kind-individual-coding-plan').selected, isTrue);
    expect(_cardShows(tester, '5 小时', '60.0%'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('用户手动点过 chip 后请求失败：不会被自动改档', (tester) async {
    final app = _SeedApp(
      (pid) => pid == 'account:bigmodel-individual-coding-plan'
          ? _individualData()
          : _notConfigured(),
    );
    await _pumpUsagePage(tester, app);
    expect(_chip(tester, 'plan-kind-individual-coding-plan').selected, isTrue);

    await tester.tap(find.byKey(const ValueKey('plan-kind-team-coding-plan')));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(
      _chip(tester, 'plan-kind-error-team-coding-plan').selected,
      isTrue,
      reason: '手动选的团队档失败后仍停在团队档，不被自动改成个人档',
    );
    expect(
      _chip(tester, 'plan-kind-error-individual-coding-plan').selected,
      isFalse,
    );
    expect(find.text('当前账号未加入团队套餐（可切回个人套餐查看）。'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('全部组合都拿不到数据：回到最初 seed 的档位并显示其错误态', (tester) async {
    final app = _SeedApp(
      (_) => _notConfigured(),
      lastModel: 'account:bigmodel-start-plan/glm-5.4',
    );
    await _pumpUsagePage(tester, app);

    expect(
      _chip(tester, 'plan-kind-error-start-plan').selected,
      isTrue,
      reason: '整条回落链失败后恢复最初 seed 的档位',
    );
    expect(find.text('当前账号未开通 Start Plan（可切回个人套餐查看）。'),
        findsOneWidget);
    expect(
      app.channel.entitlementRequests,
      hasLength(4),
      reason: '种子 + 整条链三个候选各试一次，只走一遍',
    );
    expect(tester.takeException(), isNull);
  });
}
