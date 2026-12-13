// 真字体渲染采集：首页福利提醒卡（浅/深），供人工目检。
// 游览/金样管线用的是方块字，文字层不可签收；本文件在字体可得的机器上
// 加载系统中日韩字体渲成 PNG，字体不可得（CI）时整体跳过采集、断言照常。
// 必须与含真实网络请求的测试分文件：testWidgets 一旦初始化测试绑定，
// 整个测试文件里的 HttpClient 都会被替换成恒回 400 的假客户端。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/marketing_controller.dart';
import 'package:zpocket/transport/marketing_client.dart';
import 'package:zpocket/ui/marketing_claim_card.dart';

import 'real_font_snapshot.dart';

void main() {
  setUpAll(loadRealFonts);
  for (final brightness in [Brightness.light, Brightness.dark]) {
    final tag = brightness == Brightness.dark ? 'dark' : 'light';
    testWidgets('渲染·福利提醒卡（$tag）', (tester) async {
      tester.view.physicalSize = const Size(375, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final app = AppState()..loaded = true;
      app.uiPrefs.setWelfareEnabled(true);
      app.marketing = _SeededController();
      await tester.pumpWidget(
        RepaintBoundary(
          key: realFontShotKey,
          child: AppStateScope(
            app: app,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: reviewTheme(brightness),
              home: Scaffold(
                body: Column(children: const [MarketingClaimCard()]),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('官方福利'), findsOneWidget);
      expect(find.text('领取您的专属福利'), findsOneWidget);
      expect(find.text('领取'), findsOneWidget);
      expect(
        find.textContaining('归属账号：个人号', findRichText: true),
        findsOneWidget,
        reason: '卡面写明归属账号',
      );
      expect(tester.takeException(), isNull);
      await snapWithRealFonts(tester, 'marketing-claim-card-$tag');
    });
  }

  testWidgets('渲染·福利提醒卡（英文·归属账号行）', (tester) async {
    L10n.setTestLocale('en-US');
    addTearDown(L10n.resetForTest);
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final app = AppState()..loaded = true;
    app.uiPrefs.setWelfareEnabled(true);
    app.marketing = _SeededController();
    await tester.pumpWidget(
      RepaintBoundary(
        key: realFontShotKey,
        child: AppStateScope(
          app: app,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: reviewTheme(Brightness.light),
            home: Scaffold(
              body: Column(children: const [MarketingClaimCard()]),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Account: 个人号', findRichText: true),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(tester, 'marketing-claim-card-en');
  });
}

/// 提醒卡渲染夹具：播种一条投放，拉取 no-op，归属账号行有显示名。
class _SeededController extends MarketingController {
  _SeededController()
    : super(
        accountIdProvider: () async => 'acc-test',
        accountLabelProvider: (id) async => '个人号',
        jwtProvider: (id) async => 'jwt',
        deviceMidProvider: () async => 'mid',
        localeProvider: () => 'zh-CN',
        appVersionProvider: () async => '0',
        platformProvider: () => 'android',
        originProvider: () => Uri.parse('https://zcode.z.ai'),
      ) {
    card = const MarketingCard(
      accountId: 'acc-test',
      delivery: MarketingDelivery(
        campaignId: 'cmp-seed',
        priority: 80,
        position: 'banner',
        claimPlanId: 'plan-seed',
      ),
    );
  }

  // 夹具直接播种卡、不经拉取，归属名由这里给出。
  @override
  String? get cardAccountLabel => '个人号';

  @override
  Future<void> ensurePulled() async {}
}
