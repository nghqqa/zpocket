import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/subagent_name_rules.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/transport/channel_client.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/rpc_frame_transport.dart';
import 'package:zpocket/ui/subagents_page.dart';

/// 子智能体编辑器的名称规则（对齐官方桌面 4.2.0）：
/// - 字符错误输入时实时显示，长度错误点过保存才显示，无错误时显示规则提示；
/// - 保留名（内置 general-purpose／Explore，两边转小写比较）保存前本地拦截；
/// - 服务端仍以保留名拒绝（别处登记的保留名）时给人话，不甩英文原文；
/// - 以上文案英文界面全部有译文。
/// 规则本体见 core/subagent_name_rules.dart。

const _kCharError = '不支持中文、空格、下划线等字符，只能用英文字母、数字和连字符（-）';
const _kLengthError = '长度必须在 3 到 50 个字符之间';
const _kEnHint = 'English letters, digits, and hyphens (-) only, 3–50 characters';
const _kEnCharError =
    'Only English letters, digits, and hyphens (-) are allowed; no spaces, underscores, or other characters';
const _kEnLengthError = 'Length must be between 3 and 50';

class _Channel extends ChannelClient {
  _Channel() : super(sendBody: (_) {});

  Map<String, dynamic>? updateArgs;
  /// updateAgent 抛出的错误（模拟服务端校验拒绝）。
  Object? updateError;

  Map<String, dynamic> _agent(String id, String name, String source) => {
    'id': id,
    'name': name,
    'description': '$name 的描述',
    'systemPrompt': '$name 的系统提示词',
    'source': source,
    'scope': source,
    'enabled': true,
  };

