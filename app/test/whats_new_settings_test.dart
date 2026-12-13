// v1.10.0 更新说明（完整状态区/Agent PDF/附件预览/桌面 4.2.0 适配）+ v1.0.10 设置页瘦身（四组具象结构）+ 版本更新后首页「更新说明（精选截图）」弹层测试：
// - normalizeReleaseSemver / decideWhatsNewAction 全边界（新装静默、升级首弹、已读不弹、开发版不弹）
// - UiPrefs.lastSeenWhatsNewVersion 持久化往返
// - SettingsPage 4 组精简结构 + SettingsAppearancePage + SettingsConversationPage + AboutZcodePocketPage
// - TaskCenterPage 升级自动弹出一次（含应用锁解开后才弹）、新装静默不打扰、点击预览大图与 EN 320dp 零溢出
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/core/whats_new.dart';
import 'package:zpocket/demo/demo_app_state.dart';
import 'package:zpocket/state/account_store.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/ui_prefs.dart';
import 'package:zpocket/transport/z_transport.dart';
import 'package:zpocket/ui/about_page.dart';
import 'package:zpocket/ui/home_shell.dart';
import 'package:zpocket/ui/settings_appearance_page.dart';
import 'package:zpocket/ui/settings_conversation_page.dart';
import 'package:zpocket/ui/settings_page.dart';
import 'package:zpocket/ui/task_center_page.dart';
import 'package:zpocket/ui/whats_new_sheet.dart';

import 'real_font_snapshot.dart';

class _MemSecureStorage extends FlutterSecureStorage {
  _MemSecureStorage()
    : super(
        iOptions: const IOSOptions(
          accessibility: KeychainAccessibility.first_unlock_this_device,
        ),
      );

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
  }) async {
    data.remove(key);
  }
}

class _TestApp extends AppState {
  _TestApp(this._prefs, {super.accountStore});
  final UiPrefs _prefs;

  @override
  UiPrefs get uiPrefs => _prefs;
}

