import 'dart:convert';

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
import 'package:zpocket/state/welfare_center_controller.dart';
import 'package:zpocket/state/welfare_notify_ledger.dart';
import 'package:zpocket/transport/marketing_client.dart';
import 'package:zpocket/transport/relay_v2.dart' show RelayV2AuthRequired;
import 'package:zpocket/ui/home_shell.dart';
import 'package:zpocket/ui/login_page.dart';
import 'package:zpocket/ui/settings_notifications_page.dart';
import 'package:zpocket/ui/settings_page.dart';
import 'package:zpocket/ui/settings_welfare_page.dart';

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

class _FakeNotifyBackend implements NotificationBackend {
  final List<int> cancelled = [];

  @override
  Future<bool> initialize() async => true;

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<bool?> checkPermission() async => true;

  @override
  Future<void> show(
    int id,
    String title,
    String body,
    String channel,
    String payload, {
    List<NotifyNotificationAction> actions = const [],
  }) async {}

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

class _StubMarketingApiClient extends MarketingApiClient {
  _StubMarketingApiClient({
    required this.accountId,
    required this.onTouch,
    required this.onClaim,
  }) : super(
         origin: Uri.parse('https://zcode.z.ai'),
         jwtProvider: () async => 'jwt-$accountId',
         deviceMid: '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
       );

  final String accountId;
  final Future<MarketingTouchSnapshot> Function(String accountId) onTouch;
  final Future<MarketingClaimResult> Function(String accountId, String planId)
  onClaim;

  @override
  Future<MarketingTouchSnapshot> touch() => onTouch(accountId);

  @override
  Future<MarketingCaptchaConfig> captchaConfig() async =>
      const MarketingCaptchaConfig(region: 'cn', prefix: 'p', sceneId: 's');

  @override
  Future<MarketingClaimResult> claim(
    String planId, {
    required String captchaVerifyParam,
    String? captchaRegion,
  }) => onClaim(accountId, planId);

  @override
  Future<void> reportAction(String campaignId, {required bool confirm}) async {}