  @override
  Future<dynamic> call(
    String channel,
    String method,
    List<Object?> args, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    switch (method) {
      case 'list':
        return {
          'agents': [
            _agent('builtin-general-purpose', 'general-purpose', 'built-in'),
            _agent('my-agent', 'my-agent', 'user'),
          ],
          'pluginAgents': const [],
          'userAgents': [_agent('my-agent', 'my-agent', 'user')],
        };
      case 'updateAgent':
        final error = updateError;
        if (error != null) throw error;
        updateArgs = (args.first as Map).cast<String, dynamic>();
        return null;
      default:
        return const {};
    }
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
  String? get workspaceKey => 'ws-name-rules';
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

class _App extends AppState {
  @override
  final BridgeSession bridge = _Bridge();
  _Channel get channel => (bridge as _Bridge).channel;
  @override
  Map<String, dynamic>? get activeWorkspace => const {
    'workspacePath': '/example-workspace',
    'workspaceIdentity': 'ws-name-rules',
  };
  @override
  Future<List<dynamic>> modelSelectionOptions() async => const [];
}

Future<void> _pump(WidgetTester tester, _App app) async {
  await tester.pumpWidget(
    AppStateScope(
      app: app,
      child: MaterialApp(theme: buildAppTheme(), home: const SubagentsPage()),
    ),
  );
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// 打开自定义子智能体「my-agent」的全量编辑器。
Future<void> _openEditor(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('subagent-my-agent')));
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(find.text('编辑子智能体'), findsOneWidget);
}

Finder get _nameField => find.byType(TextField).first;

Future<void> _typeName(WidgetTester tester, String name) async {
  await tester.enterText(_nameField, name);
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tapSave(WidgetTester tester, {String label = '保存'}) async {
  final saveBtn = find.widgetWithText(FilledButton, label);
  await tester.ensureVisible(saveBtn);
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.tap(saveBtn);
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  group('规则本体（纯函数）', () {
    test('实时校验只认字符规则：有输入且不合规才算，空着不报', () {
      expect(subagentNameLiveProblem(''), isNull);
      expect(subagentNameLiveProblem('   '), isNull);
      expect(subagentNameLiveProblem('ab'), isNull, reason: '长度不归实时管');
      expect(subagentNameLiveProblem('code-reviewer'), isNull);
      expect(
        subagentNameLiveProblem(' my_agent '),
        SubagentNameProblem.characters,
        reason: '先 trim 再判',
      );
      expect(subagentNameLiveProblem('审查员'), SubagentNameProblem.characters);
      expect(subagentNameLiveProblem('a b'), SubagentNameProblem.characters);
    });

    test('提交校验按官方顺序：长度 → 字符 → 保留名', () {
      expect(subagentNameSubmitProblem('ab'), SubagentNameProblem.length);
      expect(subagentNameSubmitProblem('x' * 51), SubagentNameProblem.length);
      expect(subagentNameSubmitProblem('x' * 50), isNull);
      expect(subagentNameSubmitProblem('abc'), isNull);
      expect(
        subagentNameSubmitProblem('a_b'),
        SubagentNameProblem.characters,
        reason: '长度合规才轮到字符规则',
      );
      expect(
        subagentNameSubmitProblem('_a'),
        SubagentNameProblem.length,
        reason: '长度不合规先报长度（官方顺序），不报字符',
      );
      expect(
        subagentNameSubmitProblem('_ab'),
        SubagentNameProblem.characters,
        reason: '长度合规才轮到字符规则',
      );
    });

    test('保留名两边转小写：explore／EXPLORE／General-Purpose 都拦', () {
      for (final name in [
        'explore',
        'EXPLORE',
        ' Explore ',
        'General-Purpose',
        'general-purpose',
      ]) {
        expect(
          subagentNameSubmitProblem(name),
          SubagentNameProblem.reserved,
          reason: '「$name」与内置子智能体撞标识',
        );
      }
      // 不是保留名的近似写法放行。
      expect(subagentNameSubmitProblem('explorer'), isNull);
      expect(subagentNameSubmitProblem('code-explorer'), isNull);
    });

    test('服务端校验错误换成人话；其余保留「保存失败：原因」', () {
      expect(
        subagentSaveFailureText(
          ChannelRpcError(
            'Agent name "team-helper" is reserved by a built-in agent',
            null,
          ),
        ),
        '名称「team-helper」是内置子智能体的名称，请换一个',
      );
      expect(
        subagentSaveFailureText(
          Exception('Name must be between 3 and 50 characters'),
        ),
        _kLengthError,
      );
      expect(
        subagentSaveFailureText(
          Exception('Name can only contain letters, numbers, and hyphens'),
        ),
        _kCharError,
      );
      expect(
        subagentSaveFailureText(StateError('boom')),
        contains('保存失败：'),
      );
    });
  });

  group('编辑器', () {
    testWidgets('字符错误输入时实时显示；长度错误点过保存才显示；平时显示规则提示', (
      tester,
    ) async {
      final app = _App();
      await _pump(tester, app);
      await _openEditor(tester);

      // 合法名字：只有规则提示。
      expect(find.text(kSubagentNameHint), findsOneWidget);
      expect(find.text(_kCharError), findsNothing);

      // 含下划线：没点保存就报字符错误，提示让位。
      await _typeName(tester, 'a_b');
      expect(find.text(_kCharError), findsOneWidget);
      expect(find.text(kSubagentNameHint), findsNothing);

      // 只有两个字符：实时不报长度，提示仍在；点保存才报。
      await _typeName(tester, 'ab');
      expect(find.text(_kCharError), findsNothing);
      expect(find.text(_kLengthError), findsNothing);
      expect(find.text(kSubagentNameHint), findsOneWidget);
      await _tapSave(tester);
      expect(find.text(_kLengthError), findsOneWidget);
      expect(app.channel.updateArgs, isNull, reason: '名字不合规不保存');
      expect(find.text(kSubagentNameHint), findsNothing);

      // 改成合法名字：错误消失、提示回来，保存发出。
      await _typeName(tester, 'my-reviewer');
      expect(find.text(_kLengthError), findsNothing);
      expect(find.text(kSubagentNameHint), findsOneWidget);
      await _tapSave(tester);
      final config = app.channel.updateArgs?['config'];
      expect(config is Map && config['name'] == 'my-reviewer', isTrue);
    });

    testWidgets('保留名保存前本地拦截：不发请求、弹层不关；改名后可继续保存', (
      tester,
    ) async {
      final app = _App();
      await _pump(tester, app);
      await _openEditor(tester);

      // 还没点过保存：保留名字符与长度都合规，实时不报（官方——保留名在
      // 提交时才判）。
      await _typeName(tester, 'explore');
      expect(
        find.textContaining('内置子智能体的名称'),
        findsNothing,
        reason: '点保存前不报保留名',
      );

      for (final bad in ['explore', 'EXPLORE', 'General-Purpose']) {
        await _typeName(tester, bad);
        await _tapSave(tester);
        expect(
          find.text('名称「$bad」是内置子智能体的名称，请换一个'),
          findsOneWidget,
        );
        expect(find.text('编辑子智能体'), findsOneWidget, reason: '弹层不关');
      }
      expect(
        app.channel.updateArgs,
        isNull,
        reason: '三次保留名都没有发出 updateAgent',
      );

      await _typeName(tester, 'my-reviewer');
      expect(find.textContaining('内置子智能体的名称'), findsNothing);
      await _tapSave(tester);
      final config = app.channel.updateArgs?['config'];
      expect(config is Map && config['name'] == 'my-reviewer', isTrue);
    });

    testWidgets('服务端以保留名拒绝（本地放行的名字）：提示人话，不甩英文原文', (
      tester,
    ) async {
      final app = _App();
      (app.bridge as _Bridge).channel.updateError = ChannelRpcError(
        'Agent name "team-helper" is reserved by a built-in agent',
        null,
      );
      await _pump(tester, app);
      await _openEditor(tester);

      await _typeName(tester, 'team-helper');
      await _tapSave(tester);
      expect(
        find.text('名称「team-helper」是内置子智能体的名称，请换一个'),
        findsOneWidget,
      );
      expect(find.textContaining('reserved by a built-in agent'), findsNothing);
      expect(app.channel.updateArgs, isNull, reason: '服务端拒绝了，没有保存');
    });

    testWidgets('320dp＋大字号：规则提示与两条错误完整显示、不溢出', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final app = _App();
      await _pump(tester, app);
      await _openEditor(tester);

      void expectFullyShown(String text) {
        final paragraph = tester.renderObject<RenderParagraph>(find.text(text));
        expect(
          paragraph.didExceedMaxLines,
          isFalse,
          reason: '「$text」不得被省略号截断',
        );
      }

      expectFullyShown(kSubagentNameHint);
      await _typeName(tester, 'a_b');
      expectFullyShown(_kCharError);
      await _typeName(tester, 'ab');
      await _tapSave(tester);
      expectFullyShown(_kLengthError);
      expect(tester.takeException(), isNull);
    });

    testWidgets('英文界面：规则提示与三条错误文案全部有译文', (tester) async {
      L10n.setTestLocale('en-US');
      addTearDown(() => L10n.setTestLocale('zh-CN'));

      final app = _App();
      await _pump(tester, app);
      await tester.tap(find.byKey(const ValueKey('subagent-my-agent')));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text(_kEnHint), findsOneWidget);
      expect(find.text(kSubagentNameHint), findsNothing);
      await _typeName(tester, 'a_b');
      expect(find.text(_kEnCharError), findsOneWidget);
      await _typeName(tester, 'ab');
      await _tapSave(tester, label: 'Save');
      expect(find.text(_kEnLengthError), findsOneWidget);
      await _typeName(tester, 'explore');
      await _tapSave(tester, label: 'Save');
      expect(
        find.text('"explore" is a built-in subagent name. Choose a different name.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('内置子智能体'),
        findsNothing,
        reason: '英文界面不得残留中文',
      );
    });
  });
}
