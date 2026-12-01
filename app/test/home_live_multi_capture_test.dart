// 真字体渲染采集（home-live-multi-computer）：
// 生成多电脑实时汇总（浅/深、最近/项目同名隔离、新建切电脑、连线图多线同亮、
// 设置开关文案、英文与 320×1.3× 极窄适配）共 9 张真字体 PNG 供独立视觉走查。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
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
import 'package:zpocket/ui/account_wiring_view.dart';
import 'package:zpocket/ui/settings_conversation_page.dart';
import 'package:zpocket/ui/task_center_page.dart';

import 'real_font_snapshot.dart';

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
  _MemCacheStore() : super(Directory('home-multi-capture-mem-cache'));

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

class _CapBridge implements BridgeSession {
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

class _CapStack extends ComputerStack {
  _CapStack({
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

class _CapApp extends AppState {
  _CapApp({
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

  final Map<String, _CapStack> fakeStacks = {};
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

  _CapStack? get _cur => _active == null ? null : fakeStacks[_active!.deviceSid];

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
        at: DateTime(2026, 1, 2),
      );

  Future<void> seedFixture() async {
    await accountStore.save(
      jwt: 'jwt-1',
      provider: 'bigmodel',
      identity: 'user-1',
    );
    await accountStore.renameAccount('user-1', '主力工作号');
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

    final nowMs = DateTime(2026, 1, 2, 11, 30).millisecondsSinceEpoch;
    fakeStacks['sid-mac'] = _CapStack(
      profile: mac,
      stackPhase: LinkPhase.online,
      stackBridge: _CapBridge(),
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
        {
          'id': 'p-ios',
          'name': 'ZCodePocket',
          'roots': [
            {'rootPath': '/ws/mac/ZCodePocket', 'isPrimary': true},
          ],
        },
      ],
      stackProjectTasks: const [
        {
          'taskId': 't-mac',
          'projectId': 'p-1',
          'workspacePath': '/ws/mac/DemoApp',
        },
        {
          'taskId': 't-mac-2',
          'projectId': 'p-ios',
          'workspacePath': '/ws/mac/ZCodePocket',
        },
      ],
      stackWorkspaceTasks: [
        {
          'taskId': 't-mac',
          'title': '首页多电脑汇总视图联调',
          'projectId': 'p-1',
          'workspacePath': '/ws/mac/DemoApp',
          'updatedAt': nowMs - 10 * 60 * 1000,
          'displayStatus': 'running',
        },
        {
          'taskId': 't-mac-2',
          'title': '优化长会话列表滚动帧率',
          'projectId': 'p-ios',
          'workspacePath': '/ws/mac/ZCodePocket',
          'updatedAt': nowMs - 45 * 60 * 1000,
          'displayStatus': 'completed',
        },
      ],
    );
    fakeStacks['sid-win'] = _CapStack(
      profile: win,
      stackPhase: LinkPhase.online,
      stackBridge: _CapBridge(),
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
        {
          'id': 'p-srv',
          'name': 'RelayGateway',
          'roots': [
            {'rootPath': r'D:\work\RelayGateway', 'isPrimary': true},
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
      stackWorkspaceTasks: [
        {
          'taskId': 't-win',
          'title': '修复 Windows 端终端编码与权限确认',
          'projectId': 'p-1',
          'workspacePath': r'D:\work\DemoApp',
          'updatedAt': nowMs - 3 * 60 * 1000,
          'displayStatus': 'waiting',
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
        workspaceTasks: [
          {
            'taskId': 't-off-cache',
            'title': '离线机器本地缓存构建任务',
            'workspacePath': '/ws/off',
            'updatedAt': nowMs - 3 * 3600 * 1000,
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
        savedAt: nowMs - 2 * 3600 * 1000,
      ),
    );
  }
}

Future<_CapApp> _bootCapApp() async {
  final mem = _MemStorage();
  final prefs = UiPrefs(storage: mem);
  await prefs.load();
  await prefs.setShowOtherComputers(true);
  final app = _CapApp(
    prefs: prefs,
    profileStore: ProfileStore(storage: mem),
    accountStore: AccountStore(storage: mem),
    cacheStore: _MemCacheStore(),
  );
  await app.seedFixture();
  return app;
}

Widget _wrap(
  _CapApp app,
  Brightness brightness,
  Widget child, {
  double scale = 1.0,
}) => RepaintBoundary(
  key: realFontShotKey,
  child: AppStateScope(
    app: app,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: reviewTheme(brightness),
      builder: (context, inner) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
        ),
        child: inner ?? const SizedBox.shrink(),
      ),
      home: child,
    ),
  ),
);

Future<void> _pumpHomeFrames(WidgetTester tester) async {
  // 首页含 running 任务无限旋转动画，pumpAndSettle 会等动画永不停止。
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
}

void main() {
  setUpAll(loadRealFonts);
  tearDown(L10n.resetForTest);

  for (final b in [Brightness.light, Brightness.dark]) {
    final tag = b == Brightness.light ? 'light' : 'dark';
    testWidgets('采集·多电脑首页实时汇总($tag)', (tester) async {
      tester.view.physicalSize = const Size(375, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final app = await _bootCapApp();
      addTearDown(app.dispose);
      await tester.pumpWidget(
        _wrap(app, b, TaskCenterPage(homeNow: DateTime(2026, 1, 2, 11, 30))),
      );
      await _pumpHomeFrames(tester);
      expect(find.text('首页多电脑汇总视图联调'), findsOneWidget);
      expect(find.text('修复 Windows 端终端编码与权限确认'), findsOneWidget);
      await snapWithRealFonts(tester, 'home-multi-recent-$tag');
    });

    testWidgets('采集·账号电脑连线图多线同亮($tag)', (tester) async {
      tester.view.physicalSize = const Size(375, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final app = await _bootCapApp();
      addTearDown(app.dispose);
      await tester.pumpWidget(
        _wrap(
          app,
          b,
          const Scaffold(body: AccountWiringView()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('当前'), findsOneWidget);
      expect(find.text('汇总中'), findsOneWidget);
      await snapWithRealFonts(tester, 'home-multi-wiring-$tag');
    });
  }

  testWidgets('采集·首页项目页签同名 DemoApp 区分电脑', (tester) async {
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final app = await _bootCapApp();
    addTearDown(app.dispose);
    await tester.pumpWidget(
      _wrap(
        app,
        Brightness.light,
        TaskCenterPage(homeNow: DateTime(2026, 1, 2, 11, 30)),
      ),
    );
    await _pumpHomeFrames(tester);
    await tester.tap(find.text('项目'));
    await _pumpHomeFrames(tester);
    expect(find.text('DemoApp'), findsNWidgets(2));
    await snapWithRealFonts(tester, 'home-multi-projects-light');
  });

  testWidgets('采集·首页项目页签同名 DemoApp 区分电脑（深色·更新说明配图）', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final app = await _bootCapApp();
    addTearDown(app.dispose);
    await tester.pumpWidget(
      _wrap(
        app,
        Brightness.dark,
        TaskCenterPage(homeNow: DateTime(2026, 1, 2, 11, 30)),
      ),
    );
    await _pumpHomeFrames(tester);
    await tester.tap(find.text('项目'));
    await _pumpHomeFrames(tester);
    expect(find.text('DemoApp'), findsNWidgets(2));
    await snapWithRealFonts(tester, 'home-multi-projects-dark');
  });

  testWidgets('采集·新建任务弹层在线电脑切换器', (tester) async {
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final app = await _bootCapApp();
    addTearDown(app.dispose);
    await tester.pumpWidget(
      _wrap(
        app,
        Brightness.light,
        Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: FilledButton(
                onPressed: () =>
                    showNewTaskSheet(ctx, openDraftRoute: (_, _) {}),
                child: const Text('新建对话'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('新建对话'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('new-task-computer-sid-win')));
    await tester.pumpAndSettle();
    expect(find.text('RelayGateway'), findsOneWidget);
    await snapWithRealFonts(tester, 'home-multi-new-sheet-light');
  });

  testWidgets('采集·会话设置多电脑副标题', (tester) async {
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final app = await _bootCapApp();
    addTearDown(app.dispose);
    await tester.pumpWidget(
      _wrap(app, Brightness.light, const SettingsConversationPage()),
    );
    await tester.pumpAndSettle();
    final tile = find.byKey(const ValueKey('settings-show-other-computers'));
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('最多 3 台'), findsOneWidget);
    await snapWithRealFonts(tester, 'home-multi-settings-light');
  });

  testWidgets('采集·英文模式连线图多线同亮', (tester) async {
    L10n.setTestLocale('en-US');
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final app = await _bootCapApp();
    addTearDown(app.dispose);
    await tester.pumpWidget(
      _wrap(app, Brightness.light, const Scaffold(body: AccountWiringView())),
    );
    await tester.pumpAndSettle();
    expect(find.text('Live'), findsOneWidget);
    await snapWithRealFonts(tester, 'home-multi-en-light');
  });

  testWidgets('采集·320×640 @ 1.3x 极窄多电脑项目分组防溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final app = await _bootCapApp();
    addTearDown(app.dispose);
    await tester.pumpWidget(
      _wrap(
        app,
        Brightness.light,
        TaskCenterPage(homeNow: DateTime(2026, 1, 2, 11, 30)),
        scale: 1.3,
      ),
    );
    await _pumpHomeFrames(tester);
    await tester.tap(find.text('项目'));
    await _pumpHomeFrames(tester);
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(tester, 'home-multi-narrow-320-13x');
  });
}
