import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/state/account_store.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/cache_policy.dart';
import 'package:zpocket/state/computer_stack.dart';
import 'package:zpocket/state/local_cache.dart';
import 'package:zpocket/state/profile_store.dart';
import 'package:zpocket/state/ui_prefs.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/z_transport.dart';
import 'package:zpocket/ui/account_wiring_model.dart';
import 'package:zpocket/ui/account_wiring_view.dart';
import 'package:zpocket/ui/conversation_page.dart';
import 'package:zpocket/ui/settings_conversation_page.dart';
import 'package:zpocket/ui/task_center_page.dart';

class _MemStorage extends FlutterSecureStorage {
  final Map<String, String> _data = {};

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _data.remove(key);
    } else {
      _data[key] = value;
    }
  }

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _data[key];

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _data.remove(key);
}

class _MemCacheStore extends LocalCacheStore {
  _MemCacheStore() : super(Directory('home-multi-mem-cache-stub'));

  final Map<String, DeviceCacheEntry> _devices = {};

  @override
  Future<DeviceCacheEntry?> readDevice(String deviceSid) async =>
      _devices[deviceSid];

  @override
  Future<bool> writeDevice(DeviceCacheEntry entry) async {
    _devices[entry.deviceSid] = entry;
    return true;
  }

  @override
  Future<void> removeDevice(String deviceSid) async {
    _devices.remove(deviceSid);
  }

  @override
  Future<void> close() async {}
}

class _FakeBridge implements BridgeSession {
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
  Map<String, dynamic> get bridge => const {'workspacePath': '/ws/default'};
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeComputerStack extends ComputerStack {
  _FakeComputerStack({
    required AccountV2Profile profile,
    required LinkPhase stackPhase,
    required this.stackWorkspaces,
    required this.stackProjects,
    required this.stackProjectTasks,
    required this.stackWorkspaceTasks,
    BridgeSession? stackBridge,
  }) : _stackPhase = stackPhase,
       _stackBridge = stackBridge,
       super(profile: profile, onLog: (_) {}, onFailure: (_, _) {});

  final LinkPhase _stackPhase;
  final BridgeSession? _stackBridge;
  final List<Map<String, dynamic>> stackWorkspaces;
  final List<Map<String, dynamic>> stackProjects;
  final List<Map<String, dynamic>> stackProjectTasks;
  final List<Map<String, dynamic>> stackWorkspaceTasks;

  @override
  LinkPhase computeStatus() => _stackPhase;
  @override
  bool get suspended => _stackPhase != LinkPhase.online;
  @override
  BridgeSession? get bridge => _stackBridge;
  @override
  List<Map<String, dynamic>> get workspaces => stackWorkspaces;
  @override
  List<Map<String, dynamic>> get projects => stackProjects;
  @override
  List<Map<String, dynamic>> get projectTasks => stackProjectTasks;
  @override
  List<Map<String, dynamic>> get workspaceTasks => stackWorkspaceTasks;
  @override
  String get readTreeStatus => 'ready';
  @override
  Map<String, dynamic>? get activeWorkspace =>
      stackWorkspaces.isNotEmpty ? stackWorkspaces.first : null;
  @override
  List<Map<String, dynamic>> sidebarEntries() => stackProjects;
}

class _MultiHomeApp extends AppState {
  _MultiHomeApp({
    required UiPrefs prefs,
    required ProfileStore profileStore,
    required AccountStore accountStore,
    required LocalCacheStore cacheStore,
  }) : super(
         uiPrefs: prefs,
         store: profileStore,
         accountStore: accountStore,
         cacheStore: cacheStore,
       );

  final Map<String, _FakeComputerStack> fakeStacks = {};
  final List<String> activatedSids = [];
  final List<String> openedTaskIds = [];
  final List<String> renamedTasks = [];
  final List<(String sid, String? projectId)> createdTargets = [];
  AccountV2Profile? _active;
  List<DeviceProfile> _profiles = [];

  @override
  List<DeviceProfile> get profiles => _profiles;
  @override
  DeviceProfile? get activeProfile => _active;
  @override
  LinkPhase get phase =>
      _active == null ? LinkPhase.offline : statusOf(_active!);
  @override
  LinkPhase statusOf(DeviceProfile p) =>
      fakeStacks[p.deviceSid]?.computeStatus() ?? LinkPhase.offline;

  _FakeComputerStack? get _cur =>
      _active == null ? null : fakeStacks[_active!.deviceSid];

