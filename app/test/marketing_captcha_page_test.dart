import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/transport/marketing_client.dart';
import 'package:zpocket/ui/marketing_captcha_page.dart';

void main() {
  const config = MarketingCaptchaConfig(
    region: 'cn',
    prefix: 'no8xfe',
    sceneId: '11xygtvd',
  );

  test('验证码宿主页：官方 SDK/场景参数/无感与可见分支/CSP 均在', () {
    final html = buildMarketingCaptchaHtml(
      config,
      language: 'zh-CN',
      verifyingText: '正在进行安全验证…',
      background: const Color(0xff000000),
      foreground: const Color(0xffffffff),
    );
    expect(
      html,
      contains(
        'https://o.alicdn.com/captcha-frontend/aliyunCaptcha/AliyunCaptcha.js',
      ),
    );
    expect(html, contains('SceneId:"11xygtvd"'));
    expect(html, contains('region:"cn"'));
    expect(html, contains('prefix:"no8xfe"'));
    expect(html, contains('startTracelessVerification'));
    expect(html, contains('success:succeed,fail:failed'));
    expect(html, contains('language:"cn"'));
    expect(html, contains("script-src 'unsafe-inline' 'unsafe-eval'"));
    expect(html, contains("default-src 'none'"));
    expect(html, contains("form-action 'none'"));
    expect(html, contains("connect-src data: blob: https://*.aliyuncs.com"));
    expect(html, isNot(contains('zcodejwttoken')));
    expect(html, isNot(contains('baseUrl:https://zcode.z.ai')));
    final english = buildMarketingCaptchaHtml(
      config,
      language: 'en-US',
      verifyingText: 'Verifying…',
      background: const Color(0xff000000),
      foreground: const Color(0xffffffff),
    );
    expect(english, contains('language:"en"'));
  });

  test('CSP：connect-src 放行 data:/blob:（真机实证 SDK 会 fetch data: 图片）', () {
    final html = buildMarketingCaptchaHtml(
      config,
      language: 'zh-CN',
      verifyingText: '正在进行安全验证…',
      background: const Color(0xff000000),
      foreground: const Color(0xffffffff),
    );
    expect(
      html,
      contains(
        "connect-src data: blob: https://*.aliyuncs.com https://*.alicdn.com",
      ),
    );
    expect(html, contains("default-src 'none'"));
    expect(html, contains("base-uri 'none'"));
  });

  test('验证码宿主页主框架导航：仅本地内部协议，http(s) 跳转全拦', () {
    expect(
      isMarketingCaptchaNavigationAllowed(Uri.parse('about:blank')),
      isTrue,
    );
    expect(
      isMarketingCaptchaNavigationAllowed(Uri.parse('blob:local')),
      isTrue,
    );
    expect(
      isMarketingCaptchaNavigationAllowed(Uri.parse('data:text/html,x')),
      isTrue,
    );
    expect(
      isMarketingCaptchaNavigationAllowed(Uri.parse('https://zcode.z.ai')),
      isFalse,
    );
    expect(
      isMarketingCaptchaNavigationAllowed(Uri.parse('https://o.alicdn.com')),
      isFalse,
    );
    expect(isMarketingCaptchaNavigationAllowed(null), isFalse);
  });

  testWidgets('无 WebView 平台实现时显示人话降级，不创建控制器', (tester) async {
    MarketingCaptchaPage.debugDisableWebView = true;
    addTearDown(() => MarketingCaptchaPage.debugDisableWebView = false);
    await tester.pumpWidget(
      const MaterialApp(
        home: MarketingCaptchaPage(config: config, language: 'zh-CN'),
      ),
    );
    expect(find.text('安全验证'), findsOneWidget);
    expect(find.text('安全验证不可用'), findsOneWidget);
    expect(find.text('当前设备无法打开网页组件，请返回后重试。'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('marketing-captcha-back')),
      findsOneWidget,
    );
    expect(find.byType(WebViewWidget), findsNothing);
  });

  testWidgets('英文 320dp+1.3 大字号：降级文案/返回可达且不溢出', (tester) async {
    MarketingCaptchaPage.debugDisableWebView = true;
    L10n.resetForTest();
    L10n.setTestLocale('en-US');
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      MarketingCaptchaPage.debugDisableWebView = false;
      L10n.resetForTest();
      tester.view.reset();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.3)),
          child: child!,
        ),
        home: const MarketingCaptchaPage(config: config, language: 'en-US'),
      ),
    );
    expect(find.text('Security verification unavailable'), findsOneWidget);
    expect(
      find.text(
        'This device cannot open the web component. Go back and try again.',
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('marketing-captcha-back')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  test('诊断日志净化：令牌/证明打码、网址保留主机与路径、超长截断', () {
    // 短消息原样保留。
    expect(redactCaptchaLog('SDK 就绪'), 'SDK 就绪');
    // 长串（JWT 三段整体/纯 base64）打码——证明材料不进日志。
    expect(
      redactCaptchaLog(
        'Authorization: Bearer '
        'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.'
        'eyJzdWIiOiIxMjM0NTY3ODkwIn0.'
        'eyJzaWciOiJhYmNkZWZnaGlqa2xtbm9wIn0',
      ),
      'Authorization: Bearer <redacted>',
    );
    expect(redactCaptchaLog('proof ${'A' * 120}'), 'proof <redacted>');
    // 键值形态：键保留、值打码（值本身不足 40 字符也打）。
    expect(
      redactCaptchaLog('{"captchaVerifyParam":"abc.def","x":1}'),
      '{"captchaVerifyParam":"<redacted>","x":1}',
    );
    // 网址：保留协议+主机+路径（诊断 CSP/加载问题所需），查询串丢弃。
    expect(
      redactCaptchaLog(
        'Refused to connect to '
        'https://captcha-open.cn-shanghai.aliyuncs.com/verify'
        '?token=${'B' * 80}&x=1',
      ),
      'Refused to connect to '
      'https://captcha-open.cn-shanghai.aliyuncs.com/verify',
    );
    // 超长消息（由短词组成、无长串可打码）截断到 300 字符。
    final long = redactCaptchaLog(('word ' * 100).trimRight());
    expect(long.length, 301);
    expect(long.endsWith('…'), isTrue);
  });
}
