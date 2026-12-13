import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/demo/demo_app_state.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/transport/channel_client.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/rpc_frame_transport.dart';
import 'package:zpocket/transport/z_transport.dart' show AccountV2Profile;
import 'package:zpocket/ui/background_works_page.dart';
import 'package:zpocket/ui/conversation_message_cells.dart';
import 'package:zpocket/ui/conversation_page.dart';
import 'package:zpocket/ui/subagent_list_sheet.dart';
import 'package:zpocket/ui/subagents_page.dart';

import 'real_font_snapshot.dart';

// ─────────────────────────────────────────────────────────────────────────────
// 内置子智能体三态 fixtures
// ─────────────────────────────────────────────────────────────────────────────

class _Pf8Channel extends ChannelClient {
  _Pf8Channel() : super(sendBody: (_) {});

  final calls = <(String, Map<String, dynamic>)>[];
  final overridesById = <String, Map<String, dynamic>?>{};
  final inheritParentByName = <String>{};
  final effectiveModelById = <String, Map<String, dynamic>>{};
  Completer<void>? holdSetOverride;

  Map<String, dynamic> _agent(
    String id,
    String name,
    String source,
    String scope,
  ) {
    final override = overridesById[id];
    final effective = override ?? effectiveModelById[id];
    final inherit =
        source == 'built-in' &&
        override == null &&
        inheritParentByName.contains(name);
    // 采集图会进人工目检与更新说明配图：描述用贴近真实目录的文案，
    // 不用占位符（断言不依赖描述文本）。
    final descriptions = L10n.resolvedLocale == 'en-US'
        ? const {
            'general-purpose':
                'General-purpose agent for researching complex questions, searching code, and running multi-step tasks',
            'Explore': 'Fast search across large codebases by file patterns and keywords',
            'demo:helper': 'Demo plugin agent',
          }
        : const {
            'general-purpose': '搜索代码、执行多步任务的通用智能体',
            'Explore': '按文件模式与关键字并行搜索大型代码库',
            'demo:helper': '演示用插件智能体',
          };
    return {
      'id': id,
      'name': name,
      'description': descriptions[name] ?? '$name description',
      'systemPrompt': '',
      'source': source,
      'scope': scope,
      'enabled': true,
      'readOnly': true,
      if (effective != null) 'modelSelection': effective,
      if (override != null) 'modelSelectionOverride': override,
      if (inherit) 'inheritParentModel': true,
    };
  }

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
            _agent(
              'built-in:built-in:general-purpose',
              'general-purpose',
              'built-in',
              'built-in',
            ),
            _agent('built-in:built-in:explore', 'Explore', 'built-in', 'built-in'),
          ],
          'pluginAgents': [
            _agent('plugin:demo:helper', 'demo:helper', 'plugin', 'plugin'),
          ],
          'userAgents': const [],
        };
      case 'setBuiltInModelOverride':
        final a = (args.first as Map).cast<String, dynamic>();
        calls.add((method, a));
        if (holdSetOverride != null) {
          await holdSetOverride!.future;
        }
        final name = '${a['agentName']}';
        final id = name == 'Explore'
            ? 'built-in:built-in:explore'
            : 'built-in:built-in:general-purpose';
        final ms = a['modelSelection'];
        inheritParentByName.remove(name);
        if (ms is Map) {
          overridesById[id] = ms.cast<String, dynamic>();
        } else {
          overridesById[id] = null;
          if (a['inheritParentModel'] == true) {
            inheritParentByName.add(name);
          }
        }
        return null;
      case 'setPluginAgentModelOverride':
        final a = (args.first as Map).cast<String, dynamic>();
        calls.add((method, a));
        final ms = a['modelSelection'];
        overridesById['${a['agentId']}'] =
            ms is Map ? ms.cast<String, dynamic>() : null;
        return null;
      default:
        return {};
    }
  }
}

class _Pf8Bridge implements BridgeSession {
  final _Pf8Channel channel = _Pf8Channel();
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
  String? get workspaceKey => 'ws-pf8';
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

class _Pf8App extends AppState {
  @override
  final _Pf8Bridge bridge = _Pf8Bridge();

  @override
  Map<String, dynamic>? get activeWorkspace => const {
    'workspacePath': '/example-workspace',
    'workspaceIdentity': 'ws-pf8',
  };

  @override
  Future<List<dynamic>> modelSelectionOptions() async => [
    ConfigOption.fromMap({
      'id': 'model',
      'name': 'Model',
      'options': const [
        {
          'value': 'prov-a/glm-5.4',
          'name': 'GLM-5.4',
          'modelProviderId': 'prov-a',
          'modelThoughtLevels': ['low', 'high'],
        },
      ],
    }),
  ];
}

// ─────────────────────────────────────────────────────────────────────────────
// 后台子智能体与后台工作停驻态 fixtures
// ─────────────────────────────────────────────────────────────────────────────

class _Pf9SubagentsApp extends AppState {
  Map<String, dynamic> payload;
  final ConversationState projection = ConversationState();
  final List<(String, String)> stops = [];
  int subagentLoads = 0;

  _Pf9SubagentsApp(this.payload);

  @override
  Map<String, ConversationState> get conversationStates => {
    's-pf9': projection,
  };

  @override
  LinkPhase get phase => LinkPhase.online;

  @override
  Future<Map<String, dynamic>?> sessionSubagents(
    String sessionId, {
    String? endedCursor,
    int endedLimit = 20,
  }) async {
    subagentLoads++;
    return payload;
  }

