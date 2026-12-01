// 真字体渲染采集：账号↔电脑独立双列关系连线图（account-wiring-6）
// 浅/深/宽屏/兜底组/单账号多电脑/当前离线+后台在线/展开图例/10 台体量，
// 供独立 Visual 子代理与人工目检。
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/state/account_store.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/desktop_target.dart';
import 'package:zpocket/state/profile_store.dart';
import 'package:zpocket/state/ui_prefs.dart';
import 'package:zpocket/transport/z_transport.dart';
import 'package:zpocket/ui/settings_accounts_page.dart';

import 'real_font_snapshot.dart';

class _MemStorage extends FlutterSecureStorage {
  final Map<String, String> data = {};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => data[key];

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
      data.remove(key);
    } else {
      data[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => data.remove(key);
}

String _jwt(String sub) {
  String b64(Map m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${b64({'alg': 'none'})}.${b64({'sub': sub})}.${b64({'s': 1})}';
}

AccountV2Profile _computer(
  String sid,
  String accountId,
  String label, {
  String? mid,
}) => AccountV2Profile(
  deviceSid: sid,
  deviceMid: mid ?? 'mid-$sid',
  accountId: accountId,
  label: label,
  addedAt: DateTime(2026, 1, 1),
);

class _WiringApp extends AppState {
  _WiringApp._(_MemStorage mem)
    : super(
        store: ProfileStore(storage: mem),
        accountStore: AccountStore(storage: mem),
        uiPrefs: UiPrefs(storage: mem)..markMemoryReady(),
      );

  factory _WiringApp() => _WiringApp._(_MemStorage());

  final _phases = <String, LinkPhase>{};

  @override
  List<DeviceProfile> profiles = const [];

  @override
  LinkPhase statusOf(DeviceProfile profile) =>
      _phases[profile.deviceSid] ?? LinkPhase.offline;

  DesktopOverview? overview;

  @override
  Future<DesktopOverview> desktopOverview({bool force = false}) async =>
      overview ??
      DesktopOverview(bySid: const {}, complete: true, at: DateTime(2026));

  Future<void> seed({bool withOrphan = false, int bulk = 0}) async {
    await accountStore.save(jwt: _jwt('acc-main'), provider: 'bigmodel');
    await accountStore.save(jwt: _jwt('acc-work'), provider: 'zai');
    await accountStore.renameAccount('acc-work', '公司号');
    await accountStore.save(jwt: _jwt('acc-spare'), provider: 'zai');
    await accountStore.renameAccount('acc-spare', '测试号');
    await accountStore.setLastUsed('acc-work');
    final home = _computer('sid-home', 'acc-main', '家里');
    profiles = [
      home,
      _computer('sid-living', 'acc-main', '客厅台式机'),
      _computer('sid-office', 'acc-work', '公司'),
      for (var i = 0; i < bulk; i++)
        _computer('sid-bulk-$i', 'acc-main', '机房机器 ${i + 1}'),
      if (withOrphan) _computer('sid-old', 'acc-gone', '旧笔记本'),
    ];
    activeProfile = home;
    _phases['sid-home'] = LinkPhase.online;
    _phases['sid-office'] = LinkPhase.online;
    overview = DesktopOverview(
      bySid: const {
        'sid-living': DesktopTarget(
          kind: DesktopTargetKind.movedToAccount,
          accountId: 'acc-work',
          accountLabel: '公司号',
          deviceSid: 'sid-living-new',
          accountIds: ['acc-work'],
        ),
        'sid-office': DesktopTarget(
          kind: DesktopTargetKind.onlineBound,
          accountId: 'acc-work',
          accountLabel: '公司号',
          deviceSid: 'sid-office',
          accountIds: ['acc-work'],
        ),
      },
      discoveredOnline: const [
        DiscoveredDesktop(
          accountId: 'acc-work',
          deviceSid: 'sid-cloud',
          deviceMid: 'mid-cloud',
          deviceName: '云端主机',
          platform: 'darwin',
        ),
      ],
      complete: true,
      at: DateTime(2026),
    );
  }

  /// 单账号四电脑：家里已连接、客厅可连接、公司不在线、云端主机在线待发现。
  Future<void> seedSingleAccountMulti() async {
    await accountStore.save(jwt: _jwt('acc-main'), provider: 'bigmodel');
    await accountStore.renameAccount('acc-main', '主力工作号');
    await accountStore.setLastUsed('acc-main');
    final home = _computer('sid-home', 'acc-main', '家里');
    profiles = [
      home,
      _computer('sid-living', 'acc-main', '客厅台式机'),
      _computer('sid-office', 'acc-main', '公司'),
    ];
    activeProfile = home;
    _phases['sid-home'] = LinkPhase.online;
    overview = DesktopOverview(
      bySid: const {
        'sid-living': DesktopTarget(
          kind: DesktopTargetKind.onlineBound,
          accountId: 'acc-main',
          accountLabel: '主力工作号',
          deviceSid: 'sid-living',
          accountIds: ['acc-main'],
        ),
        'sid-office': DesktopTarget(
          kind: DesktopTargetKind.offline,
          accountIds: [],
        ),
      },
      discoveredOnline: const [
        DiscoveredDesktop(
          accountId: 'acc-main',
          deviceSid: 'sid-cloud',
          deviceMid: 'mid-cloud',
          deviceName: '云端Mac',
          platform: 'darwin',
        ),
      ],
      complete: true,
      at: DateTime(2026),
    );
  }
}

Future<_WiringApp> _pump(
  WidgetTester tester, {
  required Brightness brightness,
  Size size = const Size(375, 806),
  bool withOrphan = false,
  int bulk = 0,
  bool singleAccountMulti = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final app = _WiringApp();
  if (singleAccountMulti) {
    await app.seedSingleAccountMulti();
  } else {
    await app.seed(withOrphan: withOrphan, bulk: bulk);
  }
  await tester.pumpWidget(
    RepaintBoundary(
      key: realFontShotKey,
      child: AppStateScope(
        app: app,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: reviewTheme(brightness),
          home: const SettingsAccountsPage(),
        ),
      ),
    ),
  );
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return app;
}

void main() {
  setUpAll(loadRealFonts);

  for (final brightness in [Brightness.light, Brightness.dark]) {
    final tag = brightness == Brightness.dark ? 'dark' : 'light';
    testWidgets('渲染·账号与电脑连线图（$tag）', (tester) async {
      await _pump(tester, brightness: brightness);
      expect(find.byKey(const ValueKey('computer-sid-living')), findsOneWidget);
      expect(find.byKey(const ValueKey('discovered-sid-cloud')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await snapWithRealFonts(tester, 'account-wiring-$tag');
    });

    testWidgets('渲染·展开图例（$tag）', (tester) async {
      await _pump(tester, brightness: brightness);
      await tester.tap(find.byKey(const ValueKey('wiring-legend-toggle')));
      await tester.pump();
      expect(find.byKey(const ValueKey('wiring-legend')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await snapWithRealFonts(tester, 'account-wiring-legend-$tag');
    });
  }

  testWidgets('渲染·账号与电脑连线图（宽屏展开态）', (tester) async {
    await _pump(
      tester,
      brightness: Brightness.light,
      size: const Size(800, 700),
    );
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(tester, 'account-wiring-wide');
  });

  testWidgets('渲染·账号与电脑连线图（账号已删除的兜底组）', (tester) async {
    await _pump(tester, brightness: Brightness.light, withOrphan: true);
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(tester, 'account-wiring-orphan');
  });

  testWidgets('渲染·兜底账号块（英文·完整双列）', (tester) async {
    L10n.setTestLocale('en-US');
    addTearDown(L10n.resetForTest);
    await _pump(tester, brightness: Brightness.light, withOrphan: true);
    expect(find.text('Deleted'), findsOneWidget);
    expect(find.text('Sign in again'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(tester, 'account-wiring-orphan-en');
  });

  testWidgets('渲染·账号与电脑连线图（单账号 10 台电脑·体量目检）', (tester) async {
    await _pump(tester, brightness: Brightness.light, bulk: 8);
    expect(find.byKey(const ValueKey('computer-sid-bulk-7')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(tester, 'account-wiring-volume');
  });

  testWidgets('渲染·单账号多电脑（已连接/可连接/不在线/云端发现）', (tester) async {
    await _pump(tester, brightness: Brightness.light, singleAccountMulti: true);
    expect(find.text('4 台电脑'), findsOneWidget);
    expect(find.byKey(const ValueKey('discovered-sid-cloud')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(tester, 'account-wiring-single-account-multi');
  });

  testWidgets('渲染·单账号多电脑（深色·更新说明配图）', (tester) async {
    await _pump(
      tester,
      brightness: Brightness.dark,
      singleAccountMulti: true,
    );
    expect(find.text('4 台电脑'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(tester, 'account-wiring-single-account-multi-dark');
  });

  testWidgets('渲染·当前离线＋非当前后台在线（视觉主次验证）', (tester) async {
    final app = await _pump(tester, brightness: Brightness.dark);
    await app.accountStore.setLastUsed('acc-main');
    final office = app.profiles.firstWhere((p) => p.deviceSid == 'sid-office');
    app.activeProfile = office;
    app._phases['sid-office'] = LinkPhase.offline;
    app._phases['sid-home'] = LinkPhase.online;
    app.overview = DesktopOverview(
      bySid: {
        ...?app.overview?.bySid,
        'sid-office': const DesktopTarget(
          kind: DesktopTargetKind.offline,
          accountIds: [],
        ),
      },
      discoveredOnline: app.overview?.discoveredOnline ?? const [],
      complete: true,
      at: DateTime(2026),
    );
    app.notifyListeners();
    await tester.tap(find.byKey(const ValueKey('wiring-refresh')));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('account-acc-work')),
        matching: find.text('当前账号'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(tester, 'account-wiring-current-offline-dark');
  });

  testWidgets('渲染·单账号多电脑（在线灰实线＋当前离线蓝虚线）', (tester) async {
    final app = await _pump(
      tester,
      brightness: Brightness.dark,
      singleAccountMulti: true,
    );
    app.activeProfile = app.profiles.firstWhere(
      (p) => p.deviceSid == 'sid-office',
    );
    app.notifyListeners();
    await tester.pump();
    expect(find.text('4 台电脑'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(
      tester,
      'account-wiring-multi-current-offline-dark',
    );
  });
}
