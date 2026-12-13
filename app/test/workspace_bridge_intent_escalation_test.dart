import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/state/conversation_registry.dart';
import 'package:zpocket/state/task_catalog.dart';
import 'package:zpocket/state/workspace_controller.dart';
import 'package:zpocket/transport/channel_client.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/relay_client.dart';
import 'package:zpocket/transport/relay_v2.dart';
import 'package:zpocket/transport/rpc_frame_transport.dart';
import 'package:zpocket/transport/z_transport.dart';

/// 工作区按路径打开被桌面拒绝后的处置（真机「打开窗口载入
/// 又变慢/切换像重新读取」）。
///
/// 背景：桌面 `workspace-bridge-open` 不带 project/task 意图时，只在当前
/// 窗口的「可用工作区」里按 workspaceKey 找（官方 webRemoteControlManager.ts
/// buildWorkspaceBridge），找不到回「目标工作区不在当前桌面窗口中」。
/// 桌面 4.1.2 起标签页开着但不是当前激活页时同样被拒（电脑端日志实证：
/// 升级当日 241 次、持续近 3 小时）。手机旧实现把它当瞬时故障——2s 后重发
/// 同一条请求，再进 3s×10→30s 重驱动，永远打不开也不说原因。
///
/// 红=旧实现：①目录里明明知道该目录属于哪个项目也不带意图重开；②人话
/// 提示缺席（只有通用「桌面端拒绝了打开请求」）；③确定性拒绝照样重发。

/// 桌面 buildWorkspaceBridge 的拒绝原文（4.0.0 源码与 4.1.2 安装包一致）。
const _desktopRejected =
    'workspace-bridge-error: Bad state: 目标工作区不在当前桌面窗口中，无法创建 Web 远程控制 bridge。';

class _StubChannels implements ChannelClient {
  @override
  Future<dynamic> call(
    String channel,
    String method,
    List<Object?> args, {
    Duration timeout = const Duration(seconds: 30),
  }) async => const <Object?>[];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSiSub implements SessionsIndexSubscription {
  @override
  final SessionsIndexState state = SessionsIndexState();
  @override
  bool get isDisposed => false;
  @override
  String? get subscriptionId => 'si-fake';
  @override
  String get topic => 'sessions-index/fake';
  @override
  Future<void> dispose() async {}
}

class _FakeTiSub implements TasksIndexSubscription {
  @override
  final TasksIndexState state = TasksIndexState();
  @override
  void Function(List<String> removedTaskIds)? onRowsRemoved;
  @override
  bool get isDisposed => false;
  @override
  String? get subscriptionId => 'ti-fake';
  @override
  String get topic => 'controller/tasks-index';
  @override
  Future<void> dispose() async {}
}

class _FakeConv implements ConversationTransport {
  @override
  Future<SessionsIndexSubscription> subscribeSessionsIndex({
    int maxAttempts = 3,
  }) async => _FakeSiSub();
  @override
  SessionsIndexSubscription dormantSessionsIndex() => _FakeSiSub();
  @override
  Future<TasksIndexSubscription> subscribeTasksIndex({
    int maxAttempts = 2,
  }) async => _FakeTiSub();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubBridge implements BridgeSession {
  _StubBridge([this.payload = const {}]);
  final Map<String, dynamic> payload;
  final _StubChannels channelsImpl = _StubChannels();
  @override
  final ValueNotifier<String?> degraded = ValueNotifier(null);
  @override
  final ValueNotifier<int> recovered = ValueNotifier(0);
  @override
  ChannelClient get channels => channelsImpl;
  @override
  Map<String, dynamic> get bridge => payload;
  @override
  Map<String, dynamic>? get projectIntent => null;
  @override
  Map<String, dynamic>? get taskIntent => null;
  @override
  RpcFrameTransport get transport => throw UnimplementedError();
  @override
  String? get workspaceKey => 'ws-stub';
  @override
  String? get initialTaskId => null;
  @override
  ConversationTransport conversation(
    Map<String, dynamic> scope, {
    void Function(String line)? onLog,
  }) => _FakeConv();
  @override
  Future<void> waitHealthy({Duration timeout = const Duration(seconds: 45)}) async {}
  @override
  void dispose() {}
}

/// 已配对的假中继：让控制器的「原意图重驱动」具备调度条件（真实中继在
/// 离线夹具里永远不 paired，重驱动从不排程）。
class _PairedRelay implements RelayConnection {
  final _state = ValueNotifier<RelayState>(RelayState.paired);

  @override
  ValueListenable<RelayState> get stateListenable => _state;
  @override
  RelayState get state => _state.value;
  @override
  Stream<Map<String, dynamic>> get payloads => const Stream.empty();
  @override
  Stream<RelayFailure> get failures => const Stream.empty();

