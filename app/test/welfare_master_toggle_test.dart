import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/official_account_quota.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/core/welfare_human_check.dart';
import 'package:zpocket/notify/notification_service.dart';
import 'package:zpocket/state/account_store.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/marketing_controller.dart';
import 'package:zpocket/state/profile_store.dart';
import 'package:zpocket/state/ui_prefs.dart';
import 'package:zpocket/state/welfare_center_controller.dart';
import 'package:zpocket/state/welfare_notify_ledger.dart';
import 'package:zpocket/transport/marketing_client.dart';
import 'package:zpocket/ui/home_shell.dart';
import 'package:zpocket/ui/marketing_captcha_page.dart';
import 'package:zpocket/ui/marketing_claim_card.dart';
import 'package:zpocket/ui/settings_notifications_page.dart';
import 'package:zpocket/ui/settings_page.dart';
import 'package:zpocket/ui/settings_welfare_page.dart';
import 'package:zpocket/ui/task_center_page.dart'
    show refreshWorkspacesWithMarketing;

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
  }) async {
    data.remove(key);
  }
}

/// 有界轮询等待条件成立（替代固定毫秒 sleep：负载高时等待按需延长，
/// 不再偶发超时；超时即失败并说明是哪条异步链路没到达）。
Future<void> _until(bool Function() test, {String? reason}) async {
  for (var i = 0; i < 500 && !test(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(test(), isTrue, reason: reason ?? '轮询超时（异步链路未到达）');
}

class _FakeNotifyBackend implements NotificationBackend {
  final List<int> cancelled = [];
  final List<int> shown = [];
  int permissionRequests = 0;
  Completer<void>? showGate;
  Completer<void>? showStarted;

  @override
  Future<bool> initialize() async => true;

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return true;
  }

  @override
  Future<bool?> checkPermission() async => true;

  @override
  Future<void> show(
    int id,
    String title,
    String body,
    String channel,
    String payload, {
    // ZPocket 通知栏快捷审批给 NotificationBackend.show 加了可选命名参数
    // （上游假件是 5 个位置参数，不补会在合并后 override 失败）。
    List<NotifyNotificationAction> actions = const [],
  }) async {
    if (showStarted != null && !showStarted!.isCompleted) {
      showStarted!.complete();
    }
    if (showGate != null) {
      await showGate!.future;
    }
    shown.add(id);
  }

  @override
  Future<void> cancel(int id) async => cancelled.add(id);

  @override
  Future<void> cancelAll() async {}

  @override
  Future<List<NotifyActiveEntry>> activeNotifications() async => const [];

  @override
  Future<String?> launchPayload() async => null;

  @override
  void setTapHandler(void Function(NotifyTapPayload payload)? handler) {}
}

class _CountingMarketingClient extends MarketingApiClient {
  _CountingMarketingClient({
    required this.onTouchHit,
    required this.onClaimHit,
  }) : super(
         origin: Uri.parse('https://zcode.z.ai'),
         jwtProvider: () async => 'jwt-1',
         deviceMid: '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
       );

  final VoidCallback onTouchHit;
  final VoidCallback onClaimHit;

  @override
  Future<MarketingTouchSnapshot> touch() async {
    onTouchHit();
    return const MarketingTouchSnapshot(
      serverTimeMs: 1764550000000,
      language: 'zh-CN',
      deliveries: [
        MarketingDelivery(
          campaignId: 'cmp-pf7',
          priority: 90,
          position: 'banner',
          title: '官方测试福利',
          description: '测试描述',
          buttonText: '立即领取',
          claimPlanId: 'plan-pf7',
        ),
      ],
    );
  }

  @override
  Future<MarketingCaptchaConfig> captchaConfig() async =>
      const MarketingCaptchaConfig(region: 'cn', prefix: 'p', sceneId: 's');

  @override
  Future<MarketingClaimResult> claim(
    String planId, {
    required String captchaVerifyParam,
    String? captchaRegion,
  }) async {
    onClaimHit();
    return const MarketingClaimResult(
      success: true,
      code: 0,
      message: '',
      terminal: false,
      entitlements: [MarketingClaimEntitlement('e1', 'GLM-5.3-Flash')],
    );
  }

  @override
  Future<void> reportAction(String campaignId, {required bool confirm}) async {}

  @override
  void close() {}
}

class _CountingMarketingController extends MarketingController {
  _CountingMarketingController()
    : super(
        accountIdProvider: () async => 'acc-1',
        jwtProvider: (_) async => 'jwt-1',
        deviceMidProvider: () async => '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
        localeProvider: () => 'zh-CN',
        appVersionProvider: () async => '1.0.11-test',
        platformProvider: () => 'android',
        originProvider: () => Uri.parse('https://zcode.z.ai'),
      ) {
    card = const MarketingCard(
      accountId: 'acc-1',
      delivery: MarketingDelivery(
        campaignId: 'cmp-home',
        priority: 80,
        position: 'banner',
        title: '首页测试福利',
        buttonText: '领取',
        claimPlanId: 'plan-home',
      ),
    );
  }

  int pullCalls = 0;

  @override
  Future<void> pull({bool force = false}) async {
    pullCalls++;
  }
}

void main() {
  tearDown(() {
    L10n.resetForTest();
    MarketingCaptchaPage.debugDisableWebView = false;
    SettingsWelfarePage.debugCaptchaLauncher = null;
    SettingsWelfarePage.debugChallengeBuilder = null;
  });

  testWidgets('默认关闭：福利中心展示总开关（关），零活动/余额请求，无账号领取卡', (
    tester,
  ) async {
    final accounts = AccountStore(storage: _MemStorage());
    final id = await accounts.save(
      jwt: 'jwt-1',
      provider: 'bigmodel',
      identity: 'acc-1',
      setActive: true,
    );
    await accounts.renameAccount(id, '主账号');

    var touchHits = 0;
    var balanceHits = 0;
    final welfareStore = WelfareNotifyStore.inMemory();
    await welfareStore.load();

    final app = AppState(
      accountStore: accounts,
      welfareNotifyStore: welfareStore,
    )..loaded = true;
    addTearDown(app.dispose);
    app.welfareCenter = WelfareCenterController(
      accountStore: accounts,
      notifyStore: welfareStore,
      startPlanClient: OfficialStartPlanDirectClient(
        httpGet: (_, _) async {
          balanceHits++;
          return const (
            statusCode: 200,
            body: '{"code":0,"data":{"plans":[],"balances":[]}}',
          );
        },
      ),
      clientBuilder: (_) async => _CountingMarketingClient(
        onTouchHit: () => touchHits++,
        onClaimHit: () {},
      ),
      originProvider: () => Uri.parse('https://zcode.z.ai'),
      deviceMidProvider: () async => '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
      localeProvider: () => 'zh-CN',
      appVersionProvider: () async => '1.0.11-test',
      platformProvider: () => 'android',
    );

    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const SettingsWelfarePage(),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.byKey(const ValueKey('welfare-feature-toggle')), findsOneWidget);
    final sw = tester.widget<SwitchListTile>(
      find.byKey(const ValueKey('welfare-feature-toggle')),
    );
    expect(sw.value, isFalse, reason: '默认应为关闭态');
    expect(touchHits, 0, reason: '关闭态打开福利中心不得发起营销活动请求');
    expect(balanceHits, 0, reason: '关闭态打开福利中心不得发起余额拉取');
    expect(find.byKey(ValueKey('welfare-account-$id')), findsNothing);
    expect(find.byKey(ValueKey('welfare-claim-$id')), findsNothing);
  });

  testWidgets('默认关闭：首页福利卡不渲染、挂载与首页刷新零营销拉取', (tester) async {
    final app = AppState()..loaded = true;
    addTearDown(app.dispose);
    final ctl = _CountingMarketingController();
    app.marketing = ctl;

    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(body: MarketingClaimCard()),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('首页测试福利'), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
    expect(ctl.pullCalls, 0, reason: '关闭态挂载卡片不得触发拉取');

    await refreshWorkspacesWithMarketing(app);
    expect(ctl.pullCalls, 0, reason: '关闭态首页刷新不得联动营销拉取');
  });

  testWidgets('默认关闭：设置页标注未开启，通知子开关置灰禁用不可绕过', (tester) async {
    final app = AppState()..loaded = true;
    addTearDown(app.dispose);

    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(theme: buildAppTheme(), home: const SettingsPage()),
      ),
    );
    await tester.pump();
    final welfareTile = find.byKey(const ValueKey('settings-welfare'));
    expect(welfareTile, findsOneWidget);
    expect(
      find.descendant(of: welfareTile, matching: find.text('未开启')),
      findsOneWidget,
    );

    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const SettingsNotificationsPage(),
        ),
      ),
    );
    await tester.pump();
    final notifyTile = find.byKey(const ValueKey('settings-notify-welfare'));
    await tester.ensureVisible(notifyTile);
    final sw = tester.widget<SwitchListTile>(notifyTile);
    expect(sw.value, isFalse, reason: '总开关关闭时通知子开关不得呈现开启');
    expect(sw.onChanged, isNull, reason: '总开关关闭时通知子开关应禁用');
  });

  test('持久化与冷启动/回前台零营销请求，单开通知子开关不可绕过总门', () async {
    final storage = _MemStorage();
    final prefs1 = UiPrefs(storage: storage);
    await prefs1.load();
    expect(prefs1.welfareEnabled, isFalse, reason: '全新/升级默认关闭');
    expect(prefs1.notifyWelfare, isTrue, reason: '通知子开关默认值保留');

    await prefs1.setWelfareEnabled(true);
    final prefs2 = UiPrefs(storage: storage);
    await prefs2.load();
    expect(prefs2.welfareEnabled, isTrue, reason: '开启态持久化往返');

    await prefs2.setWelfareEnabled(false);
    final prefs3 = UiPrefs(storage: storage);
    await prefs3.load();
    expect(prefs3.welfareEnabled, isFalse, reason: '关闭态持久化往返');

    // 默认关闭下冷启动 + 回前台：零营销 touch，清理残留通知，单开 notifyWelfare 不绕过总门
    final accounts = AccountStore(storage: _MemStorage());
    await accounts.save(
      jwt: 'jwt-cold',
      provider: 'bigmodel',
      identity: 'acc-cold',
      setActive: true,
    );
    final backend = _FakeNotifyBackend();
    final notifyService = NotificationService(backend: backend);
    await notifyService.init();
    final welfareStore = WelfareNotifyStore.inMemory();
    await welfareStore.load();

    var touchHits = 0;
    final app = AppState(
      store: ProfileStore(storage: _MemStorage()),
      accountStore: accounts,
      uiPrefs: prefs3,
      notifyService: notifyService,
      welfareNotifyStore: welfareStore,
    );
    addTearDown(app.dispose);
    app.notifyService = notifyService;
    app.welfareCenter = WelfareCenterController(
      accountStore: accounts,
      notifyStore: welfareStore,
      startPlanClient: OfficialStartPlanDirectClient(
        httpGet: (_, _) async => const (
          statusCode: 200,
          body: '{"code":0,"data":{"plans":[],"balances":[]}}',
        ),
      ),
      clientBuilder: (_) async => _CountingMarketingClient(
        onTouchHit: () => touchHits++,
        onClaimHit: () {},
      ),
      originProvider: () => Uri.parse('https://zcode.z.ai'),
      deviceMidProvider: () async => '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
      localeProvider: () => 'zh-CN',
      appVersionProvider: () async => '1.0.11-test',
      platformProvider: () => 'android',
      notifyServiceProvider: () => app.notifyService,
      featureEnabledProvider: () => app.uiPrefs.welfareEnabled,
      notifyEnabledProvider: () =>
          app.uiPrefs.welfareEnabled && app.uiPrefs.notifyWelfare,
    );

    await app.load();
    app.onAppResumed();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(touchHits, 0, reason: '冷启动与回前台关闭态均零营销请求');
    expect(
      backend.cancelled,
      contains(NotificationService.welfareNotificationId),
      reason: '冷启动关闭态应清理可能残留的旧福利通知',
    );

    // 即使程序化开启 notifyWelfare，也不得反向启用 welfareEnabled 或发起权限/拉取
    await app.setNotifyWelfare(true);
    expect(app.uiPrefs.welfareEnabled, isFalse);
    expect(backend.permissionRequests, 0);
    await app.ensureWelfareCenter().checkAllAccountsForNotification(force: true);
    expect(touchHits, 0);
    expect(backend.shown, isEmpty);
  });

  testWidgets('开关全链路：开启后恢复列表与口算领取，关闭后立刻清卡、撤通知、挡通知直达', (
    tester,
  ) async {
    final storage = _MemStorage();
    final uiPrefs = UiPrefs(storage: storage);
    await uiPrefs.load();
    final accounts = AccountStore(storage: _MemStorage());
    final id = await accounts.save(
      jwt: 'jwt-1',
      provider: 'bigmodel',
      identity: 'acc-1',
      setActive: true,
    );
    await accounts.renameAccount(id, '测试主号');

    final backend = _FakeNotifyBackend();
    final notifyService = NotificationService(backend: backend);
    await notifyService.init();
    final welfareStore = WelfareNotifyStore.inMemory();
    await welfareStore.load();

    var touchHits = 0;
    var claimHits = 0;
    final app = AppState(
      accountStore: accounts,
      uiPrefs: uiPrefs,
      notifyService: notifyService,
      welfareNotifyStore: welfareStore,
    )..loaded = true;
    addTearDown(app.dispose);
    app.notifyService = notifyService;
    app.welfareNotifyStore = welfareStore;
    app.welfareCenter = WelfareCenterController(
      accountStore: accounts,
      notifyStore: welfareStore,
      startPlanClient: OfficialStartPlanDirectClient(
        httpGet: (_, _) async => const (
          statusCode: 200,
          body: '{"code":0,"data":{"plans":[],"balances":[]}}',
        ),
      ),
      clientBuilder: (_) async => _CountingMarketingClient(
        onTouchHit: () => touchHits++,
        onClaimHit: () => claimHits++,
      ),
      originProvider: () => Uri.parse('https://zcode.z.ai'),
      deviceMidProvider: () async => '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
      localeProvider: () => 'zh-CN',
      appVersionProvider: () async => '1.0.11-test',
      platformProvider: () => 'android',
      notifyServiceProvider: () => app.notifyService,
      featureEnabledProvider: () => app.uiPrefs.welfareEnabled,
      notifyEnabledProvider: () =>
          app.uiPrefs.welfareEnabled && app.uiPrefs.notifyWelfare,
    );

    SettingsWelfarePage.debugChallengeBuilder = ({avoid}) =>
        const WelfareArithmeticChallenge(
          left: 3,
          right: 4,
          operatorSymbol: '+',
          answer: 7,
        );
    SettingsWelfarePage.debugCaptchaLauncher = (_, _) async =>
        const MarketingCaptchaProof(verifyParam: 'proof-ok', region: 'cn');

    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const SettingsWelfarePage(),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    // 默认关：无刷新钮、无账号卡、零请求
    expect(find.byKey(const ValueKey('welfare-refresh')), findsNothing);
    expect(find.byKey(const ValueKey('welfare-disabled-card')), findsOneWidget);
    expect(touchHits, 0);

    // 点开总开关：持久化为 true、立刻拉取并显示账号卡与领取按钮
    await tester.tap(find.byKey(const ValueKey('welfare-feature-toggle')));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(app.uiPrefs.welfareEnabled, isTrue);
    expect(storage.data['ui.welfareEnabled'], 'true');
    expect(touchHits, greaterThanOrEqualTo(1));
    expect(find.byKey(const ValueKey('welfare-refresh')), findsOneWidget);
    expect(find.byKey(ValueKey('welfare-account-$id')), findsOneWidget);

    // 逐账号口算 + 验证码链路保持不变
    await tester.ensureVisible(find.byKey(ValueKey('welfare-claim-$id')));
    await tester.tap(find.byKey(ValueKey('welfare-claim-$id')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.enterText(
      find.byKey(const ValueKey('welfare-check-answer')),
      '7',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('welfare-check-confirm')));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(claimHits, 1);

    // 再次关闭总开关：清空卡片、撤销通知栏 900、通知直达被拒
    backend.cancelled.clear();
    await tester.ensureVisible(find.byKey(const ValueKey('welfare-feature-toggle')));
    await tester.tap(find.byKey(const ValueKey('welfare-feature-toggle')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(app.uiPrefs.welfareEnabled, isFalse);
    expect(storage.data['ui.welfareEnabled'], 'false');
    expect(find.byKey(const ValueKey('welfare-disabled-card')), findsOneWidget);
    expect(find.byKey(ValueKey('welfare-account-$id')), findsNothing);
    expect(
      backend.cancelled,
      contains(NotificationService.welfareNotificationId),
    );

    // 通知点击直达在关闭态不得打开福利中心
    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(theme: buildAppTheme(), home: const HomeShell()),
      ),
    );
    await tester.pump();
    app.openWelfareFromNotification();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(app.pendingOpenWelfare, isFalse);
    expect(find.byType(SettingsWelfarePage), findsNothing);
  });

  testWidgets('关闭总开关时，已打开的口算确认框自动关闭且不得继续提交领取', (
    tester,
  ) async {
    final accounts = AccountStore(storage: _MemStorage());
    final id = await accounts.save(
      jwt: 'jwt-1',
      provider: 'bigmodel',
      identity: 'acc-1',
      setActive: true,
    );
    await accounts.renameAccount(id, '确认窗号');

    var claimHits = 0;
    var captchaCalls = 0;
    final prefs = UiPrefs(storage: _MemStorage());
    await prefs.setWelfareEnabled(true);
    final app = AppState(accountStore: accounts, uiPrefs: prefs)..loaded = true;
    addTearDown(app.dispose);
    app.welfareCenter = WelfareCenterController(
      accountStore: accounts,
      startPlanClient: OfficialStartPlanDirectClient(
        httpGet: (_, _) async => const (
          statusCode: 200,
          body: '{"code":0,"data":{"plans":[],"balances":[]}}',
        ),
      ),
      clientBuilder: (_) async => _CountingMarketingClient(
        onTouchHit: () {},
        onClaimHit: () => claimHits++,
      ),
      originProvider: () => Uri.parse('https://zcode.z.ai'),
      deviceMidProvider: () async => '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
      localeProvider: () => 'zh-CN',
      appVersionProvider: () async => '1.0.11-test',
      platformProvider: () => 'android',
      featureEnabledProvider: () => app.uiPrefs.welfareEnabled,
    );

    SettingsWelfarePage.debugChallengeBuilder = ({avoid}) =>
        const WelfareArithmeticChallenge(
          left: 2,
          right: 5,
          operatorSymbol: '+',
          answer: 7,
        );
    SettingsWelfarePage.debugCaptchaLauncher = (_, _) async {
      captchaCalls++;
      return const MarketingCaptchaProof(verifyParam: 'proof-x', region: 'cn');
    };

    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const SettingsWelfarePage(),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    await tester.ensureVisible(find.byKey(ValueKey('welfare-claim-$id')));
    await tester.tap(find.byKey(ValueKey('welfare-claim-$id')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byKey(const ValueKey('welfare-check-confirm')), findsOneWidget);

    // 确认框已打开期间关闭总开关 -> 弹窗关闭、不触发验证码也不提交 claim
    await app.setWelfareEnabled(false);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byKey(const ValueKey('welfare-check-confirm')), findsNothing);
    expect(captchaCalls, 0);
    expect(claimHits, 0);
  });

  test('边界保护：关闭福利总开关不误伤基础 Start Plan 余额直连查询', () async {
    final prefs = UiPrefs(storage: _MemStorage());
    await prefs.load();
    expect(prefs.welfareEnabled, isFalse);

    var balanceHits = 0;
    final startPlanClient = OfficialStartPlanDirectClient(
      httpGet: (_, _) async {
        balanceHits++;
        return const (
          statusCode: 200,
          body:
              '{"code":0,"data":{"server_time":1764550000,"plans":[{"user_plan_id":"up-1","plan_id":"start-plan","name":"Start Plan","status":"active"}],"balances":[{"user_plan_id":"up-1","plan_id":"start-plan","show_name":"GLM-5.3-Flash","total_units":100,"remaining_units":75,"used_units":25}]}}',
        );
      },
    );
    final snap = await startPlanClient.fetch(
      accountId: 'acc-1',
      jwt: 'jwt-1',
      force: true,
    );
    expect(balanceHits, 1);
    expect(extractStartPlanWindows(snap), hasLength(1));
  });

  testWidgets('关闭态英文与窄屏 320×640 @ 1.3x 零缺译零溢出', (tester) async {
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final app = AppState()..loaded = true;
    addTearDown(app.dispose);

    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(
          locale: L10n.flutterLocale,
          theme: buildAppTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.3),
            ),
            child: child!,
          ),
          home: const SettingsWelfarePage(),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Official welfare features are off'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(
          locale: L10n.flutterLocale,
          theme: buildAppTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.3),
            ),
            child: child!,
          ),
          home: const SettingsNotificationsPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('settings-notify-welfare')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.takeException(), isNull);
    expect(L10n.missingTranslations, isEmpty);
  });

  test('冷启动默认关→先开福利中心再切开启：动态绑定 notifyStore，通知检测正常工作', () async {
    final storage = _MemStorage();
    final prefs = UiPrefs(storage: storage);
    final accounts = AccountStore(storage: _MemStorage());
    final accId = await accounts.save(
      jwt: 'jwt-cold-on',
      provider: 'bigmodel',
      identity: 'acc-cold-on',
      setActive: true,
    );
    final backend = _FakeNotifyBackend();
    final notifyService = NotificationService(backend: backend);
    await notifyService.init();
    final welfareStore = WelfareNotifyStore.inMemory();

    final app = AppState(
      store: ProfileStore(storage: _MemStorage()),
      accountStore: accounts,
      uiPrefs: prefs,
      notifyService: notifyService,
      welfareNotifyStore: welfareStore,
    );
    addTearDown(app.dispose);
    app.notifyService = notifyService;

    // 1. 默认关闭下冷启动：不初始化 welfareNotifyStore
    await app.load();
    expect(app.uiPrefs.welfareEnabled, isFalse);
    expect(app.welfareNotifyStore, isNull);

    // 2. 在关闭态打开福利中心（此时 ensureWelfareCenter 先行创建，notifyStore 尚为 null）
    final realCenter = app.ensureWelfareCenter();
    expect(realCenter.isFeatureEnabled, isFalse);
    // 换成注入假网络 client 但保持与 AppState 相同的 notifyStoreProvider: () => app.welfareNotifyStore
    app.welfareCenter = WelfareCenterController(
      accountStore: accounts,
      notifyStoreProvider: () => app.welfareNotifyStore,
      startPlanClient: OfficialStartPlanDirectClient(
        httpGet: (_, _) async => const (
          statusCode: 200,
          body: '{"code":0,"data":{"plans":[],"balances":[]}}',
        ),
      ),
      clientBuilder: (_) async => _CountingMarketingClient(
        onTouchHit: () {},
        onClaimHit: () {},
      ),
      originProvider: () => Uri.parse('https://zcode.z.ai'),
      deviceMidProvider: () async => '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
      localeProvider: () => 'zh-CN',
      appVersionProvider: () async => '1.0.11-test',
      platformProvider: () => 'android',
      notifyServiceProvider: () => app.notifyService,
      featureEnabledProvider: () => app.uiPrefs.welfareEnabled,
      notifyEnabledProvider: () =>
          app.uiPrefs.welfareEnabled && app.uiPrefs.notifyWelfare,
    );

    // 3. 切开总开关：_initWelfare 初始化 welfareNotifyStore，控制器动态读到它并成功推送通知
    await app.setWelfareEnabled(true);
    // 通知链路（show → 记台账）是 fire-and-forget：等台账落地再断言。
    await _until(
      () => (welfareStore.recordFor(accId, 'cmp-pf7')?.notifyCount ?? 0) == 1,
      reason: '开启总开关后福利通知未走完 show → 记台账链路',
    );

    expect(app.welfareNotifyStore, same(welfareStore));
    expect(
      backend.shown,
      contains(NotificationService.welfareNotificationId),
      reason: '首次开启后动态绑定 notifyStore，应可正常发起福利通知',
    );
    expect(welfareStore.recordFor(accId, 'cmp-pf7')?.notifyCount, 1);
  });

  testWidgets('关闭总开关时，已打开的 MarketingCaptchaPage 自动退出并返回 null', (
    tester,
  ) async {
    MarketingCaptchaPage.debugDisableWebView = true;
    final prefs = UiPrefs(storage: _MemStorage());
    await prefs.setWelfareEnabled(true);
    final app = AppState(uiPrefs: prefs)..loaded = true;
    addTearDown(app.dispose);

    Object? popResult = 'not-popped';
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(
          navigatorKey: navKey,
          theme: buildAppTheme(),
          home: const Scaffold(body: Text('root')),
        ),
      ),
    );
    await tester.pump();

    unawaited(
      navKey.currentState!
          .push<MarketingCaptchaProof?>(
            MaterialPageRoute(
              builder: (_) => const MarketingCaptchaPage(
                config: MarketingCaptchaConfig(
                  region: 'cn',
                  prefix: 'p',
                  sceneId: 's',
                ),
                language: 'zh-CN',
              ),
            ),
          )
          .then((v) => popResult = v),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(MarketingCaptchaPage), findsOneWidget);

    await app.setWelfareEnabled(false);
    await tester.pumpAndSettle();
    expect(find.byType(MarketingCaptchaPage), findsNothing);
    expect(popResult, isNull);
  });

  test('关→开代际隔离：在飞领取异常/取消不得污染新代际状态或误标已领', () async {
    final accounts = AccountStore(storage: _MemStorage());
    final id = await accounts.save(
      jwt: 'jwt-gen',
      provider: 'bigmodel',
      identity: 'acc-gen',
      setActive: true,
    );
    final welfareStore = WelfareNotifyStore.inMemory();
    await welfareStore.load();

    var enabled = true;
    final oldClaimGate = Completer<void>();
    final oldClaimEntered = Completer<void>();
    var claimCall = 0;
    final newClaimGate = Completer<void>();
    final newClaimEntered = Completer<void>();

    final center = WelfareCenterController(
      accountStore: accounts,
      notifyStoreProvider: () => welfareStore,
      startPlanClient: OfficialStartPlanDirectClient(
        httpGet: (_, _) async => const (
          statusCode: 200,
          body: '{"code":0,"data":{"plans":[],"balances":[]}}',
        ),
      ),
      clientBuilder: (_) async => _GatedErrorMarketingClient(
        onClaim: () async {
          claimCall++;
          if (claimCall == 1) {
            oldClaimEntered.complete();
            await oldClaimGate.future;
            throw const MarketingClaimRejected(
              code: 500001,
              message: 'already claimed',
              httpStatus: 400,
            );
          }
          newClaimEntered.complete();
          await newClaimGate.future;
          return const MarketingClaimResult(
            success: true,
            code: 0,
            message: '',
            terminal: false,
            entitlements: [MarketingClaimEntitlement('e1', 'GLM-5.3-Flash')],
          );
        },
      ),
      originProvider: () => Uri.parse('https://zcode.z.ai'),
      deviceMidProvider: () async => '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
      localeProvider: () => 'zh-CN',
      appVersionProvider: () async => '1.0.11-test',
      platformProvider: () => 'android',
      featureEnabledProvider: () => enabled,
    );
    addTearDown(center.dispose);

    await center.refreshAll(forceBalance: true);
    final delivery = center.entries.single.delivery!;
    final oldFuture = center.claimForAccount(
      accountId: id,
      expectedDelivery: delivery,
      captchaLauncher: (_) async =>
          const MarketingCaptchaProof(verifyParam: 'p1', region: 'cn'),
    );
    // 等旧代际领取真正进入在飞段（卡在 claim 门上）再关→开。
    await oldClaimEntered.future;

    // 关闭再重新开启并启动新一轮领取
    enabled = false;
    center.resetForDisabled();
    enabled = true;
    await center.refreshAll(forceBalance: true);
    final newFuture = center.claimForAccount(
      accountId: id,
      expectedDelivery: center.entries.single.delivery!,
      captchaLauncher: (_) async =>
          const MarketingCaptchaProof(verifyParam: 'p2', region: 'cn'),
    );
    await newClaimEntered.future;
    expect(center.entries.single.claiming, isTrue);

    // 旧代际领取抛 terminal 错：不得标 markClaimed、不得清掉新代际 claiming
    oldClaimGate.complete();
    final oldRes = await oldFuture;
    expect(oldRes.cancelled, isTrue);
    expect(center.entries.single.claiming, isTrue, reason: '旧代际异常不得覆盖新代际 claiming');
    expect(welfareStore.recordFor(id, delivery.campaignId)?.claimed, isNot(isTrue));

    newClaimGate.complete();
    final newRes = await newFuture;
    expect(newRes.success, isTrue);
  });

  test('通知检查并发与关停：关→开绕过旧在飞任务，postWelfare 期间关闭立刻撤通知且不记台账', () async {
    final accounts = AccountStore(storage: _MemStorage());
    final accId = await accounts.save(
      jwt: 'jwt-n',
      provider: 'bigmodel',
      identity: 'acc-n',
      setActive: true,
    );
    final welfareStore = WelfareNotifyStore.inMemory();
    await welfareStore.load();

    final backend = _FakeNotifyBackend();
    final showGate = Completer<void>();
    final showStarted = Completer<void>();
    backend.showGate = showGate;
    backend.showStarted = showStarted;
    final notifyService = NotificationService(backend: backend);
    await notifyService.init();

    var enabled = true;
    final firstTouchGate = Completer<void>();
    final firstTouchEntered = Completer<void>();
    var touchCount = 0;

    final center = WelfareCenterController(
      accountStore: accounts,
      notifyStoreProvider: () => welfareStore,
      startPlanClient: OfficialStartPlanDirectClient(
        httpGet: (_, _) async => const (
          statusCode: 200,
          body: '{"code":0,"data":{"plans":[],"balances":[]}}',
        ),
      ),
      clientBuilder: (_) async => _GatedTouchMarketingClient(
        onTouch: () async {
          touchCount++;
          if (touchCount == 1) {
            firstTouchEntered.complete();
            await firstTouchGate.future;
          }
        },
      ),
      originProvider: () => Uri.parse('https://zcode.z.ai'),
      deviceMidProvider: () async => '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
      localeProvider: () => 'zh-CN',
      appVersionProvider: () async => '1.0.11-test',
      platformProvider: () => 'android',
      notifyServiceProvider: () => notifyService,
      featureEnabledProvider: () => enabled,
      notifyEnabledProvider: () => enabled,
    );
    addTearDown(center.dispose);

    // 1. 启动旧代际检查并卡在 touch；此时关闭再重开，新检查不得复用卡死的旧 future
    final staleCheck = center.checkAllAccountsForNotification(force: true);
    // 等旧代际检查真正卡在 touch 门上再关→开。
    await firstTouchEntered.future;
    enabled = false;
    center.resetForDisabled();
    enabled = true;

    final freshCheck = center.checkAllAccountsForNotification(force: true);
    await showStarted.future;
    expect(touchCount, 2, reason: '关→开后应启动新代际检查而非复用旧代际卡住的 future');

    // 2. 在 postWelfare(show) 进行中关闭总开关：完成后必须立刻 cancelWelfare 且不得 recordNotified
    enabled = false;
    center.resetForDisabled();
    showGate.complete();
    await freshCheck;
    firstTouchGate.complete();
    await staleCheck;

    expect(
      backend.cancelled,
      contains(NotificationService.welfareNotificationId),
      reason: 'postWelfare 期间关闭总开关后必须立刻撤销刚发出的通知',
    );
    expect(
      welfareStore.recordFor(accId, 'cmp-n')?.notifyCount ?? 0,
      0,
      reason: '关闭态丢弃的通知不得污染冷却台账',
    );
  });

  test('领取进行中触发 refreshAll：claiming 不被永久锁死且领取可正常收口', () async {
    final accounts = AccountStore(storage: _MemStorage());
    final id = await accounts.save(
      jwt: 'jwt-f4',
      provider: 'bigmodel',
      identity: 'acc-f4',
      setActive: true,
    );
    final welfareStore = WelfareNotifyStore.inMemory();
    await welfareStore.load();

    final claimGate = Completer<void>();
    final claimEntered = Completer<void>();
    final center = WelfareCenterController(
      accountStore: accounts,
      notifyStoreProvider: () => welfareStore,
      startPlanClient: OfficialStartPlanDirectClient(
        httpGet: (_, _) async => const (
          statusCode: 200,
          body: '{"code":0,"data":{"plans":[],"balances":[]}}',
        ),
      ),
      clientBuilder: (_) async => _GatedErrorMarketingClient(
        onClaim: () async {
          if (!claimEntered.isCompleted) claimEntered.complete();
          await claimGate.future;
          return const MarketingClaimResult(
            success: true,
            code: 0,
            message: '',
            terminal: false,
            entitlements: [MarketingClaimEntitlement('e1', 'GLM-5.3-Flash')],
          );
        },
      ),
      originProvider: () => Uri.parse('https://zcode.z.ai'),
      deviceMidProvider: () async => '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
      localeProvider: () => 'zh-CN',
      appVersionProvider: () async => '1.0.11-test',
      platformProvider: () => 'android',
      featureEnabledProvider: () => true,
    );
    addTearDown(center.dispose);

    await center.refreshAll(forceBalance: true);
    final delivery = center.entries.single.delivery!;
    final claimFuture = center.claimForAccount(
      accountId: id,
      expectedDelivery: delivery,
      captchaLauncher: (_) async =>
          const MarketingCaptchaProof(verifyParam: 'p-f4', region: 'cn'),
    );
    await claimEntered.future;
    expect(center.entries.single.claiming, isTrue);

    // 领取在飞期间触发并发 refreshAll（不应作废同 featureGen 的领取，也不得锁死 claiming）
    await center.refreshAll(forceBalance: false);
    expect(center.entries.single.claiming, isTrue);

    claimGate.complete();
    final res = await claimFuture;
    expect(res.success, isTrue);
    expect(
      center.entries.single.claiming,
      isFalse,
      reason: 'refreshAll 后领取收口必须把 claiming 复位为 false',
    );
  });

  test('关闭态已访问福利中心创建 welfareCenter 后删号：仍初始化台账并清理磁盘残留', () async {
    final prefs = UiPrefs(storage: _MemStorage());
    await prefs.load();
    final accounts = AccountStore(storage: _MemStorage());
    final accId = await accounts.save(
      jwt: 'jwt-f5',
      provider: 'bigmodel',
      identity: 'acc-f5',
      setActive: true,
    );
    final welfareStore = WelfareNotifyStore.inMemory();
    await welfareStore.load();
    welfareStore.ensureSeen(accId, 'cmp-leftover', 1764550000000);
    expect(welfareStore.recordFor(accId, 'cmp-leftover'), isNotNull);

    final app = AppState(
      store: ProfileStore(storage: _MemStorage()),
      accountStore: accounts,
      uiPrefs: prefs,
      welfareNotifyStore: welfareStore,
    );
    addTearDown(app.dispose);
    await app.load();
    expect(app.welfareNotifyStore, isNull, reason: '关闭态冷启动未加载 welfareNotifyStore');

    // 模拟用户在关闭态打开过福利中心页：welfareCenter != null 但 welfareNotifyStore == null
    app.ensureWelfareCenter();
    expect(app.welfareCenter, isNotNull);
    expect(app.welfareNotifyStore, isNull);

    await app.removeAccount(accId);
    // 删号触发的台账补初始化与清理是 fire-and-forget：等清理落地再断言。
    await _until(
      () =>
          app.welfareNotifyStore != null &&
          welfareStore.recordFor(accId, 'cmp-leftover') == null,
      reason: '删号后台账补初始化与清理未落地',
    );

    expect(
      app.welfareNotifyStore,
      same(welfareStore),
      reason: '删号时应补初始化 welfareNotifyStore 以清理本地台账',
    );
    expect(
      welfareStore.recordFor(accId, 'cmp-leftover'),
      isNull,
      reason: '已访问关闭态福利中心后删号不得遗留该账号台账',
    );
  });

  testWidgets('口算确认弹窗与验证码页退场期间关总开关：绝不双 pop 关闭下层页面', (
    tester,
  ) async {
    MarketingCaptchaPage.debugDisableWebView = true;
    final prefs = UiPrefs(storage: _MemStorage());
    await prefs.setWelfareEnabled(true);
    final welfareStore = WelfareNotifyStore.inMemory();
    final app = AppState(
      store: ProfileStore(storage: _MemStorage()),
      accountStore: AccountStore(storage: _MemStorage()),
      uiPrefs: prefs,
      welfareNotifyStore: welfareStore,
    )..loaded = true;
    addTearDown(app.dispose);

    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(
          navigatorKey: navKey,
          theme: buildAppTheme(),
          home: const Scaffold(body: Text('home-root')),
        ),
      ),
    );
    await tester.pump();

    // 先压一层中间页，验证退场期间关闭总开关不会把中间页误 pop 掉
    unawaited(
      navKey.currentState!.push<void>(
        MaterialPageRoute(
          builder: (_) => const Scaffold(body: Text('underlying-settings')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('underlying-settings'), findsOneWidget);

    // 1) 验证码页：用户点返回触发退场动画期间关闭总开关
    unawaited(
      navKey.currentState!.push<MarketingCaptchaProof?>(
        MaterialPageRoute(
          builder: (_) => const MarketingCaptchaPage(
            config: MarketingCaptchaConfig(
              region: 'cn',
              prefix: 'p',
              sceneId: 's',
            ),
            language: 'zh-CN',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MarketingCaptchaPage), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('marketing-captcha-back')));
    await tester.pump(const Duration(milliseconds: 20)); // 退场动画进行中
    await app.setWelfareEnabled(false);
    await tester.pumpAndSettle();
    expect(
      find.text('underlying-settings'),
      findsOneWidget,
      reason: '验证码页退场期间关闭总开关绝不得二次 pop 误关下层页面',
    );

    // 2) 重新开启后测口算弹窗：用户点取消触发退场动画期间关闭总开关
    await app.setWelfareEnabled(true, checkNotifications: false);
    unawaited(
      confirmWelfareClaimWithHumanCheck(
        navKey.currentContext!,
        accountDisplayName: 'acc-pop',
        rewardName: 'GLM 福利包',
        challengeBuilder: ({avoid}) => const WelfareArithmeticChallenge(
          left: 2,
          right: 3,
          operatorSymbol: '+',
          answer: 5,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('welfare-check-cancel')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('welfare-check-cancel')));
    await tester.pump(const Duration(milliseconds: 20));
    await app.setWelfareEnabled(false);
    await tester.pumpAndSettle();
    expect(
      find.text('underlying-settings'),
      findsOneWidget,
      reason: '口算弹窗退场期间关闭总开关绝不得二次 pop 误关下层页面',
    );
  });

  test('英文模式「重置 …」时间文案不再被 Reset {target} 规则遮蔽', () {
    L10n.resetForTest();
    L10n.setTestLocale('en-US');
    addTearDown(L10n.resetForTest);

    expect(tr('重置 明天 00:00'), startsWith('Resets '));
    expect(tr('重置 2 小时后'), startsWith('Resets '));
  });
}

class _GatedErrorMarketingClient extends MarketingApiClient {
  _GatedErrorMarketingClient({required this.onClaim})
    : super(
        origin: Uri.parse('https://zcode.z.ai'),
        jwtProvider: () async => 'jwt-gen',
        deviceMid: '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
      );

  final Future<MarketingClaimResult> Function() onClaim;

  @override
  Future<MarketingTouchSnapshot> touch() async => const MarketingTouchSnapshot(
    serverTimeMs: 1764550000000,
    language: 'zh-CN',
    deliveries: [
      MarketingDelivery(
        campaignId: 'cmp-gen',
        priority: 90,
        position: 'banner',
        title: '代际测试福利',
        buttonText: '领取',
        claimPlanId: 'plan-gen',
      ),
    ],
  );

  @override
  Future<MarketingCaptchaConfig> captchaConfig() async =>
      const MarketingCaptchaConfig(region: 'cn', prefix: 'p', sceneId: 's');

  @override
  Future<MarketingClaimResult> claim(
    String planId, {
    required String captchaVerifyParam,
    String? captchaRegion,
  }) => onClaim();

  @override
  Future<void> reportAction(String campaignId, {required bool confirm}) async {}

  @override
  void close() {}
}

class _GatedTouchMarketingClient extends MarketingApiClient {
  _GatedTouchMarketingClient({required this.onTouch})
    : super(
        origin: Uri.parse('https://zcode.z.ai'),
        jwtProvider: () async => 'jwt-n',
        deviceMid: '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
      );

  final Future<void> Function() onTouch;

  @override
  Future<MarketingTouchSnapshot> touch() async {
    await onTouch();
    return const MarketingTouchSnapshot(
      serverTimeMs: 1764550000000,
      language: 'zh-CN',
      deliveries: [
        MarketingDelivery(
          campaignId: 'cmp-n',
          priority: 90,
          position: 'banner',
          title: '通知并发福利',
          buttonText: '领取',
          claimPlanId: 'plan-n',
        ),
      ],
    );
  }

  @override
  void close() {}
}
