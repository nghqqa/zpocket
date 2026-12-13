// 真字体渲染采集：设置「福利中心」与口算确认框、通知开关（供独立 Visual 审查）。
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/official_account_quota.dart';
import 'package:zpocket/core/welfare_human_check.dart';
import 'package:zpocket/state/account_store.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/ui_prefs.dart';
import 'package:zpocket/state/welfare_center_controller.dart';
import 'package:zpocket/transport/marketing_client.dart';
import 'package:zpocket/transport/relay_v2.dart' show RelayV2AuthRequired;
import 'package:zpocket/ui/settings_notifications_page.dart';
import 'package:zpocket/ui/settings_page.dart';
import 'package:zpocket/ui/settings_welfare_page.dart';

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
  }) async {
    data.remove(key);
  }
}

class _StubClient extends MarketingApiClient {
  _StubClient(this.accountId)
    : super(
        origin: Uri.parse('https://zcode.z.ai'),
        jwtProvider: () async => 'jwt-$accountId',
        deviceMid: '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
      );

  final String accountId;

  @override
  Future<MarketingTouchSnapshot> touch() async {
    if (accountId == 'acc-claim') {
      return const MarketingTouchSnapshot(
        serverTimeMs: 1764550000000,
        language: 'zh-CN',
        deliveries: [
          MarketingDelivery(
            campaignId: 'cmp-flash',
            priority: 90,
            position: 'popup',
            title: '周末 GLM-5.3-Flash 3亿福利包',
            description: '夜间 3 亿 tokens 专项额度，核对账号后可手动领取',
            buttonText: '立即领取',
            claimPlanId: 'plan-flash',
          ),
        ],
      );
    }
    if (accountId == 'acc-auth') {
      throw const RelayV2AuthRequired();
    }
    if (accountId == 'acc-fail') {
      throw const MarketingUnavailable('network');
    }
    return const MarketingTouchSnapshot(
      serverTimeMs: 1764550000000,
      language: 'zh-CN',
      deliveries: [],
    );
  }

  @override
  void close() {}
}

Future<AppState> _seedWelfareApp({
  int volumeCount = 0,
  bool cleanOnly = false,
}) async {
  final accounts = AccountStore(storage: _MemStorage());
  if (volumeCount > 0) {
    for (var i = 0; i < volumeCount; i++) {
      final id = await accounts.save(
        jwt: 'jwt-v$i',
        provider: 'bigmodel',
        identity: 'vol-$i',
        setActive: i == 0,
      );
      await accounts.renameAccount(id, '个人账号 #${i + 1}');
    }
  } else {
    final id1 = await accounts.save(
      jwt: 'jwt-1',
      provider: 'bigmodel',
      identity: 'acc-claim',
      setActive: true,
    );
    await accounts.renameAccount(id1, '主力工作号');
    final id2 = await accounts.save(
      jwt: 'jwt-2',
      provider: 'bigmodel',
      identity: 'acc-none',
      setActive: false,
    );
    await accounts.renameAccount(id2, '备用小号');
    if (!cleanOnly) {
      final id3 = await accounts.save(
        jwt: 'jwt-3',
        provider: 'bigmodel',
        identity: 'acc-auth',
        setActive: false,
      );
      await accounts.renameAccount(id3, '过期账号');
      final id4 = await accounts.save(
        jwt: 'jwt-4',
        provider: 'bigmodel',
        identity: 'acc-fail',
        setActive: false,
      );
      await accounts.renameAccount(id4, '离线网络号');
    }
  }

  final prefs = UiPrefs(storage: _MemStorage());
  await prefs.setWelfareEnabled(true);
  final app = AppState(accountStore: accounts, uiPrefs: prefs)..loaded = true;
  app.welfareCenter = WelfareCenterController(
    accountStore: accounts,
    startPlanClient: OfficialStartPlanDirectClient(
      httpGet: (_, headers) async {
        final auth = headers['Authorization'] ?? '';
        if (auth == 'Bearer jwt-3') {
          return const (statusCode: 401, body: '{}');
        }
        if (auth == 'Bearer jwt-1' || auth.startsWith('Bearer jwt-v')) {
          return (
            statusCode: 200,
            body: jsonEncode({
              'code': 0,
              'data': {
                'server_time': 1764550000,
                'plans': [
                  {
                    'user_plan_id': 'up-1',
                    'plan_id': 'start-plan',
                    'name': 'Start Plan 福利包',
                    'status': 'active',
                  },
                ],
                'balances': [
                  {
                    'user_plan_id': 'up-1',
                    'plan_id': 'start-plan',
                    'show_name': 'GLM-5.3-Flash 3亿额度',
                    'total_units': 300,
                    'remaining_units': 240,
                    'used_units': 60,
                    'expires_at': 1765154800,
                  },
                ],
              },
            }),
          );
        }
        return const (
          statusCode: 200,
          body: '{"code":0,"data":{"plans":[],"balances":[]}}',
        );
      },
    ),
    clientBuilder: (id) async => _StubClient(id),
    originProvider: () => Uri.parse('https://zcode.z.ai'),
    deviceMidProvider: () async => '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
    localeProvider: () => L10n.resolvedLocale,
    appVersionProvider: () async => '1.0.11-capture',
    platformProvider: () => 'android',
  );
  return app;
}

Widget _wrap(AppState app, Brightness brightness, Widget child, {double scale = 1.0}) {
  return AppStateScope(
    app: app,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: L10n.flutterLocale,
      theme: reviewTheme(brightness),
      builder: (context, inner) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: RepaintBoundary(key: realFontShotKey, child: inner!),
      ),
      home: child,
    ),
  );
}