void main() {
  group('WhatsNew 纯逻辑与持久化', () {
    test('normalizeReleaseSemver 解析正式版与忽略开发占位版', () {
      expect(normalizeReleaseSemver('1.0.11'), '1.0.11');
      expect(normalizeReleaseSemver('1.0.11-415bfa3e6490'), '1.0.11');
      expect(normalizeReleaseSemver('v1.0.11+2026112501'), '1.0.11');
      expect(normalizeReleaseSemver('0.1.0-abc123'), isNull);
      expect(normalizeReleaseSemver(''), isNull);
      expect(normalizeReleaseSemver(null), isNull);
    });

    test('decideWhatsNewAction：新装静默、升级首弹、已读不弹、版本不匹配不弹', () {
      // 全新安装（无电脑无账号无历史记录）→ 静默记录，不打断配对
      expect(
        decideWhatsNewAction(
          appVersion: '1.10.0-abcdef',
          lastSeenVersion: null,
          hasExistingSetup: false,
        ),
        WhatsNewAction.recordOnly,
      );
      // 从旧版（无字段但已有配对电脑/账号）升级 → 弹一次
      expect(
        decideWhatsNewAction(
          appVersion: '1.10.0-abcdef',
          lastSeenVersion: null,
          hasExistingSetup: true,
        ),
        WhatsNewAction.showPopup,
      );
      // 从旧版本记录升级 → 弹一次
      expect(
        decideWhatsNewAction(
          appVersion: '1.10.0',
          lastSeenVersion: '1.0.9',
          hasExistingSetup: false,
        ),
        WhatsNewAction.showPopup,
      );
      // 已看过本版 → 不再弹
      expect(
        decideWhatsNewAction(
          appVersion: '1.10.0-abcdef',
          lastSeenVersion: '1.10.0',
          hasExistingSetup: true,
        ),
        WhatsNewAction.none,
      );
      // 开发占位或旧包 → 不弹
      expect(
        decideWhatsNewAction(
          appVersion: '0.1.0-dev',
          lastSeenVersion: null,
          hasExistingSetup: true,
        ),
        WhatsNewAction.none,
      );
      expect(
        decideWhatsNewAction(
          appVersion: '1.0.9',
          lastSeenVersion: null,
          hasExistingSetup: true,
        ),
        WhatsNewAction.none,
      );
    });

    test('UiPrefs.lastSeenWhatsNewVersion 持久化往返', () async {
      final storage = _MemSecureStorage();
      final prefs = UiPrefs(storage: storage);
      await prefs.load();
      expect(prefs.lastSeenWhatsNewVersion, isNull);
      await prefs.setLastSeenWhatsNewVersion('1.10.0');
      expect(prefs.lastSeenWhatsNewVersion, '1.10.0');

      final reloaded = UiPrefs(storage: storage);
      await reloaded.load();
      expect(reloaded.lastSeenWhatsNewVersion, '1.10.0');
    });

    test('kCurrentWhatsNew 仅重点项配图（3 项带浅深图，4 项纯文字，含修复条目）', () {
      expect(kCurrentWhatsNew.version, '1.10.0');
      final withShots = kCurrentWhatsNew.highlights
          .where((h) => h.hasScreenshot)
          .toList();
      final textOnly = kCurrentWhatsNew.highlights
          .where((h) => !h.hasScreenshot)
          .toList();
      expect(withShots, hasLength(3));
      expect(textOnly, hasLength(4));
      // 用户可见的缺陷修复也要进更新说明，不能只有新功能。
      expect(
        textOnly.map((h) => h.title),
        contains('修复与细节'),
      );
      for (final item in withShots) {
        expect(item.lightImageAsset, endsWith('.webp'));
        expect(item.darkImageAsset, endsWith('.webp'));
      }
    });
  });

  group('设置页瘦身与更新说明交互旅程', () {
    testWidgets('设置行摘要：窄屏英文放不下折行，不省略', (tester) async {
      // 1.0.11 真机走查：345dp 宽的英文界面下，「外观与语言」行尾摘要被
      // 截成「Light · Engl」。
      tester.view.physicalSize = const Size(345, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      L10n.setTestLocale('en-US');
      addTearDown(L10n.resetForTest);
      final storage = _MemSecureStorage();
      final prefs = UiPrefs(storage: storage);
      await prefs.load();
      await prefs.setThemeMode('light');
      await prefs.setLocalePreference('en-US');
      final app = _TestApp(prefs)..loaded = true;
      await tester.pumpWidget(
        AppStateScope(
          app: app,
          child: MaterialApp(
            theme: buildAppTheme(Brightness.light),
            home: const SettingsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final summary = tester.renderObject<RenderParagraph>(
        find.text('Light · English'),
      );
      expect(summary.didExceedMaxLines, isFalse, reason: '折行而不是省略');
      expect(tester.takeException(), isNull);
    });

    testWidgets('SettingsPage 四组具象精简结构 + 二级页完整可达 + 320dp/1.3x/EN 零溢出零缺译', (
      tester,
    ) async {
      final storage = _MemSecureStorage();
      final prefs = UiPrefs(storage: storage);
      await prefs.load();
      final app = _TestApp(prefs)..loaded = true;

      await tester.pumpWidget(
        AppStateScope(
          app: app,
          child: MaterialApp(
            theme: buildAppTheme(Brightness.light),
            home: const SettingsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 一级页四组具象分组，无大块三段选择器与裸露开关
      expect(find.text('账号与功能'), findsOneWidget);
      expect(find.text('通用'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('关于'), 200);
      expect(find.text('安全'), findsOneWidget);
      expect(find.text('关于'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('账号与功能'), -200);
      expect(find.byKey(const ValueKey('theme-selector')), findsNothing);
      expect(find.byKey(const ValueKey('locale-selector')), findsNothing);
      expect(
        find.byKey(const ValueKey('settings-show-other-computers')),
        findsNothing,
      );

      // 进「外观与语言」二级页，三段选择器完整可用
      await tester.tap(find.byKey(const ValueKey('settings-appearance')));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsAppearancePage), findsOneWidget);
      expect(find.byKey(const ValueKey('theme-selector')), findsOneWidget);
      expect(find.byKey(const ValueKey('locale-selector')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('theme-dark')));
      await tester.pump();
      expect(prefs.themeMode, 'dark');
      Navigator.of(tester.element(find.byType(SettingsAppearancePage))).pop();
      await tester.pumpAndSettle();
      expect(find.text('深色 · 跟随系统'), findsOneWidget);

      // 进「对话与首页」二级页，包含原「首页显示其他电脑任务」开关
      await tester.tap(find.byKey(const ValueKey('settings-conversation')));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsConversationPage), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('settings-show-other-computers')),
        200,
      );
      expect(
        find.byKey(const ValueKey('settings-show-other-computers')),
        findsOneWidget,
      );
      Navigator.of(tester.element(find.byType(SettingsConversationPage))).pop();
      await tester.pumpAndSettle();

      // 进「关于」页，可随时打开「本版更新说明」并点击预览大图
      final aboutTile = find.byKey(const ValueKey('settings-about'));
      await tester.scrollUntilVisible(aboutTile, 200);
      await tester.ensureVisible(aboutTile);
      await tester.pumpAndSettle();
      await tester.tap(aboutTile);
      await tester.pumpAndSettle();
      expect(find.byType(AboutZcodePocketPage), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('about-whats-new')));
      await tester.pumpAndSettle();
      expect(find.byType(WhatsNewSheet), findsOneWidget);
      expect(find.text('已更新到 v1.10.0'), findsOneWidget);
      final statusShot = find.byKey(const ValueKey('whats-new-shot-0'));
      await tester.ensureVisible(statusShot);
      await tester.pumpAndSettle();
      expect(
        tester.getSize(statusShot).height,
        lessThan(220),
        reason: '短配图不得被 220dp 限高容器撑出空带',
      );
      // 前三项均有配图，第二项为 Agent PDF 卡片
      final firstShot = find.byKey(const ValueKey('whats-new-shot-1'));
      expect(firstShot, findsOneWidget);

      // 点击截图卡片打开大图预览并关闭（配图在弹层首屏之外，先滚到可见）
      await tester.scrollUntilVisible(
        firstShot,
        200,
        scrollable: find.descendant(
          of: find.byType(WhatsNewSheet),
          matching: find.byType(Scrollable),
        ).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(firstShot);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('whats-new-preview-close')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('whats-new-preview-close')));
      await tester.pumpAndSettle();

      // 切 EN + 320dp + 1.3x 校验 WhatsNewSheet 与 SettingsPage 零溢出零缺译
      L10n.setTestLocale('en-US');
      L10n.collectMissing = true;
      addTearDown(L10n.resetForTest);
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpAndSettle();
      expect(find.text('Updated to v1.10.0'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(L10n.missingTranslations, isEmpty);

      // 关闭更新说明 + 返回设置一级页，再次校验 EN 零溢出零缺译
      await tester.tap(find.byKey(const ValueKey('whats-new-confirm')));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(AboutZcodePocketPage))).pop();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Account & features'), -200);
      expect(find.text('Account & features'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('General'), 200);
      expect(find.text('General'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(L10n.missingTranslations, isEmpty);
    });

    testWidgets('TaskCenterPage：老用户升级自动弹一次更新说明，关闭后记已读不再重复；全新安装静默不弹', (
      tester,
    ) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('companion/appinfo'),
        (_) async => {'versionName': '1.10.0-abcdef12'},
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('companion/appinfo'),
          null,
        );
      });

      // 1) 老用户升级（已有配对电脑）：进入首页自动弹出一次
      final storage1 = _MemSecureStorage();
      final prefs1 = UiPrefs(storage: storage1);
      await prefs1.load();
      final app1 = _TestApp(
        prefs1,
        accountStore: AccountStore(storage: storage1),
      )..loaded = true;
      app1.profiles = [
        AccountV2Profile(
          deviceSid: 'sid-1',
          deviceName: 'MacBook',
          label: 'MacBook',
          addedAt: DateTime(2026, 11, 20),
          accountId: 'acc-1',
        ),
      ];

      await tester.pumpWidget(
        AppStateScope(
          app: app1,
          child: MaterialApp(
            theme: buildAppTheme(Brightness.light),
            home: const TaskCenterPage(),
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
      expect(find.byType(WhatsNewSheet), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('whats-new-confirm')));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
      expect(find.byType(WhatsNewSheet), findsNothing);
      expect(prefs1.lastSeenWhatsNewVersion, '1.10.0');

      // 2) 重建首页：已读同版本绝不再弹
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pumpWidget(
        AppStateScope(
          app: app1,
          child: MaterialApp(
            theme: buildAppTheme(Brightness.light),
            home: const TaskCenterPage(),
          ),
        ),
      );
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
      expect(find.byType(WhatsNewSheet), findsNothing);

      // 3) 全新安装经 HomeShell（PairingPage → 首次配对后进 TaskCenterPage）：
      //    在 PairingPage 阶段即静默记录版本，配对完成后进入首页绝不误弹更新说明。
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      final storage2 = _MemSecureStorage();
      final prefs2 = UiPrefs(storage: storage2);
      await prefs2.load();
      final app2 = _TestApp(
        prefs2,
        accountStore: AccountStore(storage: storage2),
      )..loaded = true;
      await tester.pumpWidget(
        AppStateScope(
          app: app2,
          child: MaterialApp(
            theme: buildAppTheme(Brightness.light),
            home: const HomeShell(),
          ),
        ),
      );
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
      expect(prefs2.lastSeenWhatsNewVersion, '1.10.0');
      expect(find.byType(WhatsNewSheet), findsNothing);

      // 模拟首次配对完成切入 TaskCenterPage：不得弹出更新说明
      app2.profiles = [
        AccountV2Profile(
          deviceSid: 'sid-new',
          deviceName: 'FirstPC',
          label: 'FirstPC',
          addedAt: DateTime(2026, 11, 25),
          accountId: 'acc-new',
        ),
      ];
      app2.notifyListeners();
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
      expect(find.byType(TaskCenterPage), findsOneWidget);
      expect(find.byType(WhatsNewSheet), findsNothing);
    });
  });

  group('真字体渲染采集：精简设置页与版本更新说明（浅/深）', () {
    setUpAll(loadRealFonts);
    for (final brightness in [Brightness.light, Brightness.dark]) {
      final tag = brightness == Brightness.dark ? 'dark' : 'light';
      testWidgets('渲染·精简设置页与更新说明弹层（$tag）', (tester) async {
        tester.view.physicalSize = const Size(375, 806);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final prefs = UiPrefs(storage: _MemSecureStorage());
        await prefs.load();
        final app = _TestApp(prefs)..loaded = true;

        await tester.pumpWidget(
          RepaintBoundary(
            key: realFontShotKey,
            child: AppStateScope(
              app: app,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: reviewTheme(brightness),
                home: const SettingsPage(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await snapWithRealFonts(tester, 'settings-slim-$tag-zh');

        // 采集版本更新说明弹层（带精选 WebP 截图）
        late BuildContext ctx;
        await tester.pumpWidget(
          RepaintBoundary(
            key: realFontShotKey,
            child: AppStateScope(
              app: app,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: reviewTheme(brightness),
                home: Scaffold(
                  body: Builder(
                    builder: (context) {
                      ctx = context;
                      return IconButton(
                        key: const ValueKey('open-wn'),
                        onPressed: () => showWhatsNewSheet(ctx),
                        icon: const Icon(Icons.auto_awesome),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const ValueKey('open-wn')));
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          for (final h in kCurrentWhatsNew.highlights) {
            final a = h.assetForBrightness(
              isDark: brightness == Brightness.dark,
            );
            if (a != null) {
              await precacheImage(AssetImage(a), ctx);
            }
          }
        });
        await tester.pumpAndSettle();
        expect(find.byType(WhatsNewSheet), findsOneWidget);
        expect(tester.takeException(), isNull);
        await snapWithRealFonts(tester, 'whats-new-$tag-zh');
      });
    }
  });

  group('回归：DemoAppState 抑制与隔离 / AboutPage 无 Scope / SettingsPage 热切系统语言', () {
    testWidgets('DemoAppState 在非 ZP_DEMO 环境下抑制更新说明且绝不触碰真实存储', (
      tester,
    ) async {
      FlutterSecureStorage.setMockInitialValues({'real_secret_sentinel': 'keep'});
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('companion/appinfo'),
        (_) async => {'versionName': '1.10.0-abcdef12'},
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('companion/appinfo'),
          null,
        );
      });

      final demo = DemoAppState();
      expect(demo.suppressWhatsNew, isTrue);
      expect(await demo.accountStore.listAccounts(), isEmpty);

      await tester.pumpWidget(
        AppStateScope(
          app: demo,
          child: MaterialApp(
            theme: buildAppTheme(Brightness.light),
            home: const TaskCenterPage(),
          ),
        ),
      );
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
      expect(find.byType(WhatsNewSheet), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      demo.dispose();
    });

    testWidgets('AboutZcodePocketPage 无 AppStateScope 时隐藏清除缓存且不崩；SettingsPage 随 L10n.changes 即时刷新摘要', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: const AboutZcodePocketPage(versionOverride: '1.10.0'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('about-clear-cache')), findsNothing);
      expect(find.byKey(const ValueKey('about-whats-new')), findsOneWidget);

      final prefs = UiPrefs(storage: _MemSecureStorage());
      await prefs.load();
      final app = _TestApp(prefs)..loaded = true;
      L10n.setTestLocale('zh-CN');
      addTearDown(L10n.resetForTest);

      await tester.pumpWidget(
        AppStateScope(
          app: app,
          child: MaterialApp(
            theme: buildAppTheme(Brightness.light),
            home: const SettingsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('跟随系统'), findsOneWidget);

      // 模拟「跟随系统」档下系统语言切英文：无需改动 uiPrefs，右侧摘要必须同步刷新。
      L10n.setTestLocale('en-US');
      await tester.pumpAndSettle();
      expect(find.text('System'), findsOneWidget);
      expect(find.text('跟随系统'), findsNothing);
    });
  });
}