  @override
  BridgeSession? get bridge => _cur?.bridge;
  @override
  Map<String, dynamic>? get activeWorkspace => _cur?.activeWorkspace;
  @override
  List<Map<String, dynamic>> get workspaces => _cur?.workspaces ?? const [];
  @override
  List<Map<String, dynamic>> get projects => _cur?.projects ?? const [];
  @override
  List<Map<String, dynamic>> get projectTasks =>
      _cur?.projectTasks ?? const [];
  @override
  List<Map<String, dynamic>> get workspaceTasks =>
      _cur?.workspaceTasks ?? const [];
  @override
  String get readTreeStatus => _cur?.readTreeStatus ?? 'ready';
  @override
  List<Map<String, dynamic>> get sidebarProjects =>
      _cur?.sidebarEntries() ?? const [];

  @override
  ComputerStack? stackOf(String deviceSid) => fakeStacks[deviceSid];

  @override
  Set<String> get homeLiveActiveComputerSids {
    final activeSid = _active?.deviceSid;
    if (activeSid == null) return const {};
    if (!uiPrefs.showOtherComputers) return {activeSid};
    return {
      activeSid,
      for (final p in _profiles)
        if (fakeStacks[p.deviceSid]?.computeStatus() == LinkPhase.online)
          p.deviceSid,
    };
  }

  @override
  List<DeviceProfile> get homeLiveOnlineProfiles => [
    for (final sid in homeLiveActiveComputerSids)
      ..._profiles.where((p) => p.deviceSid == sid),
  ];

  @override
  List<ComputerStack> get homeLiveStacks => [
    if (_active != null && fakeStacks[_active!.deviceSid] != null)
      fakeStacks[_active!.deviceSid]!,
    for (final sid in homeLiveActiveComputerSids)
      if (sid != _active?.deviceSid && fakeStacks[sid] != null)
        fakeStacks[sid]!,
  ];

  @override
  List<Map<String, dynamic>> sidebarProjectsFor(String deviceSid) =>
      fakeStacks[deviceSid]?.sidebarEntries() ?? const [];

  @override
  Future<DesktopOverview> desktopOverview({bool force = false}) async =>
      DesktopOverview(
        bySid: const {
          'sid-mac': DesktopTarget(
            kind: DesktopTargetKind.onlineBound,
            accountIds: ['user-1'],
          ),
          'sid-win': DesktopTarget(
            kind: DesktopTargetKind.onlineBound,
            accountIds: ['user-1'],
          ),
          'sid-off': DesktopTarget(
            kind: DesktopTargetKind.offline,
            accountIds: [],
          ),
        },
        complete: true,
        at: DateTime(2026),
      );

  @override
  Future<void> activate(DeviceProfile profile) async {
    activatedSids.add(profile.deviceSid);
    _active = profile as AccountV2Profile;
    notifyListeners();
  }

  @override
  Future<void> switchToTask(
    Map<String, dynamic> task, {
    String? label,
    bool keepHomePreview = false,
  }) async {
    openedTaskIds.add('${task['taskId'] ?? ''}');
    notifyListeners();
  }

  @override
  Future<dynamic> renameTask(String taskId, String title) async {
    renamedTasks.add('${_active?.deviceSid}:$taskId=$title');
    return true;
  }

  @override
  Future<void> switchToProject(
    Map<String, dynamic> project, {
    bool keepHomePreview = false,
  }) async {
    createdTargets.add((_active?.deviceSid ?? '', '${project['id']}'));
  }

  final List<String> archivedTaskOps = [];
  @override
  Future<dynamic> archiveTask(String taskId) async {
    archivedTaskOps.add('${_active?.deviceSid}:$taskId');
    return true;
  }