  // 控制器只读 state/stateListenable；其余成员不实现（被调到即抛）。
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 开桥全脚本化：记录每次请求的 workspaceKey 与 project 意图。
class _ScriptedClient extends CompanionClient {
  // 具名父构造（.v2）不能用 super 参数转发——与既有测试夹具同款写法。
  // ignore: use_super_parameters
  _ScriptedClient.v2({
    required RelayV2Config config,
    required Future<String?> Function() jwtProvider,
  }) : super.v2(config: config, jwtProvider: jwtProvider);

  /// 置为非 null 时顶替真实中继（只读 state/stateListenable 的场景）。
  RelayConnection? relayOverride;

  @override
  RelayConnection get relay => relayOverride ?? super.relay;

  final openCalls = <({String key, Map<String, dynamic>? project})>[];
  Future<BridgeSession> Function(String key, Map<String, dynamic>? project)?
  openImpl;

  @override
  Future<Map<String, dynamic>> bootstrap() async => const {};

  @override
  Future<dynamic> listWorkspaces() async => const {};

  @override
  Future<BridgeSession> openBridge(
    String workspaceKey, {
    String? taskId,
    String? taskHostId,
    Map<String, dynamic>? project,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    openCalls.add((key: workspaceKey, project: project));
    final impl = openImpl;
    if (impl == null) throw StateError('openBridge not scripted');
    return impl(workspaceKey, project);
  }
}

_ScriptedClient _offlineClient({bool paired = false}) {
  final client = _ScriptedClient.v2(
    config: RelayV2Config(
      endpointOrigin: Uri.parse('http://127.0.0.1:1'),
      deviceSid: 'sid-x',
    ),
    jwtProvider: () async => null,
  );
  if (paired) client.relayOverride = _PairedRelay();
  return client;
}

class _Harness {
  _Harness(this.client) {
    final p = AccountV2Profile(
      deviceSid: 'sid-w',
      label: '测试桌面',
      addedAt: DateTime.now(),
    );
    registry = ConversationRegistry(
      cache: null,
      deviceSid: () => p.deviceSid,
      transportProvider: () => controller.conversation,
      siDormantProvider: () => controller.siDormant,
      retrySessionsIndex: () => controller.retrySessionsIndex(),
      disposedProvider: () => disposed,
      onLog: (_) {},
    );
    catalog = TaskCatalog(
      bridgeProvider: () => controller.bridge,
      conversationProvider: () => controller.conversation,
      activeWorkspaceProvider: () => controller.activeWorkspace,
      workspacesProvider: () => controller.workspaces,
      disposedProvider: () => disposed,
      onLog: (_) {},
      onNotify: () {},
      onCacheWrite: () {},
      onTaskListChanged: () {},
      onTaskListRebuilt: (_) {},
    );
    controller = WorkspaceController(
      conversationRegistry: registry,
      taskCatalog: catalog,
      clientProvider: () => client,
      disposedProvider: () => disposed,
      profileProvider: () => p,
      profileSetter: (value) {},
      persistProfile: (value) async {},
      onLog: (_) {},
      onNotify: () {},
      onCacheWrite: () {},
      cancelDeviceCacheWrite: () {},
      flushDeviceCache: ({awaitWrites = true}) async {},
      onBootstrapStarted: () {},
      ensureWorkspaceListSubscription: (_) {},
    );
  }

  final _ScriptedClient client;
  late final ConversationRegistry registry;
  late final TaskCatalog catalog;
  late final WorkspaceController controller;
  bool disposed = false;

