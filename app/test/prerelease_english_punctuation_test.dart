// 发布前审查修复回归（英文标点）：内容过长被截断时，标题里的「内容过长
// 已截断」括号按界面语言取——英文用半角括号并留一个空格，不再出现中英
// 混排的全角括号；两处页面各做真字体渲染采集供人工目检，中文侧保留全角
// 括号作对照，并以源码守卫钉住全部截断标题拼接点。
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/ui/file_preview.dart';
import 'package:zpocket/ui/workflow_runs_page.dart';

import 'real_font_snapshot.dart';

void main() {
  setUpAll(loadRealFonts);
  tearDown(L10n.resetForTest);

  Future<void> setPhone(WidgetTester tester) async {
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    L10n.resetForTest();
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
  }

  for (final brightness in Brightness.values) {
    testWidgets('英文模式截断标题用半角括号：会话文件预览页（${brightness.name}）', (
      tester,
    ) async {
      await setPhone(tester);
      await tester.pumpWidget(
        RepaintBoundary(
          key: realFontShotKey,
          child: MaterialApp(
            theme: reviewTheme(brightness),
            home: TextFilePreviewPage(
              title: 'big.log',
              fileName: 'big.log',
              content: 'a' * (kConversationTextPreviewMaxBytes + 100),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.text('big.log (Content too long — truncated)'),
        findsOneWidget,
      );
      expect(
        find.text('big.log（Content too long — truncated）'),
        findsNothing,
        reason: '英文界面不得残留全角括号',
      );
      expect(L10n.missingTranslations, isEmpty);
      await snapWithRealFonts(
        tester,
        'review-fix-truncated-title-file-${brightness.name}',
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('英文模式截断标题用半角括号：工作流产物页（${brightness.name}）', (
      tester,
    ) async {
      await setPhone(tester);
      await tester.pumpWidget(
        RepaintBoundary(
          key: realFontShotKey,
          child: MaterialApp(
            theme: reviewTheme(brightness),
            home: BinaryArtifactPage(
              title: 'report.bin',
              bytes: Uint8List.fromList(List<int>.filled(16, 65)),
              truncated: true,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.text('report.bin (Content too long — truncated)'),
        findsOneWidget,
      );
      expect(L10n.missingTranslations, isEmpty);
      await snapWithRealFonts(
        tester,
        'review-fix-truncated-title-artifact-${brightness.name}',
      );
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('中文模式截断标题保留全角括号（不误伤中文侧）', (tester) async {
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    L10n.resetForTest();
    L10n.setTestLocale('zh-CN');
    L10n.collectMissing = true;

    await tester.pumpWidget(
      MaterialApp(
        theme: reviewTheme(Brightness.light),
        home: TextFilePreviewPage(
          title: 'big.log',
          fileName: 'big.log',
          content: 'a' * (kConversationTextPreviewMaxBytes + 100),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('big.log（内容过长已截断）'), findsOneWidget);
    expect(find.text('big.log (Content too long — truncated)'), findsNothing);
    expect(L10n.missingTranslations, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  test('截断标题的括号全部经 l10nParens 拼接（源码守卫，覆盖工作流产物页）', () {
    // 工作流产物文本页的截断标题要走通整条产物读取链才可达，这里以源码
    // 守卫钉住拼接点：两个预览文件里的「内容过长已截断」都不得硬编码括号。
    for (final rel in const [
      'lib/ui/file_preview.dart',
      'lib/ui/workflow_runs_page.dart',
    ]) {
      final src = File(rel).readAsStringSync();
      var hits = 0;
      for (final m in RegExp('内容过长已截断').allMatches(src)) {
        final line = src.substring(0, m.start).split('\n').last;
        // 注释里提到这句话不算拼接点。
        if (line.trimLeft().startsWith('//')) continue;
        expect(
          line.contains('l10nParens('),
          isTrue,
          reason: '$rel：「内容过长已截断」的括号须经 l10nParens 按语言拼接',
        );
        hits++;
      }
      expect(hits, greaterThan(0), reason: '$rel 应含截断标题拼接点');
    }
  });
}
