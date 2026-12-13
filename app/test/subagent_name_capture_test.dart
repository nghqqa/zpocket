// 真字体渲染采集：子智能体编辑器的名称规则提示与错误文案（规则提示常驻、
// 字符错误实时、窄屏大字号下的长度错误、英文界面的保留名提示）。
// 供人工目检（游览管线是方块字，文字需真字体图核对；编辑器不在游览场景里）。
// 字体不可得（CI）时整体跳过采集、断言照常。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/subagent_name_rules.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/transport/channel_client.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/rpc_frame_transport.dart';
import 'package:zpocket/ui/subagents_page.dart';

import 'real_font_snapshot.dart';

class _CaptureChannel extends ChannelClient {
  _CaptureChannel() : super(sendBody: (_) {});

  @override
  Future<dynamic> call(
    String channel,
    String method,
    List<Object?> args, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    if (method != 'list') return const {};
    final agent = <String, dynamic>{
      'id': 'my-agent',
      'name': 'code-reviewer',
      'description': '审查代码改动并指出风险',
      'systemPrompt': '你是代码审查员，逐条指出问题。',
      'source': 'user',
      'scope': 'user',
      'enabled': true,
    };
    return {
      'agents': [agent],
      'pluginAgents': const [],
      'userAgents': [agent],
    };
  }
}

class _CaptureBridge implements BridgeSession {
  final _CaptureChannel channel = _CaptureChannel();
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
  String? get workspaceKey => 'ws-name-capture';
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

class _CaptureApp extends AppState {
  @override
  final BridgeSession bridge = _CaptureBridge();
  @override
  Map<String, dynamic>? get activeWorkspace => const {
    'workspacePath': '/example-workspace',
    'workspaceIdentity': 'ws-name-capture',
  };
  @override
  Future<List<dynamic>> modelSelectionOptions() async => const [];
}

Finder get _nameField => find.byType(TextField).first;

Future<void> _settle(WidgetTester tester, [int frames = 8]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _openEditor(
  WidgetTester tester,
  _CaptureApp app, {
  required Brightness brightness,
  Size size = const Size(375, 806),
  double textScale = 1,
  bool english = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  if (english) {
    L10n.setTestLocale('en-US');
    addTearDown(() => L10n.setTestLocale('zh-CN'));
  }
  await tester.pumpWidget(
    AppStateScope(
      app: app,
      child: RepaintBoundary(
        key: realFontShotKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: reviewTheme(brightness),
          home: const SubagentsPage(),
        ),
      ),
    ),
  );
  await _settle(tester, 10);
  await tester.tap(find.byKey(const ValueKey('subagent-my-agent')));
  await _settle(tester);
  expect(find.byType(TextField), findsWidgets);
}

Future<void> _typeName(WidgetTester tester, String name) async {
  await tester.enterText(_nameField, name);
  await _settle(tester, 3);
}

Future<void> _tapSave(WidgetTester tester, {String label = '保存'}) async {
  final saveBtn = find.widgetWithText(FilledButton, label);
  await tester.ensureVisible(saveBtn);
  await _settle(tester, 3);
  await tester.tap(saveBtn);
  await _settle(tester);
  // 保存被拦下后回到弹层顶部（标题在视口里），名称输入框与错误文案入画。
  final sheetScroll = find.descendant(
    of: find.byType(BottomSheet),
    matching: find.byType(Scrollable),
  );
  tester.state<ScrollableState>(sheetScroll.first).position.jumpTo(0);
  await _settle(tester);
}

void main() {
  setUpAll(loadRealFonts);

  testWidgets('采集：编辑器名称规则提示与字符错误（浅色 375）', (tester) async {
    final app = _CaptureApp();
    await _openEditor(tester, app, brightness: Brightness.light);
    expect(find.text(kSubagentNameHint), findsOneWidget);
    await snapWithRealFonts(tester, 'subagent-name-hint-light');

    await _typeName(tester, 'a_b');
    expect(
      find.text(subagentNameProblemText(SubagentNameProblem.characters)),
      findsOneWidget,
    );
    await snapWithRealFonts(tester, 'subagent-name-charerror-light');
  });

  testWidgets('采集：编辑器字符错误（深色 375）', (tester) async {
    final app = _CaptureApp();
    await _openEditor(tester, app, brightness: Brightness.dark);
    await _typeName(tester, 'a_b');
    expect(
      find.text(subagentNameProblemText(SubagentNameProblem.characters)),
      findsOneWidget,
    );
    await snapWithRealFonts(tester, 'subagent-name-charerror-dark');
  });

  testWidgets('采集：窄屏大字号下的长度错误与描述错误（320 宽＋1.3 倍字）', (
    tester,
  ) async {
    final app = _CaptureApp();
    await _openEditor(
      tester,
      app,
      brightness: Brightness.light,
      size: const Size(320, 640),
      textScale: 1.3,
    );
    await _typeName(tester, 'ab');
    await tester.enterText(find.byType(TextField).at(1), '');
    await _settle(tester, 3);
    await _tapSave(tester);
    expect(
      find.text(subagentNameProblemText(SubagentNameProblem.length)),
      findsOneWidget,
    );
    expect(find.text('描述不能为空'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(tester, 'subagent-name-lengtherror-320x13-light');
  });

  testWidgets('采集：英文界面的保留名提示（浅色 375）', (tester) async {
    final app = _CaptureApp();
    await _openEditor(tester, app, brightness: Brightness.light, english: true);
    await _typeName(tester, 'explore');
    await _tapSave(tester, label: 'Save');
    expect(
      find.text(
        '"explore" is a built-in subagent name. Choose a different name.',
      ),
      findsOneWidget,
    );
    await snapWithRealFonts(tester, 'subagent-name-reserved-en-light');
  });
}
