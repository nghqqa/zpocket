import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart' show L10n, hasCjk;
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/transport/channel_client.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/rpc_frame_transport.dart';
import 'package:zpocket/ui/subagents_page.dart';

import 'real_font_snapshot.dart';

/// 子智能体管理页回归：
/// - 以 user 作用域安装的插件行不误出启停开关（官方 disabledAgentIds 只
///   作用于 source=user 的可编辑档案，插件照常生效）；
/// - 旧桌面忽略 inheritParentModel 时「跟随主模型」静默弹回默认，须补
///   人话提示；回读失败 / 被并发拉取取代 / 代理已不在列表属无法核对，
///   不误报；
/// - 列表回包乱序时代际号防慢的旧回包覆写新状态；
/// - 思考档档名按界面语言映射（与输入面板同源词表，载荷仍下发原始枚
///   号值）；
/// - 工作区作用域的自定义档案行尾有编辑/删除菜单；
/// - 英文模式删除确认框正文不漏翻且对话框无中文残留。

class _FixChannel extends ChannelClient {
  _FixChannel({this.oldDesktop = false}) : super(sendBody: (_) {});

  /// 旧桌面（不支持跟随主模型）：写覆盖时丢失 inheritParentModel。
  final bool oldDesktop;

  final calls = <(String, Map<String, dynamic>)>[];
  // 按 agentId 记覆盖（保存后下一次 list 带回，模拟桌面 list 投影）。
  final overridesById = <String, Map<String, dynamic>?>{};

  // 置真后 list 挂起，由测试按序放行（乱序回包用例）。
  bool holdLists = false;
  final pendingLists = <Completer<Map<String, dynamic>>>[];

  /// 置真后下一次 list 抛错（保存后回读失败的场景）。
  bool failNextList = false;

  /// 置真后 list 不带内置代理（保存后代理已不在列表的场景）。
  bool dropBuiltInOnList = false;

  /// 追加到自定义组的档案（如工作区作用域）。
  List<Map<String, dynamic>> extraUserAgents = const [];

  // 新桌面记住跟随态（仅 general-purpose 这类内置目标）。
  bool _inheritFollow = false;

  Map<String, dynamic> _agent(
    String id,
    String name,
    String source,
    String scope, {
    Map<String, dynamic>? override,
    bool follow = false,
  }) {
    final agent = <String, dynamic>{
      'id': id,
      'name': name,
      'description': '$name 的描述',
      'systemPrompt': '$name 的系统提示词',
      'source': source,
      'scope': scope,
      'enabled': true,
    };
    if (override != null) agent['modelSelectionOverride'] = override;
    if (follow) agent['inheritParentModel'] = true;
    return agent;
  }

  Map<String, dynamic> listPayload() => {
    'agents': [
      if (!dropBuiltInOnList)
        _agent(
          'built-in:built-in:general-purpose',
          'general-purpose',
          'built-in',
          'built-in',
          override: overridesById['built-in:built-in:general-purpose'],
          follow: _inheritFollow,
        ),
    ],
    // 插件默认以 user 作用域安装（协议 scope 枚举只有 built-in/user/
    // workspace，插件身份由 source 表达）。
    'pluginAgents': [
      _agent(
        'plugin:demo:helper',
        'demo:helper',
        'plugin',
        'user',
        override: overridesById['plugin:demo:helper'],
      ),
    ],
    'userAgents': [
      _agent('my-agent', 'my-agent', 'user', 'user'),
      ...extraUserAgents,
    ],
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
        if (failNextList) {
          failNextList = false;
          throw StateError('list failed');
        }
        if (holdLists) {
          final c = Completer<Map<String, dynamic>>();
          pendingLists.add(c);
          return c.future;
        }
        return listPayload();
      case 'setBuiltInModelOverride':
      case 'setPluginAgentModelOverride':
        final a = (args.first as Map).cast<String, dynamic>();
        calls.add((method, a));
        final ms = a['modelSelection'];
        final targetId = method == 'setPluginAgentModelOverride'
            ? '${a['agentId']}'
            : 'built-in:built-in:general-purpose';
        overridesById[targetId] = ms is Map ? ms.cast<String, dynamic>() : null;
        if (method == 'setBuiltInModelOverride') {
          // 跟随主模型=记 inheritParentModel；旧桌面把它丢掉（弹回默认）。
          _inheritFollow = !oldDesktop && a['inheritParentModel'] == true;
        }
        return null;
      default:
        return {};
    }
  }
}