  @override
  Future<dynamic> stopSubagent(
    String sessionId,
    String taskId,
    String executionId,
  ) async {
    stops.add((taskId, executionId));
    return {'status': 'accepted'};
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 编辑重发文件改动 fixtures (Transport + UI)
// ─────────────────────────────────────────────────────────────────────────────

class _CaptureChannel extends ChannelClient {
  _CaptureChannel() : super(sendBody: (_) {});

  final List<Map<String, dynamic>> sentCommands = [];

  @override
  Future<dynamic> call(
    String channel,
    String method,
    List<Object?> args, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    if (method == 'conversationHandshakeV4') {
      return {
        'protocolVersion': 3,
        'connectionId': 'c-1',
        'clientMode': 'web-remote-replayable',
        'deliveryProfile': 'replayable',
        'serverTime': 1700000000000,
        'capabilities': const {},
      };
    }
    if (method == 'conversationSubscribeV4' ||
        method == 'subscribeConversationV4') {
      return {
        'ack': {
          'subscriptionId': 'sub-cap',
          'topic': 'conversation/s-cap',
          'status': 'accepted',
        },
      };
    }
    if (method == 'sendConversationCommandV4') {
      final params = (args.first as Map).cast<String, dynamic>();
      final env = (params['envelope'] as Map).cast<String, dynamic>();
      sentCommands.add(env);
      return {
        'status': 'accepted',
        'revisionAtDecision': 5,
        'result': {
          'type': 'editUserQuery',
          'disposition': 'rewind',
          'sessionId': 's-cap',
          'replacementKind': 'sendText',
        },
      };
    }
    return {};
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
  String? get workspaceKey => 'ws-cap';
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

class _Pf10Sub implements ConversationSubscription {
  _Pf10Sub(this.state);
  @override
  final ConversationState state;
  @override
  bool get hasLiveFrames => true;
  @override
  String? get subscriptionId => 'sub-pf10';
  @override
  bool get isDisposed => false;
  @override
  String get topic => 'conversation/s-pf10';
  @override
  Future<void> dispose() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Pf10App extends AppState {
  final _Pf10Sub sub;
  final List<({String sessionId, Map<String, dynamic> target, String newText, String? workspaceMode, String? replacementKind})>
      editCalls = [];
  dynamic Function(String sessionId, Map<String, dynamic> target, String newText, String? workspaceMode, String? replacementKind)?
      editHandler;

  _Pf10App(this.sub) {
    // 真实 AppState 会在首次凭据查询时填入 activeProfile；本桩直接固定，
    // 否则首查迟到的档案会让会话页误判「切电脑」而退出。
    activeProfile = AccountV2Profile(
      deviceSid: 'd-pf10',
      label: '测试电脑',
      addedAt: _pf10AddedAt,
    );
  }

  static final _pf10AddedAt = DateTime(2026, 1, 1);

  @override
  LinkPhase get phase => LinkPhase.online;

  @override
  Future<ConversationSubscription> ensureConversation(
    String sessionId, {
    Object? seedCacheEntry,
  }) async => sub;

  @override
  Future<dynamic> editUserQuery(
    String sessionId,
    Map<String, dynamic> target,
    String newText, {
    String? workspaceMode,
    String? replacementKind,
  }) async {
    editCalls.add((
      sessionId: sessionId,
      target: target,
      newText: newText,
      workspaceMode: workspaceMode,
      replacementKind: replacementKind,
    ));
    if (editHandler != null) {
      return editHandler!(sessionId, target, newText, workspaceMode, replacementKind);
    }
    return {
      'status': 'accepted',
      'result': {
        'type': 'editUserQuery',
        'disposition': 'rewind',
        'sessionId': sessionId,
        'replacementKind': 'sendText',
      },
    };
  }
}

ConversationState _pf10State({
  bool canRewindFiles = true,
  bool reverted = false,
  String phase = 'completed',
  List<Map<String, dynamic>> attachments = const [],
  List<Map<String, dynamic>> conversationQuotes = const [],
}) {
  return ConversationState()
    ..applySeed(
      ConversationSeed(
        rows: [
          {
            'rowId': 1,
            'kind': 'turnHeader',
            'turnId': 't1',
            'entityId': 'th-1',
            'state': phase == 'running' ? 'running' : 'completedSuccess',
            'createdAt': 1700000000000,
            'fileChanges': {
              'files': 2,
              'additions': 10,
              'deletions': 2,
              'state': reverted ? 'reverted' : 'active',
            },
            if (canRewindFiles) 'actions': const {'canRewindFiles': true},
          },
          {
            'rowId': 2,
            'kind': 'userInput',
            'turnId': 't1',
            'entityId': 'msg-1',
            'text': '修改配置文件',
            'createdAt': 1700000000001,
            'actions': {'canEdit': true, 'editDisposition': 'rewind'},
            if (attachments.isNotEmpty) 'attachments': attachments,
            if (conversationQuotes.isNotEmpty)
              'conversationQuotes': conversationQuotes,
          },
          const {
            'rowId': 3,
            'kind': 'assistantText',
            'turnId': 't1',
            'entityId': 'a-1',
            'state': 'complete',
            'text': '已修改完成',
            'createdAt': 1700000000100,
          },
        ],
        logEpoch: 'e1',
        seq: 3,
        firstRowId: 1,
        totalCount: 3,
        snapshot: {
          'title': '编辑重发测试',
          'control': {'phase': phase},
        },
      ),
    );
}

Future<void> _openEditDialog(WidgetTester tester) async {
  final bubbleRect = tester.getRect(find.byType(UserBubble));
  await tester.longPressAt(Offset(bubbleRect.right - 4, bubbleRect.top + 4));
  await tester.pumpAndSettle();
  await tester.tap(find.text('编辑并重发'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadRealFonts);

  // ═══════════════════════════════════════════════════════════════════════════
  // 内置子智能体三态
  // ═══════════════════════════════════════════════════════════════════════════
  group('内置子智能体三态', () {
    test('纯函数：三态解析、旧桌面缺字段回落、指定覆盖优先于跟随、插件忽略跟随', () {
      final gpDefault = {
        'id': 'built-in:built-in:general-purpose',
        'name': 'general-purpose',
        'source': 'built-in',
        'scope': 'built-in',
      };
      expect(resolveSubagentModelMode(gpDefault), SubagentModelMode.autoDefault);

      final gpFollow = {...gpDefault, 'inheritParentModel': true};
      expect(resolveSubagentModelMode(gpFollow), SubagentModelMode.followMain);

      // 畸形并发：override 与 inheritParentModel 同在时，override 优先。
      final gpBoth = {
        ...gpFollow,
        'modelSelectionOverride': {'providerId': 'p', 'modelId': 'm'},
      };
      expect(resolveSubagentModelMode(gpBoth), SubagentModelMode.explicit);

      // 插件子代理即使带 inheritParentModel 也维持两态（真实线上形状：
      // scope 枚举只有 built-in/user/workspace，插件以 user/workspace 作用域
      // + source=plugin 下发，常见默认安装=user）。
      final plugin = {
        'id': 'plugin:demo:helper',
        'name': 'demo:helper',
        'source': 'plugin',
        'scope': 'user',
        'inheritParentModel': true,
      };
      expect(resolveSubagentModelMode(plugin), SubagentModelMode.autoDefault);

      expect(
        buildSubagentModelOverridePayload(
          gpDefault,
          mode: SubagentModelMode.followMain,
        ),
        {
          'agentName': 'general-purpose',
          'modelSelection': null,
          'inheritParentModel': true,
        },
      );
      expect(
        buildSubagentModelOverridePayload(
          gpDefault,
          mode: SubagentModelMode.autoDefault,
        ),
        {'agentName': 'general-purpose', 'modelSelection': null},
      );
      expect(
        buildSubagentModelOverridePayload(
          gpDefault,
          mode: SubagentModelMode.explicit,
          modelSelection: const {'providerId': 'p', 'modelId': 'm'},
        ),
        {
          'agentName': 'general-purpose',
          'modelSelection': {'providerId': 'p', 'modelId': 'm'},
        },
      );
      expect(
        buildSubagentModelOverridePayload(
          plugin,
          mode: SubagentModelMode.followMain,
        ),
        {'agentId': 'plugin:demo:helper', 'modelSelection': null},
        reason: '插件子代理绝不下发 inheritParentModel',
      );
    });

    testWidgets('三态切换完整 RPC 载荷、桌面跟随重存不误清、插件保持两态', (tester) async {
      tester.view.physicalSize = const Size(375, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final app = _Pf8App();
      app.bridge.channel.inheritParentByName.add('Explore');

      await tester.pumpWidget(
        AppStateScope(
          app: app,
          child: MaterialApp(
            theme: buildAppTheme(),
            home: const SubagentsPage(),
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      await tester.tap(
        find.byKey(const ValueKey('subagent-built-in:built-in:general-purpose')),
      );
      await tester.tap(
        find.byKey(const ValueKey('subagent-built-in:built-in:explore')),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('默认（自动匹配）'), findsOneWidget);
      expect(find.text('跟随主模型'), findsOneWidget);

      // 对抗审查发现 回归：桌面已设 Explore=跟随主模型且带有效 modelSelection，
      // 思考档必须严格禁用（enabled==false），不得误把跟随态覆写成 explicit。
      app.bridge.channel.effectiveModelById['built-in:built-in:explore'] = {
        'providerId': 'prov-a',
        'modelId': 'glm-5.4',
      };
      // 点选已选中的「跟随主模型」→ no-op 保护，仍保留跟随、不误发冗余清空
      final callsBefore = app.bridge.channel.calls.length;
      await tester.tap(
        find.byKey(const ValueKey('override-model-built-in:built-in:explore')),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.byKey(const ValueKey('subagent-model-follow-main')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(app.bridge.channel.calls.length, callsBefore);
      expect(app.bridge.channel.inheritParentByName, contains('Explore'));

      // 思考档处于非 explicit 态时必须禁用
      final exploreThought = tester.widget<PopupMenuButton<String>>(
        find.byKey(const ValueKey('override-thought-built-in:built-in:explore')),
      );
      expect(exploreThought.enabled, isFalse);

      // 默认 → 跟随主模型 → 指定模型 → 跟随主模型 → 回到默认（覆盖全部有向边）
      Future<void> pickGp(Key optionKey) async {
        await tester.ensureVisible(
          find.byKey(
            const ValueKey('override-model-built-in:built-in:general-purpose'),
          ),
        );
        await tester.tap(
          find.byKey(
            const ValueKey('override-model-built-in:built-in:general-purpose'),
          ),
        );
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.tap(find.byKey(optionKey));
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await pickGp(const ValueKey('subagent-model-follow-main'));
      expect(app.bridge.channel.calls.last.$2, {
        'agentName': 'general-purpose',
        'modelSelection': null,
        'inheritParentModel': true,
      });

      await pickGp(const ValueKey('subagent-model-option-prov-a/glm-5.4'));
      expect(app.bridge.channel.calls.last.$2, {
        'agentName': 'general-purpose',
        'modelSelection': {'providerId': 'prov-a', 'modelId': 'glm-5.4'},
      });
      expect(app.bridge.channel.inheritParentByName.contains('general-purpose'), isFalse);

      // 回归：已选显式模型带思考档后，再次点选同一个模型应命中 no-op 守卫并保留思考档
      await tester.ensureVisible(
        find.byKey(
          const ValueKey('override-thought-built-in:built-in:general-purpose'),
        ),
      );
      await tester.tap(
        find.byKey(
          const ValueKey('override-thought-built-in:built-in:general-purpose'),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // 思考档菜单出中文档名，载荷仍是原始枚举值。
      await tester.tap(find.text('高'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(app.bridge.channel.calls.last.$2, {
        'agentName': 'general-purpose',
        'modelSelection': {
          'providerId': 'prov-a',
          'modelId': 'glm-5.4',
          'options': {'reasoningLevel': 'high'},
        },
      });
      final callsBeforeRepick = app.bridge.channel.calls.length;
      await pickGp(const ValueKey('subagent-model-option-prov-a/glm-5.4'));
      expect(
        app.bridge.channel.calls.length,
        callsBeforeRepick,
        reason: '重选当前同一显式模型不得清空 reasoningLevel 或触发无意义 RPC',
      );

      // explicit → followMain
      await pickGp(const ValueKey('subagent-model-follow-main'));
      expect(app.bridge.channel.calls.last.$2, {
        'agentName': 'general-purpose',
        'modelSelection': null,
        'inheritParentModel': true,
      });
      expect(app.bridge.channel.inheritParentByName, contains('general-purpose'));

      // followMain → autoDefault
      await pickGp(const ValueKey('subagent-model-inherit'));
      expect(app.bridge.channel.calls.last.$2, {
        'agentName': 'general-purpose',
        'modelSelection': null,
      });
      expect(
        app.bridge.channel.calls.last.$2.containsKey('inheritParentModel'),
        isFalse,
      );

      // 对抗审查发现 回归：在途保存锁，保存未完成前连点行不会并发重入
      final gate = Completer<void>();
      app.bridge.channel.holdSetOverride = gate;
      await tester.tap(
        find.byKey(
          const ValueKey('override-model-built-in:built-in:general-purpose'),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.byKey(const ValueKey('subagent-model-follow-main')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final inFlightCount = app.bridge.channel.calls.length;
      // 弹层已关闭且控件在途禁用，再点不弹出也不追加 RPC
      await tester.tap(
        find.byKey(
          const ValueKey('override-model-built-in:built-in:general-purpose'),
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('subagent-model-inherit')), findsNothing);
      expect(app.bridge.channel.calls.length, inFlightCount);
      gate.complete();
      app.bridge.channel.holdSetOverride = null;
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // 插件子代理维持两态
      await tester.ensureVisible(
        find.byKey(const ValueKey('subagent-plugin:demo:helper')),
      );
      await tester.tap(
        find.byKey(const ValueKey('subagent-plugin:demo:helper')),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.ensureVisible(
        find.byKey(const ValueKey('override-model-plugin:demo:helper')),
      );
      await tester.tap(
        find.byKey(const ValueKey('override-model-plugin:demo:helper')),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        find.byKey(const ValueKey('subagent-model-follow-main')),
        findsNothing,
      );
      expect(find.text('继承默认'), findsWidgets);
    });

    testWidgets('英文与 320dp@1.3x 零缺译零溢出 + 真字体采集', (tester) async {
      for (final cfg in const [
        (name: 'pf8-subagents-light', brightness: Brightness.light, locale: 'zh-CN', width: 375.0, scale: 1.0),
        (name: 'pf8-subagents-dark', brightness: Brightness.dark, locale: 'zh-CN', width: 375.0, scale: 1.0),
        (name: 'pf8-subagents-en-320', brightness: Brightness.light, locale: 'en-US', width: 320.0, scale: 1.3),
      ]) {
        L10n.resetForTest();
        L10n.setTestLocale(cfg.locale);
        L10n.collectMissing = cfg.locale == 'en-US';
        tester.view.physicalSize = Size(cfg.width, 806);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        addTearDown(L10n.resetForTest);

        final app = _Pf8App();
        app.bridge.channel.inheritParentByName.add('Explore');
        await tester.pumpWidget(
          RepaintBoundary(
            key: realFontShotKey,
            child: AppStateScope(
              app: app,
              child: MaterialApp(
                key: ValueKey('app-${cfg.name}'),
                debugShowCheckedModeBanner: false,
                theme: reviewTheme(cfg.brightness),
                builder: (ctx, child) => MediaQuery(
                  data: MediaQuery.of(ctx).copyWith(
                    textScaler: TextScaler.linear(cfg.scale),
                  ),
                  child: child!,
                ),
                home: const SubagentsPage(),
              ),
            ),
          ),
        );
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.tap(
          find.byKey(const ValueKey('subagent-built-in:built-in:general-purpose')),
        );
        await tester.tap(
          find.byKey(const ValueKey('subagent-built-in:built-in:explore')),
        );
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        if (cfg.locale == 'en-US') {
          expect(find.text('Default (auto-match)'), findsOneWidget);
          expect(find.text('Follow main model'), findsOneWidget);
        }
        await snapWithRealFonts(tester, cfg.name);

        // 同时采集三态选择弹层（浅色+英文窄屏）
        if (cfg.name == 'pf8-subagents-light' ||
            cfg.name == 'pf8-subagents-dark' ||
            cfg.name == 'pf8-subagents-en-320') {
          await tester.tap(
            find.byKey(const ValueKey('override-model-built-in:built-in:explore')),
          );
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          await snapWithRealFonts(tester, '${cfg.name}-sheet');
          await tester.tapAt(const Offset(5, 5));
          for (var i = 0; i < 4; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
        }
        if (cfg.locale == 'en-US') {
          expect(L10n.missingTranslations, isEmpty);
        }
        expect(tester.takeException(), isNull);
      }
    });
  });

  // ═══════════════════════════════════════════════════════════════════════════
  // 后台子智能体与后台工作 parked 停驻态
  // ═══════════════════════════════════════════════════════════════════════════
  group('后台子智能体与后台工作 parked 停驻态', () {
    testWidgets('SubagentListSheet 三态/非running防护/停止门控/英文化/320dp@1.3x + 真字体采集', (
      tester,
    ) async {
      for (final cfg in const [
        (name: 'pf9-subagent-sheet-light', brightness: Brightness.light, locale: 'zh-CN', width: 375.0, scale: 1.0),
        (name: 'pf9-subagent-sheet-dark', brightness: Brightness.dark, locale: 'zh-CN', width: 375.0, scale: 1.0),
        (name: 'pf9-subagent-sheet-en-320', brightness: Brightness.light, locale: 'en-US', width: 320.0, scale: 1.3),
      ]) {
        L10n.resetForTest();
        L10n.setTestLocale(cfg.locale);
        L10n.collectMissing = cfg.locale == 'en-US';
        tester.view.physicalSize = Size(cfg.width, 806);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        addTearDown(L10n.resetForTest);

        // 真实协议形态：官方 4.1.2 `session/subagents` RPC 的 running 行不带
        // `parked` 字段（与官方桌面端实现一致），`parked` 与 `stopControl` 一样
        // 仅由会话快照 `subagents.running` 投影联接获得。
        final app = _Pf9SubagentsApp({
          'revision': 2,
          'childSessionIds': const [
            'c-parked',
            'c-active',
            'c-legacy',
            'c-wait',
            'c-done',
          ],
          'running': [
            {
              'childSessionId': 'c-parked',
              'subagentType': 'general-purpose',
              'title': '等待后续调度的长标题子智能体任务',
              'summary': '已回复，等待下次唤醒',
              'status': 'running',
            },
            {
              'childSessionId': 'c-active',
              'subagentType': 'Explore',
              'title': '检索代码仓库',
              'summary': '正在读取文件',
              'status': 'running',
            },
            {
              'childSessionId': 'c-legacy',
              'subagentType': 'Explore',
              'title': '旧桌面无字段项',
              'status': 'running',
            },
            {
              'childSessionId': 'c-wait',
              'subagentType': 'Explore',
              'title': '等待槽位',
              'status': 'waiting',
            },
          ],
          'ended': {
            'total': 1,
            'items': [
              {
                'childSessionId': 'c-done',
                'subagentType': 'Explore',
                'title': '已结束项',
                'status': 'success',
                'parked': true,
              },
            ],
          },
        });
        app.projection.applyFrame(
          const {
            'toSeq': 1,
            'payload': {
              'kind': 'snapshot',
              'snapshot': {
                'logEpoch': 'ep-pf9',
                'revision': 2,
                'control': {'phase': 'running'},
                'rows': {'firstRowId': 1, 'totalCount': 0, 'window': []},
                'subagents': {
                  'revision': 2,
                  'running': [
                    {
                      'childSessionId': 'c-parked',
                      'status': 'running',
                      'parked': true,
                      'stopControl': {'taskId': 't-1', 'executionId': 'e-1'},
                    },
                    {
                      'childSessionId': 'c-active',
                      'status': 'running',
                      'parked': false,
                      'stopControl': {'taskId': 't-2', 'executionId': 'e-2'},
                    },
                    {
                      'childSessionId': 'c-wait',
                      'status': 'waiting',
                      'parked': true,
                    },
                  ],
                },
              },
            },
          },
          onGap: () {},
        );

        await tester.pumpWidget(
          RepaintBoundary(
            key: realFontShotKey,
            child: AppStateScope(
              app: app,
              child: MaterialApp(
                key: ValueKey('app-${cfg.name}'),
                theme: reviewTheme(cfg.brightness),
                builder: (ctx, child) => MediaQuery(
                  data: MediaQuery.of(ctx).copyWith(
                    textScaler: TextScaler.linear(cfg.scale),
                  ),
                  child: child!,
                ),
                home: Scaffold(
                  body: Builder(
                    builder: (context) => TextButton(
                      key: const ValueKey('open-sheet'),
                      onPressed: () => showSubagentListSheet(
                        context,
                        sessionId: 's-pf9',
                        openSession: (_, {required sessionId, required title, required readOnly}) async {},
                      ),
                      child: const Text('open'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const ValueKey('open-sheet')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('subagent-parked-c-parked')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('subagent-parked-c-active')), findsNothing);
        expect(find.byKey(const ValueKey('subagent-parked-c-legacy')), findsNothing);
        expect(find.byKey(const ValueKey('subagent-parked-c-wait')), findsNothing);
        expect(find.byKey(const ValueKey('subagent-parked-c-done')), findsNothing);
        expect(find.byKey(const ValueKey('subagent-stop-c-parked')), findsOneWidget);
        expect(
          find.text(cfg.locale == 'en-US' ? 'Parked' : '停驻'),
          findsOneWidget,
        );

        await snapWithRealFonts(tester, cfg.name);

        if (cfg.name == 'pf9-subagent-sheet-light') {
          // 弹层打开期间经 state.updated 实时进入/退出停驻态应立即刷新
          app.projection.applyFrame(
            const {
              'fromSeq': 1,
              'toSeq': 2,
              'payload': {
                'kind': 'deltas',
                'deltas': [
                  {
                    'op': 'state.updated',
                    'patch': {
                      'subagents': {
                        'revision': 3,
                        'running': [
                          {
                            'childSessionId': 'c-parked',
                            'status': 'running',
                            'parked': true,
                            'stopControl': {
                              'taskId': 't-1',
                              'executionId': 'e-1',
                            },
                          },
                          {
                            'childSessionId': 'c-active',
                            'status': 'running',
                            'parked': true,
                            'stopControl': {
                              'taskId': 't-2',
                              'executionId': 'e-2',
                            },
                          },
                        ],
                      },
                    },
                  },
                ],
              },
            },
            onGap: () {},
          );
          await tester.pump();
          expect(
            find.byKey(const ValueKey('subagent-parked-c-active')),
            findsOneWidget,
            reason: '弹层打开期间收到 state.updated 应实时呈现停驻态',
          );

          await tester.tap(find.byKey(const ValueKey('subagent-stop-c-parked')));
          await tester.pumpAndSettle();
          expect(app.stops, [('t-1', 'e-1')]);

          // 回归：waiting → running+parked 以投影状态为准，且 revision 递增触发重拉收敛已结束子代理
          app.payload = {
            'revision': 4,
            'childSessionIds': const ['c-wait', 'c-parked'],
            'running': [
              {
                'childSessionId': 'c-wait',
                'subagentType': 'Explore',
                'title': '等待槽位',
                'status': 'waiting',
              },
            ],
            'ended': {
              'total': 1,
              'items': [
                {
                  'childSessionId': 'c-parked',
                  'subagentType': 'general-purpose',
                  'title': '等待后续调度的长标题子智能体任务',
                  'status': 'success',
                },
              ],
            },
          };
          final loadsBeforeRev = app.subagentLoads;
          app.projection.applyFrame(
            const {
              'fromSeq': 2,
              'toSeq': 3,
              'payload': {
                'kind': 'deltas',
                'deltas': [
                  {
                    'op': 'state.updated',
                    'patch': {
                      'subagents': {
                        'revision': 4,
                        'running': [
                          {
                            'childSessionId': 'c-wait',
                            'status': 'running',
                            'parked': true,
                          },
                        ],
                      },
                    },
                  },
                ],
              },
            },
            onGap: () {},
          );
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
          expect(
            app.subagentLoads,
            greaterThan(loadsBeforeRev),
            reason: 'subagents.revision 变化时应自动触发 session/subagents 重拉',
          );
          expect(
            find.byKey(const ValueKey('subagent-parked-c-wait')),
            findsOneWidget,
            reason: 'RPC 为 waiting 而实时投影已切 running+parked 时应立现停驻态',
          );
        }
        if (cfg.locale == 'en-US') {
          expect(L10n.missingTranslations, isEmpty);
        }
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('BackgroundWorksPage 三态/非running防护/取消门控/英文化/320dp@1.3x + 真字体采集', (
      tester,
    ) async {
      for (final cfg in const [
        (name: 'pf9-bgworks-light', brightness: Brightness.light, locale: 'zh-CN', width: 375.0, scale: 1.0),
        (name: 'pf9-bgworks-dark', brightness: Brightness.dark, locale: 'zh-CN', width: 375.0, scale: 1.0),
        (name: 'pf9-bgworks-en-320', brightness: Brightness.light, locale: 'en-US', width: 320.0, scale: 1.3),
      ]) {
        L10n.resetForTest();
        L10n.setTestLocale(cfg.locale);
        L10n.collectMissing = cfg.locale == 'en-US';
        tester.view.physicalSize = Size(cfg.width, 806);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        addTearDown(L10n.resetForTest);

        final state = ConversationState()
          ..applySeed(
            const ConversationSeed(
              rows: [
                {'rowId': 1, 'kind': 'userInput', 'text': 'hi'},
              ],
              logEpoch: 'e1',
              seq: 1,
              firstRowId: 1,
              totalCount: 1,
              snapshot: {
                'title': 'bg',
                'control': {'phase': 'idle'},
                'backgroundWorks': [
                  {
                    'workId': 'w-parked',
                    'kind': 'subagent',
                    'title': '后台停驻代理',
                    'status': 'running',
                    'parked': true,
                    'cancellable': true,
                  },
                  {
                    'workId': 'w-parked-nocancel',
                    'kind': 'subagent',
                    'title': '不可取消停驻代理',
                    'status': 'running',
                    'parked': true,
                    'cancellable': false,
                  },
                  {
                    'workId': 'w-run',
                    'kind': 'bash',
                    'title': '活跃构建脚本',
                    'status': 'running',
                    'parked': false,
                    'cancellable': true,
                  },
                  {
                    'workId': 'w-legacy',
                    'kind': 'workflow',
                    'title': '旧桌面缺省字段任务',
                    'status': 'running',
                  },
                  {
                    'workId': 'w-pending',
                    'kind': 'subagent',
                    'title': '待投递代理',
                    'status': 'resultPending',
                    'parked': true,
                  },
                  {
                    'workId': 'w-failed',
                    'kind': 'bash',
                    'title': '已失败脚本',
                    'status': 'failed',
                    'parked': true,
                  },
                ],
              },
            ),
          );
        final cancelled = <String>[];

        await tester.pumpWidget(
          RepaintBoundary(
            key: realFontShotKey,
            child: MaterialApp(
              theme: reviewTheme(cfg.brightness),
              builder: (ctx, child) => MediaQuery(
                data: MediaQuery.of(ctx).copyWith(
                  textScaler: TextScaler.linear(cfg.scale),
                ),
                child: child!,
              ),
              home: BackgroundWorksPage(
                sessionId: 's-bg',
                state: state,
                onCancel: (_, wid) async => cancelled.add(wid),
                fetchBashOutput: (_, __) async => const {},
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.byKey(const ValueKey('background-work-parked-w-parked')), findsOneWidget);
        expect(find.byKey(const ValueKey('background-work-parked-w-parked-nocancel')), findsOneWidget);
        expect(find.byKey(const ValueKey('background-work-parked-w-run')), findsNothing);
        expect(find.byKey(const ValueKey('background-work-parked-w-legacy')), findsNothing);
        expect(find.byKey(const ValueKey('background-work-parked-w-pending')), findsNothing);
        expect(find.byKey(const ValueKey('background-work-parked-w-failed')), findsNothing);

        expect(find.byKey(const ValueKey('background-work-cancel-w-parked')), findsOneWidget);
        expect(find.byKey(const ValueKey('background-work-cancel-w-parked-nocancel')), findsNothing);

        expect(
          find.text(cfg.locale == 'en-US' ? 'Parked' : '停驻'),
          findsNWidgets(2),
        );

        await snapWithRealFonts(tester, cfg.name);

        if (cfg.name == 'pf9-bgworks-light') {
          await tester.tap(find.byKey(const ValueKey('background-work-cancel-w-parked')));
          await tester.pump();
          expect(cancelled, ['w-parked']);
        }
        if (cfg.locale == 'en-US') {
          expect(L10n.missingTranslations, isEmpty);
        }
        expect(tester.takeException(), isNull);
      }
    });
  });

  // ═══════════════════════════════════════════════════════════════════════════
  // 编辑重发可选保留或回退文件改动
  // ═══════════════════════════════════════════════════════════════════════════
  group('编辑重发文件改动选项', () {
    test('Transport 层：默认与 preserve 保持旧载荷不下发 workspaceMode，rewind 精确下发', () async {
      final bridge = _CaptureBridge();
      final conv = ConversationTransport(
        session: bridge,
        scope: const {'workspacePath': '/example-workspace'},
      );
      final sub = await conv.subscribe('s-cap');
      sub.state.applyFrame(
        const {
          'toSeq': 1,
          'payload': {
            'kind': 'snapshot',
            'snapshot': {
              'logEpoch': 'ep-cap',
              'revision': 5,
              'control': {'phase': 'completed'},
              'rows': {'firstRowId': 1, 'totalCount': 0, 'window': []},
            },
          },
        },
        onGap: () {},
      );

      final target = const {'rowId': 2, 'entityId': 'msg-1'};
      await conv.editUserQuery('s-cap', target, 'A');
      await conv.editUserQuery('s-cap', target, 'B', workspaceMode: 'preserve');
      await conv.editUserQuery('s-cap', target, 'C', workspaceMode: 'rewind');
      await conv.editUserQuery(
        's-cap',
        target,
        '/goal 新目标',
        replacementKind: 'sendGoalCommand',
      );

      expect(bridge.channel.sentCommands, hasLength(4));
      expect(bridge.channel.sentCommands[0]['payload'], {
        'target': target,
        'newText': 'A',
      }, reason: '默认不下发 workspaceMode');
      expect(bridge.channel.sentCommands[1]['payload'], {
        'target': target,
        'newText': 'B',
      }, reason: 'preserve 保持旧载荷不下发新字段');
      expect(bridge.channel.sentCommands[2]['payload'], {
        'target': target,
        'newText': 'C',
        'workspaceMode': 'rewind',
      }, reason: 'rewind 正确透传');
      expect(bridge.channel.sentCommands[3]['payload'], {
        'target': target,
        'newText': '/goal 新目标',
        'replacementKind': 'sendGoalCommand',
      }, reason: '显式 replacementKind 精确透传，不由 transport 猜类型');
      await sub.dispose();
    });

    test('canRewindFilesForUserRow：按 turnHeader/availability/editDisposition/运行态严格门控', () {
      const userRow = {
        'rowId': 2,
        'kind': 'userInput',
        'turnId': 't1',
        'entityId': 'u1',
        'actions': {'canEdit': true, 'editDisposition': 'rewind'},
      };
      const headerOk = {
        'rowId': 1,
        'kind': 'turnHeader',
        'turnId': 't1',
        'state': 'completedSuccess',
        'fileChanges': {'files': 1, 'state': 'active'},
        'actions': {'canRewindFiles': true},
      };
      const headerNo = {
        'rowId': 1,
        'kind': 'turnHeader',
        'turnId': 't1',
        'fileChanges': {'files': 1, 'state': 'active'},
      };
      const headerReverted = {
        'rowId': 1,
        'kind': 'turnHeader',
        'turnId': 't1',
        'fileChanges': {'files': 1, 'state': 'reverted'},
        'actions': {'canRewindFiles': true},
      };
      const headerRunning = {
        'rowId': 1,
        'kind': 'turnHeader',
        'turnId': 't1',
        'state': 'running',
        'fileChanges': {'files': 1, 'state': 'active'},
        'actions': {'canRewindFiles': true},
      };
      const headerZeroFiles = {
        'rowId': 1,
        'kind': 'turnHeader',
        'turnId': 't1',
        'fileChanges': {'files': 0, 'state': 'active'},
        'actions': {'canRewindFiles': true},
      };
      const headerNoFileChanges = {
        'rowId': 1,
        'kind': 'turnHeader',
        'turnId': 't1',
        'actions': {'canRewindFiles': true},
      };
      const assistantRow = {
        'rowId': 3,
        'kind': 'assistantText',
        'turnId': 't1',
        'entityId': 'a1',
      };
      const forkRow = {
        'rowId': 2,
        'kind': 'userInput',
        'turnId': 't1',
        'entityId': 'u1',
        'actions': {'canEdit': true, 'editDisposition': 'fork'},
      };
      const cannotEditRow = {
        'rowId': 2,
        'kind': 'userInput',
        'turnId': 't1',
        'entityId': 'u1',
        'actions': {'canEdit': false, 'editDisposition': 'rewind'},
      };
      // 回归：官方 4.1.2 仅发射 canEdit: true 或省略 canEdit（历史旧轮），省略时禁止回退
      const omittedCanEditRow = {
        'rowId': 2,
        'kind': 'userInput',
        'turnId': 't1',
        'entityId': 'u1',
        'actions': {'editDisposition': 'rewind'},
      };
      const noActionsRow = {
        'rowId': 2,
        'kind': 'userInput',
        'turnId': 't1',
        'entityId': 'u1',
      };
      expect(canRewindFilesForUserRow(userRow, [headerOk, userRow]), isTrue);
      expect(
        canRewindFilesForUserRow(omittedCanEditRow, [headerOk, omittedCanEditRow]),
        isFalse,
        reason: '未显式声明 canEdit: true 的旧轮绝不得允许文件回退',
      );
      expect(
        canRewindFilesForUserRow(noActionsRow, [headerOk, noActionsRow]),
        isFalse,
      );
      expect(
        canRewindFilesForUserRow(userRow, [headerOk, userRow], isRunning: true),
        isFalse,
      );
      expect(canRewindFilesForUserRow(userRow, [headerNo, userRow]), isFalse);
      expect(
        canRewindFilesForUserRow(userRow, [headerReverted, userRow]),
        isFalse,
      );
      expect(
        canRewindFilesForUserRow(userRow, [headerRunning, userRow]),
        isFalse,
      );
      expect(
        canRewindFilesForUserRow(userRow, [headerZeroFiles, userRow]),
        isFalse,
      );
      expect(
        canRewindFilesForUserRow(userRow, [headerNoFileChanges, userRow]),
        isFalse,
      );
      expect(
        canRewindFilesForUserRow(assistantRow, [headerOk, assistantRow]),
        isFalse,
      );
      expect(canRewindFilesForUserRow(forkRow, [headerOk, forkRow]), isFalse);
      expect(
        canRewindFilesForUserRow(cannotEditRow, [headerOk, cannotEditRow]),
        isFalse,
      );
      expect(
        canRewindFilesForUserRow(
          userRow,
          [headerOk, userRow],
          availability: const {
            'rewindFiles': {'allowed': false},
          },
        ),
        isFalse,
      );
    });

    test('buildEditRewindBlockedSummary：空 preview、非 Map 项、超 6 文件折叠与 DemoAppState 透传', () async {
      final empty = buildEditRewindBlockedSummary(null);
      expect(empty.countSummary, isEmpty);
      expect(empty.paths, isEmpty);
      expect(empty.moreCount, 0);

      final big = buildEditRewindBlockedSummary({
        'unsafeFiles': [
          {'path': 'a.dart'},
          'b.dart',
          123,
          null,
          {'path': 'c.dart'},
          {'path': 'd.dart'},
        ],
        'ignoredFiles': [
          {'path': 'e.dart'},
          {'path': 'f.dart'},
          {'path': 'g.dart'},
        ],
      });
      expect(big.paths, hasLength(6));
      expect(big.moreCount, 1);
      expect(editRewindBlockedReasonText('guard.unknownCode'), contains('无法安全回退'));

      final demo = DemoAppState();
      addTearDown(demo.dispose);
      final sub = await demo.ensureConversation('demo-completed');
      for (var i = 0; i < 20 && sub.state.logEpoch == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final res = await demo.editUserQuery(
        'demo-completed',
        const {'rowId': 2, 'entityId': 'u1'},
        'hello',
        workspaceMode: 'rewind',
      );
      expect(res, isA<Map>());
    });

    testWidgets('无能力位不显示回退开关；有能力位默认 preserve；开启 rewind 缺二次确认绝不下发', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(375, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // 1) 无 canRewindFiles：不展示回退开关
      final appNo = _Pf10App(_Pf10Sub(_pf10State(canRewindFiles: false)));
      await tester.pumpWidget(
        AppStateScope(
          app: appNo,
          child: MaterialApp(
            key: const ValueKey('app-pf10-no'),
            theme: buildAppTheme(),
            home: const ConversationPage(sessionId: 's-pf10', title: '编辑重发测试'),
          ),
        ),
      );
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await _openEditDialog(tester);
      expect(find.byKey(const ValueKey('edit-rewind-files-toggle')), findsNothing);
      await tester.tap(find.text('重发'));
      await tester.pumpAndSettle();
      expect(appNo.editCalls, hasLength(1));
      expect(appNo.editCalls.first.workspaceMode, isNull);

      // 2) 有 canRewindFiles：默认关=preserve；勾选后必须二次确认，取消则零发送
      final appYes = _Pf10App(_Pf10Sub(_pf10State(canRewindFiles: true)));
      await tester.pumpWidget(
        AppStateScope(
          app: appYes,
          child: MaterialApp(
            key: const ValueKey('app-pf10-yes'),
            theme: buildAppTheme(),
            home: const ConversationPage(sessionId: 's-pf10', title: '编辑重发测试'),
          ),
        ),
      );
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // 默认不勾选直接重发 → 无二次确认，走 preserve
      await _openEditDialog(tester);
      final cb = tester.widget<Checkbox>(
        find.descendant(
          of: find.byKey(const ValueKey('edit-rewind-files-toggle')),
          matching: find.byType(Checkbox),
        ),
      );
      expect(cb.value, isFalse, reason: '默认必须关闭（preserve）');
      expect(find.textContaining('默认关闭'), findsOneWidget);
      await tester.tap(find.text('重发'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('edit-rewind-confirm-dialog')), findsNothing);
      expect(appYes.editCalls, hasLength(1));
      expect(appYes.editCalls.first.workspaceMode, isNull);

      // 勾选回退 → 副标题切换为「已开启」；弹二次确认；点取消不得发送
      await _openEditDialog(tester);
      await tester.tap(find.byKey(const ValueKey('edit-rewind-files-toggle')));
      await tester.pumpAndSettle();
      expect(find.textContaining('已开启'), findsOneWidget);
      await tester.tap(find.text('重发'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('edit-rewind-confirm-dialog')),
        findsOneWidget,
      );
      expect(appYes.editCalls, hasLength(1), reason: '二次确认前绝不得提前发送 rewind');
      await tester.tap(find.byKey(const ValueKey('edit-rewind-confirm-cancel')));
      await tester.pumpAndSettle();
      expect(appYes.editCalls, hasLength(1), reason: '取消二次确认不得下发');
      // 取消只退掉本次回退确认：回到编辑框，文本保留、回退开关照旧可选。
      expect(find.byKey(const ValueKey('edit-rewind-confirm-dialog')), findsNothing);
      expect(find.text('重发'), findsOneWidget, reason: '编辑框应仍在场');
      expect(
        tester.widget<TextField>(find.byType(TextField).last).controller!.text,
        '修改配置文件',
        reason: '取消回退确认不得丢失编辑文本',
      );

      // 对抗审查发现 回归：二次确认期间会话进入 running，确认后拦截下发并提示
      await tester.tap(find.byKey(const ValueKey('edit-rewind-files-toggle')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('重发'));
      await tester.pumpAndSettle();
      appYes.sub.state.applyFrame(
        const {
          'fromSeq': 3,
          'toSeq': 4,
          'payload': {
            'kind': 'deltas',
            'deltas': [
              {
                'op': 'state.updated',
                'patch': {
                  'control': {'phase': 'running'},
                },
              },
            ],
          },
        },
        onGap: () {},
      );
      await tester.tap(find.byKey(const ValueKey('edit-rewind-confirm-ok')));
      await tester.pumpAndSettle();
      expect(appYes.editCalls, hasLength(1), reason: '运行态变化后绝不得发送 rewind');
      expect(find.text('会话状态已变化，无法回退文件改动'), findsOneWidget);

      // 回归：二次确认期间目标 userInput 行失去 canEdit 能力位（live row 变更），复核按实时行拦截
      final appLiveRow = _Pf10App(_Pf10Sub(_pf10State(canRewindFiles: true)));
      await tester.pumpWidget(
        AppStateScope(
          app: appLiveRow,
          child: MaterialApp(
            key: const ValueKey('app-pf10-liverow'),
            theme: buildAppTheme(),
            home: const ConversationPage(sessionId: 's-pf10', title: '实时行复核'),
          ),
        ),
      );
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await _openEditDialog(tester);
      await tester.tap(find.byKey(const ValueKey('edit-rewind-files-toggle')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('重发'));
      await tester.pumpAndSettle();
      appLiveRow.sub.state.applyFrame(
        const {
          'fromSeq': 3,
          'toSeq': 4,
          'payload': {
            'kind': 'deltas',
            'deltas': [
              {
                'op': 'row.upserted',
                'row': {
                  'rowId': 2,
                  'kind': 'userInput',
                  'turnId': 't1',
                  'entityId': 'msg-1',
                  'text': '修改配置文件',
                  'createdAt': 1700000000001,
                  'actions': {'editDisposition': 'fork'},
                },
              },
            ],
          },
        },
        onGap: () {},
      );
      await tester.tap(find.byKey(const ValueKey('edit-rewind-confirm-ok')));
      await tester.pumpAndSettle();
      expect(appLiveRow.editCalls, isEmpty, reason: '实时 userInput 失去编辑回退能力后绝不得发送');
      expect(find.text('会话状态已变化，无法回退文件改动'), findsOneWidget);
    });

    testWidgets('编辑重发 replacementKind：普通文本、压缩与 Goal 两种场景', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(375, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final app = _Pf10App(_Pf10Sub(_pf10State(canRewindFiles: false)));
      await tester.pumpWidget(
        AppStateScope(
          app: app,
          child: MaterialApp(
            theme: buildAppTheme(),
            home: const ConversationPage(sessionId: 's-pf10', title: '编辑重发'),
          ),
        ),
      );
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      Future<void> replaceAndSend(String text) async {
        // 被本地 Goal 规则拦下时编辑器保持打开、保留草稿（官方 blocked
        // 语义）：直接在原编辑器里改，不再从消息气泡重新长按。
        if (find.text('重发').evaluate().isEmpty) {
          await _openEditDialog(tester);
        }
        final field = find.byType(TextField).last;
        await tester.enterText(field, text);
        await tester.pumpAndSettle();
        await tester.tap(find.text('重发'));
        // 等编辑框退出与下一条用户消息重排完成，再发起下一次长按；
        // 不能用过度 pumpAndSettle 抢在弹层退出动画中找菜单。
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await replaceAndSend('请重新检查这个实现');
      expect(app.editCalls, hasLength(1));
      expect(app.editCalls.last.replacementKind, 'sendText');

      await replaceAndSend('/compact');
      expect(app.editCalls, hasLength(2));
      expect(app.editCalls.last.replacementKind, 'compact');

      // 原消息是普通文本，但编辑后的新文本是 Goal：按新文本成为新目标，
      // 不再走「原消息不是 Goal 就当文本」的旧客户端分支。
      await replaceAndSend('/goal 修复登录问题');
      expect(app.editCalls, hasLength(3));
      expect(app.editCalls.last.replacementKind, 'sendGoalCommand');
      expect(app.editCalls.last.newText, '/goal 修复登录问题');

      // Goal 场景二：pause/clear/show 不允许在这里偷换成新目标或执行。
      await replaceAndSend('/goal pause');
      expect(app.editCalls, hasLength(3), reason: '不支持的 Goal 命令不得下发');
      expect(find.textContaining('此处不支持该 Goal 命令'), findsOneWidget);

      await replaceAndSend('/goal resume');
      expect(app.editCalls, hasLength(4));
      expect(app.editCalls.last.replacementKind, 'resumeGoal');

      await replaceAndSend('/goal');
      expect(app.editCalls, hasLength(4), reason: '空目标不得下发');
      expect(find.text('请在 /goal 后输入目标内容。'), findsOneWidget);
    });

    testWidgets('原消息有附件或引用：编辑成命令也按 sendText，与服务端重算一致', (
      tester,
    ) async {
      for (final withQuotes in [false, true]) {
        tester.view.physicalSize = const Size(375, 806);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        final app = _Pf10App(
          _Pf10Sub(
            _pf10State(
              canRewindFiles: false,
              attachments: withQuotes
                  ? const []
                  : const [
                      {
                        'fileName': 'notes.md',
                        'mime': 'text/markdown',
                        'bytes': 12,
                        'ref': 'att-original',
                      },
                    ],
              conversationQuotes: withQuotes
                  ? const [
                      {'text': '被引用的原话'},
                    ]
                  : const [],
            ),
          ),
        );
        await tester.pumpWidget(
          AppStateScope(
            app: app,
            child: MaterialApp(
              key: ValueKey('edit-original-quotes-$withQuotes'),
              theme: buildAppTheme(),
              home: const ConversationPage(
                sessionId: 's-pf10',
                title: '带附件或引用的编辑',
              ),
            ),
          ),
        );
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await _openEditDialog(tester);
        await tester.enterText(
          find.byType(TextField).last,
          withQuotes ? '/goal 新目标' : '/compact',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('重发'));
        await tester.pumpAndSettle();

        expect(app.editCalls, hasLength(1));
        expect(
          app.editCalls.single.replacementKind,
          'sendText',
          reason: withQuotes
              ? '原 conversationQuotes 参与重算，不能声明 sendGoalCommand'
              : '原附件参与重算，不能声明 compact（服务端会 proto.invalidPayload）',
        );
      }
    });

    testWidgets('英文模式 editUserQuery 抛错正确译为 Edit failed: 且零缺译', (
      tester,
    ) async {
      L10n.resetForTest();
      L10n.setTestLocale('en-US');
      L10n.collectMissing = true;
      addTearDown(L10n.resetForTest);
      tester.view.physicalSize = const Size(375, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final app = _Pf10App(_Pf10Sub(_pf10State(canRewindFiles: false)));
      app.editHandler = (_, _, _, _, _) => throw StateError('network drop');
      await tester.pumpWidget(
        AppStateScope(
          app: app,
          child: MaterialApp(
            theme: buildAppTheme(),
            home: const ConversationPage(sessionId: 's-pf10', title: 'Edit Error'),
          ),
        ),
      );
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final bubbleRect = tester.getRect(find.byType(UserBubble));
      await tester.longPressAt(Offset(bubbleRect.right - 4, bubbleRect.top + 4));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit & resend'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resend'));
      await tester.pumpAndSettle();

      expect(find.text('Edit failed: network drop'), findsOneWidget);
      expect(L10n.missingTranslations, isEmpty);
    });

    testWidgets('unsafe / ignored 两类 blocked 展示人话原因、不自动重试 rewind、可改选保留文件重发 + 英文 + 真字体采集', (
      tester,
    ) async {
      for (final scenario in const [
        (
          reasonCode: 'guard.workspaceRewindUnsafeFiles',
          expectZh: '外部修改',
          previewKey: 'unsafeFiles',
          path: 'lib/app.dart',
          locale: 'zh-CN',
          shotEdit: 'pf10-edit-dialog-light',
          shotBlocked: 'pf10-blocked-unsafe-light',
          brightness: Brightness.light,
        ),
        (
          reasonCode: 'guard.workspaceRewindIgnoredFiles',
          expectZh: '已忽略范围',
          previewKey: 'ignoredFiles',
          path: 'scripts/build.sh',
          locale: 'zh-CN',
          shotEdit: 'pf10-edit-dialog-dark',
          shotBlocked: 'pf10-blocked-ignored-dark',
          brightness: Brightness.dark,
        ),
        (
          reasonCode: 'guard.workspaceRewindUnsafeFiles',
          expectZh: 'modified externally',
          previewKey: 'unsafeFiles',
          path: 'lib/config.dart',
          locale: 'en-US',
          shotEdit: 'pf10-edit-dialog-en',
          shotBlocked: 'pf10-blocked-unsafe-en',
          brightness: Brightness.light,
        ),
      ]) {
        L10n.resetForTest();
        L10n.setTestLocale(scenario.locale);
        L10n.collectMissing = scenario.locale == 'en-US';
        tester.view.physicalSize = const Size(375, 806);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        addTearDown(L10n.resetForTest);

        final app = _Pf10App(_Pf10Sub(_pf10State(canRewindFiles: true)));
        app.editHandler = (sid, target, text, mode, replacementKind) {
          if (mode == 'rewind') {
            return {
              'status': 'accepted',
              'result': {
                'type': 'editUserQuery',
                'disposition': 'blocked',
                'sessionId': sid,
                'reasonCode': scenario.reasonCode,
                'preview': {
                  'canApply': false,
                  'safeFiles': const [],
                  'unsafeFiles': scenario.previewKey == 'unsafeFiles'
                      ? [
                          {'path': scenario.path},
                        ]
                      : const [],
                  'ignoredFiles': scenario.previewKey == 'ignoredFiles'
                      ? [
                          {'path': scenario.path},
                        ]
                      : const [],
                },
              },
            };
          }
          return {
            'status': 'accepted',
            'result': {
              'type': 'editUserQuery',
              'disposition': 'rewind',
              'sessionId': sid,
              'replacementKind': 'sendText',
            },
          };
        };

        await tester.pumpWidget(
          RepaintBoundary(
            key: realFontShotKey,
            child: AppStateScope(
              app: app,
              child: MaterialApp(
                key: ValueKey('app-${scenario.shotEdit}'),
                theme: reviewTheme(scenario.brightness),
                home: const ConversationPage(
                  sessionId: 's-pf10',
                  title: '编辑重发测试',
                ),
              ),
            ),
          ),
        );
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }

        final bubbleRect = tester.getRect(find.byType(UserBubble));
        await tester.longPressAt(
          Offset(bubbleRect.right - 4, bubbleRect.top + 4),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.text(scenario.locale == 'en-US' ? 'Edit & resend' : '编辑并重发'),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('edit-rewind-files-toggle')));
        await tester.pumpAndSettle();
        await snapWithRealFonts(tester, scenario.shotEdit);

        await tester.tap(
          find.text(scenario.locale == 'en-US' ? 'Resend' : '重发'),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('edit-rewind-confirm-ok')));
        await tester.pumpAndSettle();

        // blocked 弹窗出现，绝不自动重试 rewind
        expect(app.editCalls, hasLength(1));
        expect(app.editCalls.first.workspaceMode, 'rewind');
        expect(
          find.byKey(const ValueKey('edit-rewind-blocked-dialog')),
          findsOneWidget,
        );
        expect(find.textContaining(scenario.expectZh), findsOneWidget);
        expect(find.text(scenario.path), findsOneWidget);
        await snapWithRealFonts(tester, scenario.shotBlocked);

        // 用户选择「保留文件并重发」→ 以默认 preserve（null）重发
        await tester.tap(
          find.byKey(const ValueKey('edit-rewind-blocked-preserve')),
        );
        await tester.pumpAndSettle();
        expect(app.editCalls, hasLength(2));
        expect(app.editCalls.last.workspaceMode, isNull);
        if (scenario.locale == 'en-US') {
          expect(L10n.missingTranslations, isEmpty);
        }
        expect(tester.takeException(), isNull);
      }
    });
  });
}