  Future<void> dispose() async {
    controller.cancelRedrive();
    await controller.close();
    disposed = true;
  }
}

/// 项目夹具：roots 精确路径 = 工作区键（官方 readTree 行形状）。
Map<String, dynamic> _project(String id, String root) => {
  'id': id,
  'name': '示例项目 $id',
  'hostId': 'local',
  'roots': [
    {'rootPath': root, 'isPrimary': true},
  ],
};

void main() {
  group('工作区按路径打开被桌面拒绝（目标工作区不在当前桌面窗口中）', () {
    test('该目录属于已知项目 → 不重发，立即改带项目意图打开并完成开栈', () async {
      const root = r'G:\demo\app';
      final h = _Harness(_offlineClient());
      h.catalog.projects = [_project('p1', root)];
      h.client.openImpl = (key, project) async {
        if (project == null) throw StateError(_desktopRejected);
        // 官方 ready 桥载荷：真实工作区随桥返回。
        return _StubBridge({
          'workspacePath': root,
          'workspaceKey': root,
          'kind': 'local',
        });
      };

      await h.controller.switchWorkspace(const {
        'workspacePath': root,
        'kind': 'local',
      });

      expect(h.controller.bridge, isNotNull, reason: '带意图重开后应完成开栈');
      expect(h.controller.workspaceError, isNull);
      expect(h.controller.workspaceOpening, isFalse);
      expect(
        h.client.openCalls.map((c) => c.key).toList(),
        [root, root],
        reason: '第一次按路径，被拒后一次带意图（请求键=项目主根占位）；'
            '修复前：同一条按路径请求重发两次后直接失败',
      );
      expect(
        h.client.openCalls.last.project,
        {'projectId': 'p1', 'hostId': 'local'},
        reason: '重开携带官方 project intent（桌面现场导航到该项目）',
      );
      // 真实工作区以 ready 桥载荷重建（带项目名），后续等待目标键的页面
      // 才对得上。
      expect(h.controller.activeWorkspace?['workspacePath'], root);
      expect(h.controller.activeWorkspace?['label'], '示例项目 p1');
      await h.dispose();
    });

    test('升级后桥载荷缺路径：保留原请求键，不因载荷形状回退成失败', () async {
      const root = r'G:\demo\app';
      final h = _Harness(_offlineClient());
      h.catalog.projects = [_project('p1', root)];
      h.client.openImpl = (key, project) async {
        if (project == null) throw StateError(_desktopRejected);
        return _StubBridge(); // 空载荷
      };

      await h.controller.switchWorkspace(const {
        'workspacePath': root,
        'kind': 'local',
      });

      expect(h.controller.bridge, isNotNull);
      expect(h.controller.workspaceError, isNull);
      expect(h.controller.activeWorkspace?['workspacePath'], root);
      await h.dispose();
    });

    test('键不是项目主根（子目录/工作树标签页）→ 不升级：升级会开到别的目录', () async {
      const root = r'G:\demo\app';
      const subdir = r'G:\demo\app\.worktrees\feat';
      final h = _Harness(_offlineClient());
      h.catalog.projects = [_project('p1', root)];
      h.client.openImpl = (key, project) async =>
          throw StateError(_desktopRejected);

      await h.controller.switchWorkspace(const {
        'workspacePath': subdir,
        'kind': 'local',
      });

      expect(
        h.client.openCalls.where((c) => c.project != null),
        isEmpty,
        reason: '带 project intent 会让桌面导航到项目主工作区，与请求的'
            '子目录键不一致——页面等待的目标键永远对不上',
      );
      expect(h.controller.workspaceError, workspaceGoneDegradedMessage);
      await h.dispose();
    });

    test('无项目可升级 → 人话提示原因，且不重发同一条请求', () async {
      const root = r'C:\demo\.zcode\workspace\default';
      final h = _Harness(_offlineClient());
      h.client.openImpl = (key, project) async =>
          throw StateError(_desktopRejected);

      await h.controller.switchWorkspace(const {
        'workspacePath': root,
        'kind': 'local',
      });
      expect(h.controller.bridge, isNull);
      expect(
        h.controller.workspaceError,
        contains('电脑端窗口里没有打开这个工作区'),
        reason: '修复前：只有通用「桌面端拒绝了打开请求，请稍后重试」，'
            '用户不知道要去电脑上点开那个工作区',
      );
      expect(h.controller.workspaceOpening, isFalse);

      // 旧实现在这里等 2s 重发同一条请求；确定性拒绝重发不会变好。
      await Future<void>.delayed(const Duration(milliseconds: 2600));
      expect(
        h.client.openCalls.length,
        1,
        reason: '修复前：2s 后重发同一条按路径请求（随后进 3s 快档连打）',
      );
      await h.dispose();
    });

    test('升不了级的确定性拒绝：下一次重驱动直接排 30s 慢档', () async {
      const root = r'C:\demo\.zcode\workspace\default';
      final h = _Harness(_offlineClient(paired: true));
      h.client.openImpl = (key, project) async =>
          throw StateError(_desktopRejected);
      h.controller.debugRedriveDelays = <Duration>[];
      addTearDown(() {
        h.controller.cancelRedrive();
        h.controller.debugRedriveDelays = null;
      });

      await h.controller.switchWorkspace(const {
        'workspacePath': root,
        'kind': 'local',
      });

      expect(h.controller.workspaceError, workspaceGoneDegradedMessage);
      // 失败收尾同步排程下一次重驱动。修复前：首次零延迟立即重打，随后
      // 3s×10——电脑端日志里同一分钟 25 次同一条请求被拒就是这个节奏。
      expect(
        h.controller.debugRedriveDelays,
        [const Duration(seconds: 30)],
        reason: '修复前：[0s]（立即重打）→ 之后 3s 快档连打十次',
      );
      await h.dispose();
    });

    test('其他失败维持原语义：等 2s 重发一次后成功（防修过头）', () async {
      const root = r'G:\demo\app';
      final h = _Harness(_offlineClient());
      var calls = 0;
      h.client.openImpl = (key, project) async {
        calls++;
        if (calls == 1) throw TimeoutException('relay hiccup');
        return _StubBridge();
      };

      await h.controller.switchWorkspace(const {
        'workspacePath': root,
        'kind': 'local',
      });

      expect(calls, 2, reason: '瞬时失败照旧 2s 后重发');
      expect(h.controller.bridge, isNotNull);
      expect(h.controller.workspaceError, isNull);
      await h.dispose();
    });
  });
}