class _FixBridge implements BridgeSession {
  _FixBridge(this.channel);

  final _FixChannel channel;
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
  String? get workspaceKey => 'ws-review-fix';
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

class _FixApp extends AppState {
  _FixApp(this.bridge);

  @override
  final BridgeSession bridge;
  @override
  Map<String, dynamic>? get activeWorkspace => const {
    'workspacePath': '/example-workspace',
    'workspaceIdentity': 'ws-review-fix',
  };

  @override
  Future<List<dynamic>> modelSelectionOptions() async => [
    ConfigOption.fromMap({
      'id': 'model',
      'name': 'Model',
      'options': const [
        {
          'value': 'prov-a/glm-test',
          'name': 'GLM-Test',
          'modelProviderId': 'prov-a',
          'modelThoughtLevels': ['low', 'high'],
        },
      ],
    }),
  ];
}

/// 思考档含 xhigh 的模型目录（英文档名映射用例）。
class _XhighApp extends _FixApp {
  _XhighApp(super.bridge);

  @override
  Future<List<dynamic>> modelSelectionOptions() async => [
    ConfigOption.fromMap({
      'id': 'model',
      'name': 'Model',
      'options': const [
        {
          'value': 'prov-a/glm-test',
          'name': 'GLM-Test',
          'modelProviderId': 'prov-a',
          'modelThoughtLevels': ['low', 'high', 'xhigh'],
        },
      ],
    }),
  ];
}

Map<String, dynamic> _namedAgent(String name) => {
  'id': name,
  'name': name,
  'description': '$name 的描述',
  'systemPrompt': '',
  'source': 'user',
  'scope': 'user',
  'enabled': true,
};

Future<void> _pumpPage(
  WidgetTester tester,
  _FixApp app, {
  ThemeData? theme,
}) async {
  await tester.pumpWidget(
    RepaintBoundary(
      key: realFontShotKey,
      child: AppStateScope(
        app: app,
        child: MaterialApp(
          theme: theme ?? buildAppTheme(),
          home: const SubagentsPage(),
        ),
      ),
    ),
  );
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pumpFrames(WidgetTester tester, int frames) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(loadRealFonts);
  setUp(() {
    // 思考档中文档名与英文漏翻断言依赖确定的界面语言。
    L10n.setTestLocale('zh-CN');
  });
  tearDown(L10n.resetForTest);

  Future<void> setSize(WidgetTester tester) async {
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  testWidgets('插件行（user 作用域安装）不出启停开关，行尾展开箭头可展开配置区', (
    tester,
  ) async {
    await setSize(tester);
    final app = _FixApp(_FixBridge(_FixChannel()));
    await _pumpPage(tester, app);

    const rowKey = ValueKey('subagent-plugin:demo:helper');
    expect(find.byKey(rowKey), findsOneWidget);
    // 插件行不提供启停开关（拨动会写桌面 disabledAgentIds，而桌面运行时
    // 对插件不应用禁用集，列表却显示已禁用=假状态）。
    expect(
      find.descendant(of: find.byKey(rowKey), matching: find.byType(Switch)),
      findsNothing,
      reason: '启停开关只给 source=user 的可编辑档案',
    );
    expect(
      find.descendant(
        of: find.byKey(rowKey),
        matching: find.byIcon(Icons.expand_more),
      ),
      findsOneWidget,
      reason: '行尾是展开箭头',
    );

    await tester.tap(find.byKey(rowKey));
    await _pumpFrames(tester, 6);
    expect(
      find.byKey(const ValueKey('override-model-plugin:demo:helper')),
      findsOneWidget,
      reason: '点行展开模型/思考档配置区',
    );
  });

  testWidgets('旧桌面丢 inheritParentModel：跟随主模型弹回默认并提示版本要求', (
    tester,
  ) async {
    await setSize(tester);
    final channel = _FixChannel(oldDesktop: true);
    final app = _FixApp(_FixBridge(channel));
    await _pumpPage(tester, app);

    const rowKey = ValueKey('subagent-built-in:built-in:general-purpose');
    await tester.tap(find.byKey(rowKey));
    await _pumpFrames(tester, 4);
    await tester.tap(
      find.byKey(
        const ValueKey('override-model-built-in:built-in:general-purpose'),
      ),
    );
    await _pumpFrames(tester, 6);
    await tester.tap(find.byKey(const ValueKey('subagent-model-follow-main')));
    await _pumpFrames(tester, 8);

    expect(channel.calls, hasLength(1));
    expect(channel.calls.single.$1, 'setBuiltInModelOverride');
    expect(
      channel.calls.single.$2['inheritParentModel'],
      isTrue,
      reason: '写入载荷确为跟随主模型',
    );
    expect(
      find.text('当前桌面端版本不支持「跟随主模型」（需 ZCode 4.1.2 及以上）'),
      findsOneWidget,
      reason: '回读弹回默认时补人话提示，不静默',
    );
  });

  testWidgets('新桌面记住跟随态：回读一致不误报提示', (tester) async {
    await setSize(tester);
    final channel = _FixChannel();
    final app = _FixApp(_FixBridge(channel));
    await _pumpPage(tester, app);

    const rowKey = ValueKey('subagent-built-in:built-in:general-purpose');
    await tester.tap(find.byKey(rowKey));
    await _pumpFrames(tester, 4);
    await tester.tap(
      find.byKey(
        const ValueKey('override-model-built-in:built-in:general-purpose'),
      ),
    );
    await _pumpFrames(tester, 6);
    await tester.tap(find.byKey(const ValueKey('subagent-model-follow-main')));
    await _pumpFrames(tester, 8);

    expect(
      find.text('当前桌面端版本不支持「跟随主模型」（需 ZCode 4.1.2 及以上）'),
      findsNothing,
      reason: '回读仍是跟随态，不弹版本提示',
    );
    expect(find.text('跟随主模型'), findsOneWidget, reason: '行内下拉显示跟随态');
  });

  // 以下三例走旧桌面（写入后跟随态丢失）：只有回读确实拿到该代理且不是
  // 跟随态才提示——无法核对的三种情形都不得误报成版本不支持。

  testWidgets('保存后回读失败：无法核对，不误报版本提示', (tester) async {
    await setSize(tester);
    final channel = _FixChannel(oldDesktop: true);
    final app = _FixApp(_FixBridge(channel));
    await _pumpPage(tester, app);
    await tester.tap(
      find.byKey(const ValueKey('subagent-built-in:built-in:general-purpose')),
    );
    await _pumpFrames(tester, 4);
    await tester.tap(
      find.byKey(
        const ValueKey('override-model-built-in:built-in:general-purpose'),
      ),
    );
    await _pumpFrames(tester, 6);
    // 保存后的第一次 list（回读）抛错。
    channel.failNextList = true;
    await tester.tap(find.byKey(const ValueKey('subagent-model-follow-main')));
    await _pumpFrames(tester, 8);

    expect(channel.calls, hasLength(1));
    expect(
      find.text('当前桌面端版本不支持「跟随主模型」（需 ZCode 4.1.2 及以上）'),
      findsNothing,
      reason: '回读拿不到结果=无法核对，不得拿保存前的旧列表下结论',
    );
  });

  testWidgets('保存后代理已不在回读列表：无法核对，不误报版本提示', (tester) async {
    await setSize(tester);
    final channel = _FixChannel(oldDesktop: true);
    final app = _FixApp(_FixBridge(channel));
    await _pumpPage(tester, app);
    await tester.tap(
      find.byKey(const ValueKey('subagent-built-in:built-in:general-purpose')),
    );
    await _pumpFrames(tester, 4);
    await tester.tap(
      find.byKey(
        const ValueKey('override-model-built-in:built-in:general-purpose'),
      ),
    );
    await _pumpFrames(tester, 6);
    channel.dropBuiltInOnList = true;
    await tester.tap(find.byKey(const ValueKey('subagent-model-follow-main')));
    await _pumpFrames(tester, 8);

    expect(channel.calls, hasLength(1));
    expect(
      find.text('当前桌面端版本不支持「跟随主模型」（需 ZCode 4.1.2 及以上）'),
      findsNothing,
    );
  });

  testWidgets('回读被并发拉取取代：无法核对，不误报版本提示', (tester) async {
    await setSize(tester);
    // 内置行展开后自定义组会被推到屏外：加高视口让启停开关行同屏可达。
    tester.view.physicalSize = const Size(375, 1800);
    final channel = _FixChannel(oldDesktop: true);
    final app = _FixApp(_FixBridge(channel));
    await _pumpPage(tester, app);
    await tester.tap(
      find.byKey(const ValueKey('subagent-built-in:built-in:general-purpose')),
    );
    await _pumpFrames(tester, 4);
    await tester.tap(
      find.byKey(
        const ValueKey('override-model-built-in:built-in:general-purpose'),
      ),
    );
    await _pumpFrames(tester, 6);

    // 此后的 list 挂起：保存后的回读在途时，再拨另一行的启停开关触发
    // 一次更新的列表拉取——回读被取代。
    channel.holdLists = true;
    await tester.tap(find.byKey(const ValueKey('subagent-model-follow-main')));
    await _pumpFrames(tester, 4);
    expect(channel.pendingLists, hasLength(1), reason: '前置：回读在途');
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('subagent-my-agent')),
        matching: find.byType(Switch),
      ),
    );
    await _pumpFrames(tester, 4);
    expect(channel.pendingLists, hasLength(2), reason: '前置：并发拉取在途');

    channel.pendingLists[0].complete(channel.listPayload());
    await _pumpFrames(tester, 4);
    expect(
      find.text('当前桌面端版本不支持「跟随主模型」（需 ZCode 4.1.2 及以上）'),
      findsNothing,
      reason: '被取代的回读拿不到结果，不得下结论',
    );
    channel.pendingLists[1].complete(channel.listPayload());
    await _pumpFrames(tester, 6);
    expect(
      find.text('当前桌面端版本不支持「跟随主模型」（需 ZCode 4.1.2 及以上）'),
      findsNothing,
    );
    channel.holdLists = false;
  });

  testWidgets('已有列表时后台重拉不整页转圈，展开态与行内配置区保留', (tester) async {
    await setSize(tester);
    final channel = _FixChannel();
    final app = _FixApp(_FixBridge(channel));
    await _pumpPage(tester, app);

    await tester.tap(
      find.byKey(const ValueKey('subagent-built-in:built-in:general-purpose')),
    );
    await _pumpFrames(tester, 4);
    expect(
      find.byKey(
        const ValueKey('override-model-built-in:built-in:general-purpose'),
      ),
      findsOneWidget,
      reason: '前置：行已展开',
    );

    // 保存后的回读挂起一个往返：期间列表与展开态必须原样在场。
    channel.holdLists = true;
    await tester.tap(
      find.byKey(
        const ValueKey('override-model-built-in:built-in:general-purpose'),
      ),
    );
    await _pumpFrames(tester, 6);
    await tester.tap(
      find.byKey(const ValueKey('subagent-model-option-prov-a/glm-test')),
    );
    await _pumpFrames(tester, 4);
    expect(channel.pendingLists, hasLength(1), reason: '前置：回读在途');

    expect(
      find.byKey(const ValueKey('subagent-list')),
      findsOneWidget,
      reason: '重拉在途不得把整页换成转圈',
    );
    expect(find.text('正在加载子代理…'), findsNothing);
    expect(
      find.byKey(
        const ValueKey('override-thought-built-in:built-in:general-purpose'),
      ),
      findsOneWidget,
      reason: '展开态随列表保留，不必每次保存后重新展开',
    );

    channel.pendingLists.single.complete(channel.listPayload());
    await _pumpFrames(tester, 6);
    expect(find.text('GLM-Test'), findsOneWidget);
    expect(
      find.byKey(
        const ValueKey('override-thought-built-in:built-in:general-purpose'),
      ),
      findsOneWidget,
    );
    channel.holdLists = false;
  });

  testWidgets('工作区作用域的自定义档案：行尾有编辑/删除菜单，不出启停开关', (
    tester,
  ) async {
    await setSize(tester);
    final channel = _FixChannel();
    channel.extraUserAgents = [
      channel._agent('ws-agent', 'ws-agent', 'user', 'workspace'),
    ];
    final app = _FixApp(_FixBridge(channel));
    await _pumpPage(tester, app);

    final row = find.byKey(const ValueKey('subagent-ws-agent'));
    expect(row, findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.byType(Switch)),
      findsNothing,
      reason: '启停开关仅用户作用域（官方 supportsEnabledToggle 同口径）',
    );
    final menu = find.descendant(
      of: row,
      matching: find.byType(PopupMenuButton<String>),
    );
    expect(
      menu,
      findsOneWidget,
      reason: '工作区作用域的自定义档案同样可编辑/删除，行尾须有菜单',
    );

    await tester.tap(menu);
    await _pumpFrames(tester, 6);
    expect(find.text('编辑'), findsOneWidget);
    expect(find.text('删除'), findsOneWidget);
    await tester.tapAt(const Offset(5, 300));
    await _pumpFrames(tester, 4);
  });

  testWidgets('英文模式思考档 xhigh 显示官方英文档名，不显原始枚举', (tester) async {
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    await setSize(tester);
    final channel = _FixChannel();
    final app = _XhighApp(_FixBridge(channel));
    await _pumpPage(tester, app);

    await tester.tap(
      find.byKey(const ValueKey('subagent-built-in:built-in:general-purpose')),
    );
    await _pumpFrames(tester, 4);
    await tester.tap(
      find.byKey(
        const ValueKey('override-model-built-in:built-in:general-purpose'),
      ),
    );
    await _pumpFrames(tester, 6);
    await tester.tap(
      find.byKey(const ValueKey('subagent-model-option-prov-a/glm-test')),
    );
    await _pumpFrames(tester, 8);
    await tester.tap(
      find.byKey(
        const ValueKey('override-thought-built-in:built-in:general-purpose'),
      ),
    );
    await _pumpFrames(tester, 6);

    expect(find.text('Extra high'), findsOneWidget, reason: 'xhigh→官方英文档名');
    expect(find.text('xhigh'), findsNothing, reason: '不显原始枚举名');
    // 菜单会盖住行内当前值：当前档（继承）在菜单里打勾标出。
    expect(
      find.descendant(
        of: find.widgetWithText(PopupMenuItem<String>, 'Inherit'),
        matching: find.byIcon(Icons.check),
      ),
      findsOneWidget,
      reason: '当前值须有选中标记',
    );
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(L10n.missingTranslations, isEmpty);
    await tester.tap(find.text('Extra high'));
    await _pumpFrames(tester, 8);
    expect(
      channel.calls.last.$2['modelSelection']['options']['reasoningLevel'],
      'xhigh',
      reason: '载荷仍是原始枚举值',
    );
    expect(find.text('Extra high'), findsOneWidget, reason: '行内当前值同款');
  });

  testWidgets('列表回包乱序：先发后至的旧回包不得覆写新状态', (tester) async {
    await setSize(tester);
    final channel = _FixChannel();
    final app = _FixApp(_FixBridge(channel));
    channel.holdLists = true;
    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const SubagentsPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(channel.pendingLists, hasLength(1), reason: '进页首次 list 挂起');

    // 首次未回包时点刷新 → 第二次 list。
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pump(const Duration(milliseconds: 100));
    expect(channel.pendingLists, hasLength(2));

    // 后发的先回（新数据），先发的后回（旧数据）。
    channel.pendingLists[1].complete({
      'agents': <Map<String, dynamic>>[],
      'pluginAgents': <Map<String, dynamic>>[],
      'userAgents': [_namedAgent('fresh-agent')],
    });
    await _pumpFrames(tester, 8);
    expect(find.text('fresh-agent'), findsOneWidget);

    channel.pendingLists[0].complete({
      'agents': <Map<String, dynamic>>[],
      'pluginAgents': <Map<String, dynamic>>[],
      'userAgents': [_namedAgent('stale-agent')],
    });
    await _pumpFrames(tester, 8);
    expect(
      find.text('fresh-agent'),
      findsOneWidget,
      reason: '最终显示后发回包的数据',
    );
    expect(
      find.text('stale-agent'),
      findsNothing,
      reason: '慢的旧回包不得覆写新状态',
    );
  });

  testWidgets('中文模式思考档显示中文档名（载荷仍下发原始枚举值）', (tester) async {
    await setSize(tester);
    final channel = _FixChannel();
    final app = _FixApp(_FixBridge(channel));
    await _pumpPage(tester, app);

    const rowKey = ValueKey('subagent-built-in:built-in:general-purpose');
    await tester.tap(find.byKey(rowKey));
    await _pumpFrames(tester, 4);
    // 先落一个显式模型（默认/跟随态思考档严格禁用）。
    await tester.tap(
      find.byKey(
        const ValueKey('override-model-built-in:built-in:general-purpose'),
      ),
    );
    await _pumpFrames(tester, 6);
    await tester.tap(
      find.byKey(const ValueKey('subagent-model-option-prov-a/glm-test')),
    );
    await _pumpFrames(tester, 8);
    expect(find.text('GLM-Test'), findsOneWidget, reason: '显式模型已落');

    // 展开思考档菜单：档位出中文档名，不再是英文裸值。
    await tester.tap(
      find.byKey(
        const ValueKey('override-thought-built-in:built-in:general-purpose'),
      ),
    );
    await _pumpFrames(tester, 6);
    expect(find.text('低'), findsOneWidget, reason: 'low→中文档名');
    expect(find.text('高'), findsOneWidget, reason: 'high→中文档名');
    expect(find.text('low'), findsNothing, reason: '不显英文裸值');
    expect(find.text('high'), findsNothing, reason: '不显英文裸值');

    await tester.tap(find.text('高'));
    await _pumpFrames(tester, 8);
    expect(
      channel.calls.last.$2['modelSelection']['options']['reasoningLevel'],
      'high',
      reason: '载荷仍是原始枚举值',
    );
    expect(
      find.text('高'),
      findsOneWidget,
      reason: '行内当前值也显示中文档名',
    );
    expect(find.text('high'), findsNothing);

    // 再次展开：选中标记跟着当前档走。
    await tester.tap(
      find.byKey(
        const ValueKey('override-thought-built-in:built-in:general-purpose'),
      ),
    );
    await _pumpFrames(tester, 6);
    expect(
      find.descendant(
        of: find.widgetWithText(PopupMenuItem<String>, '高'),
        matching: find.byIcon(Icons.check),
      ),
      findsOneWidget,
      reason: '已选「高」后打勾应落在「高」上',
    );
    await tester.tapAt(const Offset(5, 300));
    await _pumpFrames(tester, 4);
  });

  testWidgets('英文模式删除确认框正文不漏翻且对话框无中文残留', (tester) async {
    L10n.setTestLocale('en-US');
    await setSize(tester);
    final app = _FixApp(_FixBridge(_FixChannel()));
    await _pumpPage(tester, app);

    const rowKey = ValueKey('subagent-my-agent');
    await tester.tap(
      find.descendant(
        of: find.byKey(rowKey),
        matching: find.byType(PopupMenuButton<String>),
      ),
    );
    await _pumpFrames(tester, 6);
    await tester.tap(find.text('Delete').last);
    await _pumpFrames(tester, 6);

    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(
          'The subagent definition file will be deleted. This cannot be undone.',
        ),
      ),
      findsOneWidget,
      reason: '确认框正文使用英文词表条目',
    );
    // 对话框可见文本全部无 CJK 残留（标题/按钮一并覆盖）。
    final dialogTexts = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(Text),
          ),
        )
        .whereType<Text>();
    for (final t in dialogTexts) {
      expect(
        hasCjk(t.data ?? ''),
        isFalse,
        reason: '对话框不得残留中文文案：${t.data}',
      );
    }

    await tester.tap(find.text('Cancel'));
    await _pumpFrames(tester, 4);
  });

  // 真字体渲染采集（人工目检用）：本批改动的三个界面状态。
  testWidgets('采集：插件子智能体行不出启停开关（行尾展开箭头）', (tester) async {
    await setSize(tester);
    await _pumpPage(
      tester,
      _FixApp(_FixBridge(_FixChannel())),
      theme: reviewTheme(Brightness.light),
    );
    await snapWithRealFonts(tester, 'review-fix-subagents-plugin-row-light');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('采集：旧桌面「跟随主模型」弹回默认后的版本提示', (tester) async {
    await setSize(tester);
    final channel = _FixChannel(oldDesktop: true);
    await _pumpPage(
      tester,
      _FixApp(_FixBridge(channel)),
      theme: reviewTheme(Brightness.dark),
    );
    await tester.tap(
      find.byKey(const ValueKey('subagent-built-in:built-in:general-purpose')),
    );
    await _pumpFrames(tester, 4);
    await tester.tap(
      find.byKey(
        const ValueKey('override-model-built-in:built-in:general-purpose'),
      ),
    );
    await _pumpFrames(tester, 6);
    await tester.tap(
      find.byKey(const ValueKey('subagent-model-follow-main')),
    );
    await _pumpFrames(tester, 8);
    await snapWithRealFonts(
      tester,
      'review-fix-subagents-follow-main-hint-dark',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('采集：思考档菜单显示中文档名', (tester) async {
    await setSize(tester);
    await _pumpPage(
      tester,
      _FixApp(_FixBridge(_FixChannel())),
      theme: reviewTheme(Brightness.light),
    );
    await tester.tap(
      find.byKey(const ValueKey('subagent-built-in:built-in:general-purpose')),
    );
    await _pumpFrames(tester, 4);
    await tester.tap(
      find.byKey(
        const ValueKey('override-model-built-in:built-in:general-purpose'),
      ),
    );
    await _pumpFrames(tester, 6);
    await tester.tap(
      find.byKey(
        const ValueKey('subagent-model-option-prov-a/glm-test'),
      ),
    );
    await _pumpFrames(tester, 8);
    await tester.tap(
      find.byKey(
        const ValueKey('override-thought-built-in:built-in:general-purpose'),
      ),
    );
    await _pumpFrames(tester, 6);
    await snapWithRealFonts(tester, 'review-fix-subagents-thought-menu-light');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('采集：英文界面思考档菜单（Extra high）', (tester) async {
    L10n.setTestLocale('en-US');
    await setSize(tester);
    await _pumpPage(
      tester,
      _XhighApp(_FixBridge(_FixChannel())),
      theme: reviewTheme(Brightness.light),
    );
    await tester.tap(
      find.byKey(const ValueKey('subagent-built-in:built-in:general-purpose')),
    );
    await _pumpFrames(tester, 4);
    await tester.tap(
      find.byKey(
        const ValueKey('override-model-built-in:built-in:general-purpose'),
      ),
    );
    await _pumpFrames(tester, 6);
    await tester.tap(
      find.byKey(const ValueKey('subagent-model-option-prov-a/glm-test')),
    );
    await _pumpFrames(tester, 8);
    await tester.tap(
      find.byKey(
        const ValueKey('override-thought-built-in:built-in:general-purpose'),
      ),
    );
    await _pumpFrames(tester, 6);
    expect(find.text('Extra high'), findsOneWidget);
    await snapWithRealFonts(tester, 'review-fix-subagents-thought-menu-en-light');
    await tester.pumpWidget(const SizedBox());
  });

  for (final brightness in Brightness.values) {
    testWidgets('采集：工作区作用域的自定义子智能体行（菜单、无开关，${brightness.name}）', (
      tester,
    ) async {
      await setSize(tester);
      final channel = _FixChannel();
      channel.extraUserAgents = [
        channel._agent('ws-agent', 'ws-agent', 'user', 'workspace'),
      ];
      await _pumpPage(
        tester,
        _FixApp(_FixBridge(channel)),
        theme: reviewTheme(brightness),
      );
      expect(find.byKey(const ValueKey('subagent-ws-agent')), findsOneWidget);
      await snapWithRealFonts(
        tester,
        'review-fix-subagents-workspace-row-${brightness.name}',
      );
      await tester.pumpWidget(const SizedBox());
    });
  }
}