  @override
  void close() {}
}

AppState _makeTestApp({
  required AccountStore accountStore,
  WelfareNotifyStore? welfareStore,
  NotificationService? notifyService,
  Future<MarketingTouchSnapshot> Function(String accountId)? onTouch,
  Future<MarketingClaimResult> Function(String accountId, String planId)?
  onClaim,
  Future<({int statusCode, String body})> Function(Uri uri, Map<String, String>)?
  balanceHttpGet,
}) {
  final app = AppState(
    accountStore: accountStore,
    notifyService: notifyService,
    welfareNotifyStore: welfareStore,
  )..loaded = true;
  app.uiPrefs.setWelfareEnabled(true);
  app.notifyService = notifyService;
  app.welfareNotifyStore = welfareStore;
  app.welfareCenter = WelfareCenterController(
    accountStore: accountStore,
    notifyStore: welfareStore,
    startPlanClient: OfficialStartPlanDirectClient(
      httpGet:
          balanceHttpGet ??
          (_, _) async => const (
            statusCode: 200,
            body: '{"code":0,"data":{"plans":[],"balances":[]}}',
          ),
    ),
    clientBuilder: (accId) async => _StubMarketingApiClient(
      accountId: accId,
      onTouch:
          onTouch ??
          (_) async => const MarketingTouchSnapshot(
            serverTimeMs: 1764550000000,
            language: 'zh-CN',
            deliveries: [],
          ),
      onClaim:
          onClaim ??
          (_, _) async => const MarketingClaimResult(
            success: true,
            code: 0,
            message: '',
            terminal: false,
            entitlements: [MarketingClaimEntitlement('e1', 'GLM-5.3-Flash')],
          ),
    ),
    notifyServiceProvider: () => app.notifyService,
    originProvider: () => Uri.parse('https://zcode.z.ai'),
    deviceMidProvider: () async => '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
    localeProvider: () => L10n.resolvedLocale,
    appVersionProvider: () async => '1.0.11-test',
    platformProvider: () => 'android',
  );
  return app;
}

MarketingTouchSnapshot _claimableSnapshot(
  String campaignId, {
  String title = '周末 GLM-5.3-Flash 3亿福利包',
  String desc = '夜间可用 3 亿 tokens，点按即可领取',
  String planId = 'plan-flash',
}) => MarketingTouchSnapshot(
  serverTimeMs: 1764550000000,
  language: 'zh-CN',
  deliveries: [
    MarketingDelivery(
      campaignId: campaignId,
      priority: 90,
      position: 'popup',
      title: title,
      description: desc,
      buttonText: '领取',
      claimPlanId: planId,
    ),
  ],
);

String _balanceJson({
  String planName = 'GLM-5.3-Flash 福利包',
  String bucketName = 'GLM-5.3-Flash · 3亿额度',
  double total = 300,
  double remaining = 240,
}) => jsonEncode({
  'code': 0,
  'data': {
    'server_time': 1764550000,
    'plans': [
      {
        'user_plan_id': 'up-1',
        'plan_id': 'start-plan',
        'name': planName,
        'status': 'active',
      },
    ],
    'balances': [
      {
        'user_plan_id': 'up-1',
        'plan_id': 'start-plan',
        'show_name': bucketName,
        'total_units': total,
        'remaining_units': remaining,
        'used_units': total - remaining,
      },
    ],
  },
});

void main() {
  tearDown(() {
    SettingsWelfarePage.debugCaptchaLauncher = null;
    SettingsWelfarePage.debugChallengeBuilder = null;
    L10n.resetForTest();
  });

  testWidgets('0 账号空态：无一键全领按钮，展示去登录入口', (tester) async {
    LoginPage.debugDisableWebView = true;
    addTearDown(() => LoginPage.debugDisableWebView = false);

    final accounts = AccountStore(storage: _MemStorage());
    final app = _makeTestApp(accountStore: accounts);
    addTearDown(app.dispose);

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

    expect(find.text('暂无已登录账号'), findsOneWidget);
    expect(find.byKey(const ValueKey('welfare-empty-login')), findsOneWidget);
    expect(find.textContaining('一键'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('welfare-empty-login')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(LoginPage), findsOneWidget);
  });

  testWidgets('1 账号无活动但有 Start Plan 余量：完整呈现余量与无活动提示', (tester) async {
    final accounts = AccountStore(storage: _MemStorage());
    final id = await accounts.save(
      jwt: 'jwt-1',
      provider: 'bigmodel',
      identity: 'acc-1',
      setActive: true,
    );
    await accounts.renameAccount(id, '主力工作号');

    final app = _makeTestApp(
      accountStore: accounts,
      balanceHttpGet: (_, _) async => (statusCode: 200, body: _balanceJson()),
    );
    addTearDown(app.dispose);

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

    expect(find.text('主力工作号'), findsOneWidget);
    expect(find.text('当前'), findsOneWidget);
    expect(find.text('GLM-5.3-Flash · 3亿额度'), findsOneWidget);
    expect(find.text('剩余 80%'), findsOneWidget);
    expect(find.text('当前暂无可领福利'), findsOneWidget);
  });

  testWidgets('多账号混合 + 算术口算校验全流程 + 忽略清除通知', (tester) async {
    LoginPage.debugDisableWebView = true;
    addTearDown(() => LoginPage.debugDisableWebView = false);

    final welfareStore = WelfareNotifyStore.inMemory();
    await welfareStore.load();
    final backend = _FakeNotifyBackend();
    final notifyService = NotificationService(backend: backend);
    await notifyService.init();

    final accounts = AccountStore(storage: _MemStorage());
    final id1 = await accounts.save(
      jwt: 'jwt-1',
      provider: 'bigmodel',
      identity: 'acc-1',
      setActive: true,
    );
    await accounts.renameAccount(id1, '号一·待领');
    final id2 = await accounts.save(
      jwt: 'jwt-2',
      provider: 'bigmodel',
      identity: 'acc-2',
      setActive: false,
    );
    await accounts.renameAccount(id2, '号二·待忽略');
    final id3 = await accounts.save(
      jwt: 'jwt-3',
      provider: 'bigmodel',
      identity: 'acc-3',
      setActive: false,
    );
    await accounts.renameAccount(id3, '号三·失效');
    final id4 = await accounts.save(
      jwt: 'jwt-4',
      provider: 'bigmodel',
      identity: 'acc-4',
      setActive: false,
    );
    await accounts.renameAccount(id4, '号四·失败');
    await accounts.setLastUsed(id1);

    var failAcc4 = true;
    var balanceAfterClaim = 240.0;
    final app = _makeTestApp(
      accountStore: accounts,
      welfareStore: welfareStore,
      notifyService: notifyService,
    );
    addTearDown(app.dispose);

    // 为 id3 注入真正的 RelayV2AuthRequired（authRequired -> 去重新登录），id4 注入瞬态失败
    app.welfareCenter?.dispose();
    app.welfareCenter = WelfareCenterController(
      accountStore: accounts,
      notifyStore: welfareStore,
      notifyServiceProvider: () => app.notifyService,
      startPlanClient: OfficialStartPlanDirectClient(
        httpGet: (_, headers) async {
          if (headers['Authorization'] == 'Bearer jwt-1') {
            return (
              statusCode: 200,
              body: _balanceJson(remaining: balanceAfterClaim),
            );
          }
          if (headers['Authorization'] == 'Bearer jwt-3') {
            return const (statusCode: 401, body: '{}');
          }
          return const (
            statusCode: 200,
            body: '{"code":0,"data":{"plans":[],"balances":[]}}',
          );
        },
      ),
      clientBuilder: (accId) async => _StubMarketingApiClient(
        accountId: accId,
        onTouch: (id) async {
          if (id == id1) {
            return _claimableSnapshot('cmp-1', title: 'Flash 夜间福利包');
          }
          if (id == id2) {
            return _claimableSnapshot('cmp-2', title: '第二账号专属福利');
          }
          if (id == id3) {
            throw const RelayV2AuthRequired();
          }
          if (failAcc4) {
            throw const MarketingUnavailable('network', retryable: true);
          }
          return const MarketingTouchSnapshot(
            serverTimeMs: 1764550000000,
            language: 'zh-CN',
            deliveries: [],
          );
        },
        onClaim: (_, _) async {
          balanceAfterClaim = 300.0;
          return const MarketingClaimResult(
            success: true,
            code: 0,
            message: '',
            terminal: false,
            entitlements: [MarketingClaimEntitlement('e1', 'GLM-5.3-Flash 3亿')],
          );
        },
      ),
      originProvider: () => Uri.parse('https://zcode.z.ai'),
      deviceMidProvider: () async => '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
      localeProvider: () => 'zh-CN',
      appVersionProvider: () async => '1.0.11-test',
      platformProvider: () => 'android',
    );

    var questionSeq = 0;
    SettingsWelfarePage.debugChallengeBuilder = ({avoid}) {
      questionSeq++;
      return questionSeq == 1
          ? const WelfareArithmeticChallenge(
              left: 7,
              right: 8,
              operatorSymbol: '+',
              answer: 15,
            )
          : const WelfareArithmeticChallenge(
              left: 24,
              right: 6,
              operatorSymbol: '÷',
              answer: 4,
            );
    };
    var captchaCalled = 0;
    SettingsWelfarePage.debugCaptchaLauncher = (_, _) async {
      captchaCalled++;
      return const MarketingCaptchaProof(verifyParam: 'proof-1', region: 'cn');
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

    // 多账号混合展示 & 无一键全领按钮
    expect(find.text('号一·待领'), findsOneWidget);
    expect(find.text('号二·待忽略'), findsOneWidget);
    expect(find.text('号三·失效'), findsOneWidget);
    expect(find.text('号四·失败'), findsOneWidget);
    expect(find.textContaining('一键'), findsNothing);
    expect(find.byKey(ValueKey('welfare-relogin-$id3')), findsOneWidget);
    expect(find.byKey(ValueKey('welfare-retry-$id4')), findsOneWidget);

    // 点号四重试并转正常
    failAcc4 = false;
    await tester.ensureVisible(find.byKey(ValueKey('welfare-retry-$id4')));
    await tester.tap(find.byKey(ValueKey('welfare-retry-$id4')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byKey(ValueKey('welfare-retry-$id4')), findsNothing);

    // 1) 滚动回号一，点领取 -> 弹出口算确认弹窗
    await tester.ensureVisible(find.byKey(ValueKey('welfare-claim-$id1')));
    await tester.tap(find.byKey(ValueKey('welfare-claim-$id1')));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(
      find.text('确认以账号「号一·待领」领取「Flash 夜间福利包」'),
      findsOneWidget,
    );
    expect(find.text('7 + 8 = ?'), findsOneWidget);
    final confirmBtn = tester.widget<FilledButton>(
      find.byKey(const ValueKey('welfare-check-confirm')),
    );
    expect(confirmBtn.onPressed, isNull, reason: '未通过口算前确认按钮必须禁用');

    // 2) 点「换一题」换为 24 ÷ 6 = ?
    await tester.tap(find.byKey(const ValueKey('welfare-check-refresh')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('24 ÷ 6 = ?'), findsOneWidget);

    // 3) 输错答案看到提示且确认仍禁用
    await tester.enterText(
      find.byKey(const ValueKey('welfare-check-answer')),
      '9',
    );
    await tester.pump();
    expect(find.text('答案不正确，请重新计算或换一题'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('welfare-check-confirm')),
          )
          .onPressed,
      isNull,
    );

    // 4) 输入正确答案 4 -> 解锁并走验证码缝完成领取
    await tester.enterText(
      find.byKey(const ValueKey('welfare-check-answer')),
      '4',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('welfare-check-confirm')));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(captchaCalled, 1);
    expect(
      find.descendant(
        of: find.byKey(ValueKey('welfare-account-$id1')),
        matching: find.text('已领取：GLM-5.3-Flash 3亿'),
      ),
      findsOneWidget,
    );
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('剩余 100%'), findsOneWidget);
    expect(welfareStore.recordFor(id1, 'cmp-1')?.claimed, isTrue);

    // 5) 点号二「忽略本次活动」-> 记账且彻底清空通知栏 900（所有其余活动已领或非待领）
    await tester.ensureVisible(find.byKey(ValueKey('welfare-dismiss-$id2')));
    await tester.tap(find.byKey(ValueKey('welfare-dismiss-$id2')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(welfareStore.recordFor(id2, 'cmp-2')?.dismissed, isTrue);
    expect(
      backend.cancelled,
      contains(NotificationService.welfareNotificationId),
    );
  });

  testWidgets('10 账号体量滚动（volume-10-accounts）零溢出', (tester) async {
    final accounts = AccountStore(storage: _MemStorage());
    for (var i = 0; i < 10; i++) {
      final id = await accounts.save(
        jwt: 'jwt-$i',
        provider: 'bigmodel',
        identity: 'vol-$i',
        setActive: i == 0,
      );
      await accounts.renameAccount(id, '体量账号 #${i + 1}');
    }
    final app = _makeTestApp(
      accountStore: accounts,
      onTouch: (accId) async =>
          _claimableSnapshot('cmp-$accId', title: '活动 $accId'),
      balanceHttpGet: (_, _) async => (statusCode: 200, body: _balanceJson()),
    );
    addTearDown(app.dispose);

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

    expect(find.text('体量账号 #1'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('体量账号 #10'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('体量账号 #10'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('通知点击（openWelfareFromNotification）从 HomeShell 直达福利中心且不重复入栈', (
    tester,
  ) async {
    final accounts = AccountStore(storage: _MemStorage());
    final app = _makeTestApp(accountStore: accounts);
    addTearDown(app.dispose);

    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const HomeShell(),
        ),
      ),
    );
    await tester.pump();

    app.openWelfareFromNotification();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(SettingsWelfarePage), findsOneWidget);
    expect(SettingsWelfarePage.isRouteOpen, isTrue);

    // 再次通知点击不得叠加第二层 SettingsWelfarePage
    app.openWelfareFromNotification();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(SettingsWelfarePage), findsOneWidget);
  });

  testWidgets('英文 + 320×640 @ 1.3x 窄屏大字号 + 口算弹窗 + 840dp 宽屏零溢出零缺译', (
    tester,
  ) async {
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;

    final accounts = AccountStore(storage: _MemStorage());
    final id = await accounts.save(
      jwt: 'jwt-en',
      provider: 'bigmodel',
      identity: 'en-1',
      setActive: true,
    );
    await accounts.renameAccount(id, 'Work Account With A Very Long Label');

    final app = _makeTestApp(
      accountStore: accounts,
      onTouch: (_) async => _claimableSnapshot(
        'cmp-en',
        title: 'Weekend GLM-5.3-Flash Pack',
        desc: 'Extra 300M tokens quota for active accounts',
      ),
      balanceHttpGet: (_, _) async => (statusCode: 200, body: _balanceJson()),
    );
    addTearDown(app.dispose);

    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SettingsWelfarePage.debugChallengeBuilder = ({avoid}) =>
        const WelfareArithmeticChallenge(
          left: 12,
          right: 4,
          operatorSymbol: '÷',
          answer: 3,
        );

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
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Welfare Center'), findsOneWidget);

    // 窄屏 1.3x 下先滚入可视区再点开算术弹窗
    await tester.ensureVisible(find.byKey(ValueKey('welfare-claim-$id')));
    await tester.tap(find.byKey(ValueKey('welfare-claim-$id')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.enterText(
      find.byKey(const ValueKey('welfare-check-answer')),
      '1',
    );
    await tester.pump();
    expect(find.text('12 ÷ 4 = ?'), findsOneWidget);
    expect(L10n.missingTranslations, isEmpty);
    await tester.tap(find.byKey(const ValueKey('welfare-check-cancel')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    // 切到宽屏 840×900 验证居中限宽 660dp
    tester.view.physicalSize = const Size(840, 900);
    await tester.pumpAndSettle();
    final cardBox = tester.getSize(find.byKey(ValueKey('welfare-account-$id')));
    expect(cardBox.width, lessThanOrEqualTo(660.1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('设置页福利中心入口跳转与设置→通知「官方福利提醒」开关持久化', (tester) async {
    final accounts = AccountStore(storage: _MemStorage());
    final backend = _FakeNotifyBackend();
    final notifyService = NotificationService(backend: backend);
    await notifyService.init();
    final app = _makeTestApp(
      accountStore: accounts,
      notifyService: notifyService,
    );
    addTearDown(app.dispose);

    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(theme: buildAppTheme(), home: const SettingsPage()),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('settings-welfare')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('settings-welfare')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(SettingsWelfarePage), findsOneWidget);
    Navigator.of(tester.element(find.byType(SettingsWelfarePage))).pop();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('settings-notifications')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('settings-notifications')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(SettingsNotificationsPage), findsOneWidget);
    final toggle = find.byKey(const ValueKey('settings-notify-welfare'));
    await tester.ensureVisible(toggle);
    expect(app.uiPrefs.notifyWelfare, isTrue);
    await tester.tap(toggle);
    await tester.pump();
    expect(app.uiPrefs.notifyWelfare, isFalse);
    expect(
      backend.cancelled,
      contains(NotificationService.welfareNotificationId),
    );
  });
}