  Future<void> seedFixture() async {
    await accountStore.save(
      jwt: 'jwt-1',
      provider: 'bigmodel',
      identity: 'user-1',
    );
    final mac = AccountV2Profile(
      deviceSid: 'sid-mac',
      deviceMid: 'mid-mac',
      accountId: 'user-1',
      label: 'MacStudio',
      addedAt: DateTime(2026, 1, 1),
    );
    final win = AccountV2Profile(
      deviceSid: 'sid-win',
      deviceMid: 'mid-win',
      accountId: 'user-1',
      label: 'OfficeWin',
      addedAt: DateTime(2026, 1, 2),
    );
    final off = AccountV2Profile(
      deviceSid: 'sid-off',
      deviceMid: 'mid-off',
      accountId: 'user-1',
      label: 'DormPC',
      addedAt: DateTime(2026, 1, 3),
    );
    await store.upsertProfile(mac);
    await store.upsertProfile(win);
    await store.upsertProfile(off);
    _profiles = [mac, win, off];
    _active = mac;

    final macBridge = _FakeBridge();
    final winBridge = _FakeBridge();
    fakeStacks['sid-mac'] = _FakeComputerStack(
      profile: mac,
      stackPhase: LinkPhase.online,
      stackBridge: macBridge,
      stackWorkspaces: const [
        {'workspacePath': '/ws/mac/DemoApp', 'label': 'DemoApp'},
      ],
      stackProjects: const [
        {
          'id': 'p-1',
          'name': 'DemoApp',
          'roots': [
            {'rootPath': '/ws/mac/DemoApp', 'isPrimary': true},
          ],
        },
      ],
      stackProjectTasks: const [
        {
          'taskId': 't-mac',
          'projectId': 'p-1',
          'workspacePath': '/ws/mac/DemoApp',
        },
      ],
      stackWorkspaceTasks: const [
        {
          'taskId': 't-mac',
          'title': '主电脑首页优化',
          'projectId': 'p-1',
          'workspacePath': '/ws/mac/DemoApp',
          'updatedAt': 2000,
          'displayStatus': 'completed',
        },
      ],
    );
    fakeStacks['sid-win'] = _FakeComputerStack(
      profile: win,
      stackPhase: LinkPhase.online,
      stackBridge: winBridge,
      stackWorkspaces: const [
        {'workspacePath': r'D:\work\DemoApp', 'label': 'DemoApp'},
      ],
      stackProjects: const [
        {
          'id': 'p-1',
          'name': 'DemoApp',
          'roots': [
            {'rootPath': r'D:\work\DemoApp', 'isPrimary': true},
          ],
        },
      ],
      stackProjectTasks: const [
        {
          'taskId': 't-win',
          'projectId': 'p-1',
          'workspacePath': r'D:\work\DemoApp',
        },
      ],
      stackWorkspaceTasks: const [
        {
          'taskId': 't-win',
          'title': '副电脑接口联调',
          'projectId': 'p-1',
          'workspacePath': r'D:\work\DemoApp',
          'updatedAt': 3000,
          'displayStatus': 'completed',
        },
      ],
    );
    await cacheStore!.writeDevice(
      DeviceCacheEntry(
        deviceSid: 'sid-off',
        workspaces: const [
          {'workspacePath': '/ws/off', 'label': 'OffProj'},
        ],
        projects: const [],
        projectTasks: const [],
        workspaceTasks: const [
          {
            'taskId': 't-off-cache',
            'title': '离线电脑缓存任务',
            'workspacePath': '/ws/off',
            'updatedAt': 1000,
            'displayStatus': 'completed',
          },
        ],
        activeWorkspace: const {'workspacePath': '/ws/off'},
        desktopAppVersion: '3.18.0',
        sessions: const [],
        channelActive: const [],
        pinnedIds: const [],
        archivedIds: const [],
        deletedIds: const [],
        savedAt: DateTime(2026, 1, 2).millisecondsSinceEpoch,
      ),
    );
  }
}

void main() {
  tearDown(L10n.resetForTest);

  Future<_MultiHomeApp> bootHome({bool showOther = true}) async {
    final mem = _MemStorage();
    final prefs = UiPrefs(storage: mem);
    await prefs.load();
    await prefs.setShowOtherComputers(showOther);
    final app = _MultiHomeApp(
      prefs: prefs,
      profileStore: ProfileStore(storage: mem),
      accountStore: AccountStore(storage: mem),
      cacheStore: _MemCacheStore(),
    );
    await app.seedFixture();
    addTearDown(app.dispose);
    return app;
  }

  testWidgets('多电脑实时汇总：最近与项目页签区分电脑且离线缓存仅补离线机', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = await bootHome(showOther: true);

    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: TaskCenterPage(homeNow: DateTime(2026, 1, 2)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 主电脑与副在线电脑任务同时在最近列表可见，并带各自电脑角标。
    expect(find.text('主电脑首页优化'), findsOneWidget);
    expect(find.text('副电脑接口联调'), findsOneWidget);
    expect(find.text('MacStudio'), findsAtLeastNWidgets(1));
    expect(find.text('OfficeWin'), findsAtLeastNWidgets(1));

    // 离线电脑走缓存展示，在线副电脑 OfficeWin 不在「离线缓存」重复出现。
    expect(find.text('离线电脑缓存任务'), findsOneWidget);
    expect(
      find.textContaining('来自本地缓存 · OfficeWin'),
      findsNothing,
    );

    // 切项目页签：两台电脑同名 DemoApp 不合并。
    await tester.tap(find.text('项目'));
    await tester.pumpAndSettle();
    expect(find.text('DemoApp'), findsNWidgets(2));

    // 点按副电脑任务：先切活到 sid-win 再打开目标会话页（t-win）。
    await tester.tap(find.text('副电脑接口联调'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(app.activatedSids, contains('sid-win'));
    final conv = tester.widget<ConversationPage>(find.byType(ConversationPage));
    expect(conv.sessionId, 't-win');
    // 返回首页再测非活跃电脑长按动作与多选拦阻。
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    // 切回最近并在非活跃电脑任务触发操作（归档动作切到目标电脑）及多选拦截。
    await tester.tap(find.text('最近'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('主电脑首页优化'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('归档'));
    await tester.pumpAndSettle();
    expect(app.activatedSids.last, 'sid-mac');
    expect(app.archivedTaskOps, contains('sid-mac:t-mac'));
    ScaffoldMessenger.of(
      tester.element(find.byType(TaskCenterPage)),
    ).clearSnackBars();
    await tester.pumpAndSettle();

    // 切到 sid-mac 为活跃后，尝试对 sid-win 任务点「选择任务」→ 多选被拦。
    await tester.longPress(find.text('副电脑接口联调'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('task-action-select-tasks')));
    await tester.pumpAndSettle();
    expect(find.textContaining('多选暂仅支持当前活跃电脑'), findsOneWidget);
  });

  testWidgets('新建任务弹层：多台在线时默认当前并可切到在线副电脑选项目', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = await bootHome(showOther: true);

    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () =>
                      showNewTaskSheet(context, openDraftRoute: (_, _) {}),
                  child: const Text('打开新建'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开新建'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('new-task-computer-sid-mac')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('new-task-computer-sid-win')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('new-task-computer-sid-off')),
      findsNothing,
      reason: '离线电脑不得出现在新建任务电脑切换栏',
    );

    await tester.tap(find.byKey(const ValueKey('new-task-computer-sid-win')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'DemoApp'));
    await tester.pumpAndSettle();
    expect(app.activatedSids, contains('sid-win'));
    expect(app.createdTargets, [('sid-win', 'p-1')]);
  });

  testWidgets('连线图与设置页：多线同亮、汇总中标签、文案联动与英文翻译', (tester) async {
    final app = await bootHome(showOther: true);
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(body: AccountWiringView()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final paint = tester.widget<CustomPaint>(
      find.byWidgetPredicate(
        (w) =>
            w is CustomPaint &&
            w.painter.runtimeType.toString() == '_WiresPainter',
      ),
    );
    final edges = (paint.painter as dynamic).edges as List<WiringEdge>;
    final colors = AppThemeSpec.light.colors;
    final macEdge = edges.firstWhere((e) => e.computerKey == 'mid:mid-mac');
    final winEdge = edges.firstWhere((e) => e.computerKey == 'mid:mid-win');
    final offEdge = edges.firstWhere((e) => e.computerKey == 'mid:mid-off');

    expect(macEdge.style.color, colors.brandAccent);
    expect(winEdge.style.color, colors.brandAccent);
    expect(macEdge.style.dashed, isFalse);
    expect(winEdge.style.dashed, isFalse);
    expect(offEdge.style.color, colors.foregroundSubtlest);

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('computer-sid-mac')),
        matching: find.text('当前'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('computer-sid-win')),
        matching: find.text('汇总中'),
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('当前首页实时汇总本账号下在线电脑'),
      findsOneWidget,
    );

    // 点选「汇总中」电脑仍一步切为当前主控。
    await tester.tap(find.byKey(const ValueKey('computer-sid-win')));
    await tester.pumpAndSettle();
    expect(app.activatedSids.last, 'sid-win');

    // 设置页副标题准确表达仅连在线＋省电一致。
    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const SettingsConversationPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('最多 3 台'),
      findsOneWidget,
    );

    // 英文译表核对：连线图「汇总中」与提示及设置页副标题全量英文化，电脑名保持原文。
    L10n.setTestLocale('en-US');
    await tester.pumpAndSettle();
    expect(find.textContaining('up to 3'), findsOneWidget);
    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(body: AccountWiringView()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('computer-sid-mac')),
        matching: find.text('Live'),
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('Home currently live-aggregates'),
      findsOneWidget,
    );
  });
}
