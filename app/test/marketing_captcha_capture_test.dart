import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/transport/marketing_client.dart';
import 'package:zpocket/ui/marketing_captcha_page.dart';

import 'real_font_snapshot.dart';

/// 验证页降级态（WebView 平台实现缺席）留证采集：真字体 3x 渲染到
/// 供人工目检；字体不可得的机器整体跳过。
/// 文字正确性由 marketing_captcha_page_test 的文本断言保证。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadRealFonts);
  MarketingCaptchaPage.debugDisableWebView = true;
  tearDownAll(() => MarketingCaptchaPage.debugDisableWebView = false);

  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets('captcha degraded ${brightness.name}', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: reviewTheme(brightness),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              padding: const EdgeInsets.only(top: 24, bottom: 24),
              viewPadding: const EdgeInsets.only(top: 24, bottom: 24),
            ),
            child: child!,
          ),
          home: RepaintBoundary(
            key: realFontShotKey,
            child: Navigator(
              pages: const [
                MaterialPage(child: Scaffold()),
                MaterialPage(
                  child: MarketingCaptchaPage(
                    config: MarketingCaptchaConfig(
                      region: 'cn',
                      prefix: 'no8xfe',
                      sceneId: '11xygtvd',
                    ),
                    language: 'zh-CN',
                  ),
                ),
              ],
              onDidRemovePage: (page) {},
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('安全验证不可用'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('marketing-captcha-back')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await snapWithRealFonts(tester, 'captcha-degraded-${brightness.name}');
    });
  }
}
