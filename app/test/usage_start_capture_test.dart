// 真字体渲染采集：用量页 Start Plan 档的逐桶「今日余额」卡
// （light / dark / en-light 三张，供人工目检）。游览管线是方块字，
// 文字层需真字体图核对，故另采真字体图。
//
// 字体不可得（CI）时 `snapWithRealFonts` 直接返回，本文件只断言结构。
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/ui_prefs.dart';
import 'package:zpocket/transport/channel_client.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/rpc_frame_transport.dart';
import 'package:zpocket/ui/usage_page.dart';

import 'real_font_snapshot.dart';

/// 让页面首载即落 Start Plan 档（lastModel 指向 Start Plan 模型）。
class _StartPrefs extends UiPrefs {
  _StartPrefs(this._model);

  final String? _model;

  @override
  String? get lastModel => _model;
}

class _StartChannel extends ChannelClient {
  _StartChannel(this.snapshot) : super(sendBody: (_) {});

  final Map<String, dynamic> snapshot;

  @override
  Future<dynamic> call(
    String channel,
    String method,
    List<Object?> args, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    switch (method) {
      case 'getEntitlementSnapshot':
        return snapshot;
      case 'getCodingPlanUsageSnapshot':
        return {
          'activity': {'summary': <String, dynamic>{}},
        };
      default:
        return <String, dynamic>{};
    }
  }
}

class _StartBridge implements BridgeSession {
  _StartBridge(this.channel);

  final _StartChannel channel;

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
  String? get workspaceKey => 'ws-start-capture';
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

class _StartApp extends AppState {
  _StartApp(Map<String, dynamic> snapshot)
    : channel = _StartChannel(snapshot),
      super(uiPrefs: _StartPrefs('account:bigmodel-start-plan/glm-5.4'));

  final _StartChannel channel;
  late final _StartBridge _bridge = _StartBridge(channel);

  @override
  BridgeSession? get bridge => _bridge;
}

/// 单模型余额桶（每个桶只放一个模型；数值非 0——避免依赖空桶过滤口径）。
Map<String, dynamic> _bucket(
  String model,
  int total,
  int remaining,
  DateTime resetAt,
) => {
  'type': 'START_PLAN_BUCKET',
  'bucketId': model.toLowerCase(),
  'number': total,
  'usage': total - remaining,
  'currentValue': total - remaining,
  'remaining': remaining,
  'percentage': remaining / total,
  'nextResetTime': resetAt.millisecondsSinceEpoch,
  'usageDetails': [
    {'modelCode': model.toLowerCase(), 'displayName': model, 'usage': 0},
  ],
};

/// 两个桶的重置时间各取一种形态：当天（卡片上只留时刻）与跨天（只留日期）。
Map<String, dynamic> _startSnapshotAt(DateTime now) => <String, dynamic>{
  'authenticated': true,
  'serverTime': now.millisecondsSinceEpoch,
  'quota': {
    'level': 'Start',
    'limits': [
      _bucket(
        'GLM-5.4',
        1000,
        800,
        DateTime(now.year, now.month, now.day, 23, 59),
      ),
      _bucket('GLM-5.3-Flash', 500, 100, now.add(const Duration(hours: 26))),
    ],
  },
  'remaining': {
    'isShow': true,
    'count': 900,
    'total': 1500,
    'percentage': 0.6,
  },
};

Future<void> _pump(
  WidgetTester tester, {
  required Brightness brightness,
  String? locale,
}) async {
  tester.view.physicalSize = const Size(375, 806);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const timezone = MethodChannel('companion/timezone');
  messenger.setMockMethodCallHandler(timezone, (call) async => 'Asia/Shanghai');
  addTearDown(() => messenger.setMockMethodCallHandler(timezone, null));
  if (locale != null) {
    L10n.setTestLocale(locale);
    addTearDown(L10n.resetForTest);
  }
  final app = _StartApp(_startSnapshotAt(DateTime.now()));
  app.uiPrefs.debugMarkLoadedForTest();
  await tester.pumpWidget(
    RepaintBoundary(
      key: realFontShotKey,
      child: AppStateScope(
        app: app,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: reviewTheme(brightness),
          home: const UsagePage(),
        ),
      ),
    ),
  );
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(loadRealFonts);

  for (final spec in [
    (tag: 'light', brightness: Brightness.light, locale: null),
    (tag: 'dark', brightness: Brightness.dark, locale: null),
    (tag: 'en-light', brightness: Brightness.light, locale: 'en-US'),
  ]) {
    testWidgets('采集·用量页 Start Plan 今日余额（${spec.tag}）', (tester) async {
      await _pump(tester, brightness: spec.brightness, locale: spec.locale);

      final heading = spec.locale == null ? '今日余额' : "Today's balance";
      expect(find.text(heading), findsOneWidget);
      // 两个桶各一张卡：80% / 20%（不再被 100-已用 反转成 20%/80% 或 99%）。
      expect(find.text('80.0%'), findsOneWidget);
      expect(find.text('20.0%'), findsOneWidget);
      expect(find.text('99.0%'), findsNothing);
      expect(find.text('100.0%'), findsNothing);
      // 与本页其余额度卡同一行式：桶名、百分比、进度条之外还有底部重置行。
      final resetLabel = spec.locale == null ? '重置' : 'Reset';
      expect(
        find.textContaining(resetLabel),
        findsNWidgets(2),
        reason: '两张桶卡各一行重置时间',
      );
      if (spec.locale == null) {
        expect(find.textContaining('刷新于 -'), findsNothing);
      }
      expect(tester.takeException(), isNull);

      await snapWithRealFonts(tester, 'usagestart-${spec.tag}');
      expect(tester.takeException(), isNull);
    });
  }
}
