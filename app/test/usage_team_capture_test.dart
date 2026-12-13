// 真字体渲染采集：用量页错误态的档位切换行（个人套餐／团队套餐／Start Plan
// 三枚 chip，中文与英文）。供人工目检（游览管线是方块字）。
// 字体不可得（CI）时整体跳过采集、断言照常。
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/transport/companion_client.dart' show BridgeSession;
import 'package:zpocket/ui/usage_page.dart';

import 'real_font_snapshot.dart';

/// 纯 Start Plan 账号、未连接电脑：bridge=null → 额度查询走「未连接电脑」
/// 快速错误路径，页面落在错误态——档位切换行此时必须仍在。
class _StartPlanApp extends AppState {
  @override
  bool get loaded => true;

  @override
  BridgeSession? get bridge => null;
}

Future<void> _pump(WidgetTester tester, {String? locale}) async {
  tester.view.physicalSize = const Size(375, 806);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  if (locale != null) {
    L10n.setTestLocale(locale);
    addTearDown(L10n.resetForTest);
  }
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const timezone = MethodChannel('companion/timezone');
  messenger.setMockMethodCallHandler(timezone, (call) async => 'Asia/Shanghai');
  addTearDown(() => messenger.setMockMethodCallHandler(timezone, null));
  final app = _StartPlanApp();
  app.uiPrefs.debugMarkLoadedForTest();
  await tester.pumpWidget(
    RepaintBoundary(
      key: realFontShotKey,
      child: AppStateScope(
        app: app,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: reviewTheme(Brightness.light),
          home: const UsagePage(),
        ),
      ),
    ),
  );
  for (var i = 0; i < 60; i++) {
    await tester.pump(const Duration(milliseconds: 300));
    if (find
        .byKey(const ValueKey('plan-kind-error-individual-coding-plan'))
        .evaluate()
        .isNotEmpty) {
      break;
    }
  }
}

void main() {
  setUpAll(loadRealFonts);


  testWidgets('采集：用量页错误态的档位切换行（三枚 chip）', (tester) async {
    await _pump(tester);
    expect(
      find.byKey(const ValueKey('plan-kind-error-team-coding-plan')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(tester, 'planscope-usage-team-light');
  });

  testWidgets('采集：用量页错误态的档位切换行（英文）', (tester) async {
    await _pump(tester, locale: 'en-US');
    expect(
      find.byKey(const ValueKey('plan-kind-error-team-coding-plan')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(tester, 'planscope-usage-team-en-light');
  });
}