void main() {
  setUpAll(loadRealFonts);
  tearDown(() {
    SettingsWelfarePage.debugChallengeBuilder = null;
    L10n.resetForTest();
  });

  for (final b in [Brightness.light, Brightness.dark]) {
    final tag = b == Brightness.dark ? 'dark' : 'light';
    testWidgets('采集·福利中心多账号（$tag）', (tester) async {
      tester.view.physicalSize = const Size(375, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final app = await _seedWelfareApp();
      addTearDown(app.dispose);
      await tester.pumpWidget(_wrap(app, b, const SettingsWelfarePage()));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      await snapWithRealFonts(tester, 'welfare-multi-$tag');
    });

    testWidgets('采集·福利中心干净版（$tag·更新说明配图）', (tester) async {
      tester.view.physicalSize = const Size(375, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final app = await _seedWelfareApp(cleanOnly: true);
      addTearDown(app.dispose);
      await tester.pumpWidget(_wrap(app, b, const SettingsWelfarePage()));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(tester.takeException(), isNull);
      await snapWithRealFonts(tester, 'welfare-clean-$tag');
    });

    testWidgets('采集·口算真人确认弹窗（$tag）', (tester) async {
      tester.view.physicalSize = const Size(375, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SettingsWelfarePage.debugChallengeBuilder = ({avoid}) =>
          const WelfareArithmeticChallenge(
            left: 18,
            right: 6,
            operatorSymbol: '÷',
            answer: 3,
          );
      final app = await _seedWelfareApp();
      addTearDown(app.dispose);
      await tester.pumpWidget(_wrap(app, b, const SettingsWelfarePage()));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      final claimBtn = find.byKey(const ValueKey('welfare-claim-acc-claim'));
      await tester.ensureVisible(claimBtn);
      await tester.pump();
      await tester.tap(claimBtn);
      await tester.pumpAndSettle();
      expect(find.text('18 ÷ 6 = ?'), findsOneWidget);
      await snapWithRealFonts(tester, 'welfare-human-check-$tag');
    });
  }

  testWidgets('采集·福利中心窄屏 320×640 @ 1.3x', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final app = await _seedWelfareApp();
    addTearDown(app.dispose);
    await tester.pumpWidget(
      _wrap(app, Brightness.light, const SettingsWelfarePage(), scale: 1.3),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    await snapWithRealFonts(tester, 'welfare-narrow-320-13x');
  });

  testWidgets('采集·福利中心英文界面', (tester) async {
    L10n.setTestLocale('en-US');
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final app = await _seedWelfareApp();
    addTearDown(app.dispose);
    await tester.pumpWidget(
      _wrap(app, Brightness.light, const SettingsWelfarePage()),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    await snapWithRealFonts(tester, 'welfare-en');
  });

  testWidgets('采集·福利中心 10 账号体量', (tester) async {
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final app = await _seedWelfareApp(volumeCount: 10);
    addTearDown(app.dispose);
    await tester.pumpWidget(
      _wrap(app, Brightness.light, const SettingsWelfarePage()),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.scrollUntilVisible(
      find.text('个人账号 #10'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await snapWithRealFonts(tester, 'welfare-volume-10');
  });

  testWidgets('采集·福利中心宽屏 840dp', (tester) async {
    tester.view.physicalSize = const Size(840, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final app = await _seedWelfareApp();
    addTearDown(app.dispose);
    await tester.pumpWidget(
      _wrap(app, Brightness.light, const SettingsWelfarePage()),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    await snapWithRealFonts(tester, 'welfare-wide-840');
  });

  testWidgets('采集·福利中心默认关闭态（浅/深/英文）', (tester) async {
    for (final b in [Brightness.light, Brightness.dark]) {
      final tag = b == Brightness.dark ? 'dark' : 'light';
      tester.view.physicalSize = const Size(375, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final app = AppState()..loaded = true;
      addTearDown(app.dispose);
      await tester.pumpWidget(_wrap(app, b, const SettingsWelfarePage()));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.takeException(), isNull);
      await snapWithRealFonts(tester, 'welfare-disabled-$tag');
    }

    L10n.setTestLocale('en-US');
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final enApp = AppState()..loaded = true;
    addTearDown(enApp.dispose);
    await tester.pumpWidget(
      _wrap(enApp, Brightness.light, const SettingsWelfarePage()),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(tester, 'welfare-disabled-en');
  });

  testWidgets('采集·设置一级页（含福利中心未开启摘要，浅/深）', (tester) async {
    for (final b in [Brightness.light, Brightness.dark]) {
      final tag = b == Brightness.dark ? 'dark' : 'light';
      tester.view.physicalSize = const Size(375, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final app = AppState()..loaded = true;
      addTearDown(app.dispose);
      await tester.pumpWidget(_wrap(app, b, const SettingsPage()));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.takeException(), isNull);
      await snapWithRealFonts(tester, 'settings-welfare-off-$tag');
    }
  });

  testWidgets('采集·设置-通知页（总开关关闭时官方福利提醒禁用态）', (tester) async {
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final app = AppState()..loaded = true;
    addTearDown(app.dispose);
    await tester.pumpWidget(
      _wrap(app, Brightness.light, const SettingsNotificationsPage()),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await snapWithRealFonts(
      tester,
      'welfare-notifications-settings-disabled-light',
    );
  });

  testWidgets('采集·设置-通知页（含官方福利提醒开关）', (tester) async {
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = UiPrefs(storage: _MemStorage());
    await prefs.setWelfareEnabled(true);
    final app = AppState(uiPrefs: prefs)..loaded = true;
    addTearDown(app.dispose);
    await tester.pumpWidget(
      _wrap(app, Brightness.light, const SettingsNotificationsPage()),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await snapWithRealFonts(tester, 'welfare-notifications-settings-light');
  });
}
