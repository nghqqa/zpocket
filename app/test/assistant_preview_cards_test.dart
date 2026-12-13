import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/assistant_preview_cards.dart';
import 'package:zpocket/ui/turn_model.dart';

String citation(String path, {String colon = '::', String? artifactKind}) {
  final kind = artifactKind == null ? '' : ', artifact_kind="$artifactKind"';
  return '$colon'
      'zcode-file-citation{path="$path", purpose="output"$kind}';
}

void main() {
  group('Agent PDF citation 正文投影', () {
    test('完整指令变成叶子文件名链接并生成候选，不裸露协议', () {
      final result = buildAssistantPdfProjection(
        '已完成\n${citation(r'C:\demo\审计 报告.pdf')}',
        workspacePath: r'C:\demo',
      );
      expect(result.visibleText, isNot(contains('zcode-file-citation')));
      expect(result.visibleText, contains('[审计 报告.pdf]'));
      expect(result.candidates, hasLength(1));
      expect(result.candidates.single.path, 'C:/demo/审计 报告.pdf');
      expect(result.candidates.single.fileName, '审计 报告.pdf');
      expect(result.candidates.single.fromCitation, isTrue);
    });

    test('单冒号、三冒号与中文弯引号采用同一解析', () {
      for (final source in <String>[
        ':zcode-file-citation{path="a.pdf"}',
        ':::zcode-file-citation{path="a.pdf"}',
        '::zcode-file-citation{path=“审计 报告.pdf”}',
        "::zcode-file-citation{path=‘审计 报告.pdf’}",
      ]) {
        final result = buildAssistantPdfProjection(
          source,
          workspacePath: '/demo',
        );
        expect(result.candidates, hasLength(1), reason: source);
        expect(result.visibleText, isNot(contains('zcode-file-citation')));
      }
    });

    test('四冒号、未闭合、缺 path 和错配引号保持原文且不出卡', () {
      for (final source in <String>[
        '::::zcode-file-citation{path="a.pdf"}',
        '::zcode-file-citation{path="a.pdf"',
        '::zcode-file-citation{purpose="output"}',
        '::zcode-file-citation{path=“a.pdf"}',
      ]) {
        final result = buildAssistantPdfProjection(
          source,
          workspacePath: '/demo',
        );
        expect(result.visibleText, source);
        expect(result.candidates, isEmpty);
      }
    });

    test('artifact_kind 不匹配只抑制卡片，正文文件链接仍保留', () {
      final result = buildAssistantPdfProjection(
        citation('/demo/a.pdf', artifactKind: 'document'),
        workspacePath: '/demo',
      );
      expect(result.candidates, isEmpty);
      expect(result.visibleText, contains('[a.pdf]'));
      expect(result.visibleText, isNot(contains('zcode-file-citation')));
    });

    test('未知 artifact_kind 与伪造扩展名均 fail closed', () {
      expect(
        buildAssistantPdfProjection(
          citation('/demo/a.pdf', artifactKind: 'unknown'),
          workspacePath: '/demo',
        ).candidates,
        isEmpty,
      );
      expect(
        buildAssistantPdfProjection(
          citation('/demo/not-pdf.txt'),
          workspacePath: '/demo',
        ).candidates,
        isEmpty,
      );
    });

    test('代码围栏和行内代码是示例，不投影也不出卡', () {
      final source =
          '```text\n${citation('/demo/a.pdf')}\n```\n'
          '`${citation('/demo/b.pdf')}`';
      final result = buildAssistantPdfProjection(
        source,
        workspacePath: '/demo',
      );
      expect(result.visibleText, source);
      expect(result.candidates, isEmpty);
    });
  });

  group('Agent PDF 路径解析', () {
    test('相对路径、点段、中文和空格按工作区归一', () {
      final result = buildAssistantPdfProjection(
        '[报告](./reports/../审计 报告.pdf)',
        workspacePath: '/demo/project',
      );
      expect(result.candidates.single.path, '/demo/project/审计 报告.pdf');
    });

    test('越过工作区根的相对路径在 RPC 前被拒绝', () {
      final result = buildAssistantPdfProjection(
        '[伪造](foo/../../private.pdf)',
        workspacePath: '/demo/project',
      );
      expect(result.candidates, isEmpty);
      expect(result.visibleText, contains('foo/../../private.pdf'));
    });

    test('显式 Windows／Unix 绝对路径不被拼到工作区', () {
      final windows = buildAssistantPdfProjection(
        r'[报告](D:\output\审计 报告.pdf)',
        workspacePath: r'C:\demo',
      );
      expect(windows.candidates.single.path, 'D:/output/审计 报告.pdf');
      final unix = buildAssistantPdfProjection(
        '[报告](/var/output/审计 报告.pdf)',
        workspacePath: '/demo',
      );
      expect(unix.candidates.single.path, '/var/output/审计 报告.pdf');
    });

    test('Home 相对只使用 Host Home，缺失时 fail closed', () {
      final resolved = buildAssistantPdfProjection(
        citation('~/报告.pdf'),
        workspacePath: '/demo',
        hostHomePath: '/opt/sample-home',
      );
      expect(resolved.candidates.single.path, '/opt/sample-home/报告.pdf');
      final denied = buildAssistantPdfProjection(
        citation('~/报告.pdf'),
        workspacePath: '/demo',
      );
      expect(denied.candidates, isEmpty);
      expect(denied.visibleText, isNot(contains('zcode-file-citation')));
      expect(denied.visibleText, contains('报告.pdf'));
      expect(denied.plainText, '报告.pdf');
    });

    test('file URL、UNC、行号后缀和尾部标点按官方语义清理', () {
      final result = buildAssistantPdfProjection(
        '[A](file:///C:/demo/A.pdf) [B](reports/B.pdf:12:3) C.pdf。',
        workspacePath: 'C:/demo',
      );
      expect(
        result.candidates.map((item) => item.path),
        containsAll(<String>[
          'C:/demo/A.pdf',
          'C:/demo/reports/B.pdf',
          'C:/demo/C.pdf',
        ]),
      );
      final unc = buildAssistantPdfProjection(
        '[共享](file://server/share/报告.pdf)',
        workspacePath: 'C:/demo',
      );
      expect(unc.candidates.single.path, '//server/share/报告.pdf');
      // URI 自身会先折叠 /share/..；裸 UNC 路径才到得了归一化层。
      final escaped = buildAssistantPdfProjection(
        citation('//server/share/../报告.pdf'),
        workspacePath: 'C:/demo',
      );
      expect(escaped.candidates, isEmpty);
      expect(escaped.plainText, '报告.pdf');
    });

    test('Markdown 尖括号、标题与平衡括号使用同一路径解析', () {
      final result = buildAssistantPdfProjection(
        '[A](<reports/A b.pdf>) [B](reports/B.pdf "文档") '
        '[C](reports/C(1).pdf)',
        workspacePath: '/demo',
      );
      expect(result.candidates.map((item) => item.path).toSet(), {
        '/demo/reports/A b.pdf',
        '/demo/reports/B.pdf',
        '/demo/reports/C(1).pdf',
      });
    });

    test('流式普通句尾冒号不消失，只有 citation 前缀才隐藏', () {
      const text = '结论如下:';
      final result = buildAssistantPdfProjection(
        text,
        workspacePath: '/demo',
        streaming: true,
      );
      expect(result.visibleText, text);
      const next = '结论如下: 第一点';
      expect(
        buildAssistantPdfProjection(
          next,
          workspacePath: '/demo',
          streaming: true,
        ).visibleText,
        next,
      );
    });

    test('流式未闭合 citation 暂存，闭合后出链接；跨行正文不吞', () {
      const unclosed = '已完成\n::zcode-file-citation{path="/demo/a.pdf"';
      expect(
        buildAssistantPdfProjection(
          unclosed,
          workspacePath: '/demo',
          streaming: true,
        ).visibleText,
        '已完成\n',
      );
      expect(
        buildAssistantPdfProjection(
          '$unclosed\n请稍候',
          workspacePath: '/demo',
          streaming: true,
        ).visibleText,
        '$unclosed\n请稍候',
      );
      expect(
        buildAssistantPdfProjection(
          '$unclosed}',
          workspacePath: '/demo',
          streaming: true,
        ).visibleText,
        contains('[a.pdf]'),
      );
    });

    test('流式只投 citation 正文，不跑通用候选；同行后续正文不吞', () {
      final complete = buildAssistantPdfProjection(
        citation('/demo/a.pdf'),
        workspacePath: '/demo',
        streaming: true,
      );
      expect(complete.visibleText, contains('[a.pdf]'));
      expect(complete.candidates, isEmpty);
      const malformed = '已完成 ::zcode-file-citation{path="/demo/a.pdf" 请查收';
      expect(
        buildAssistantPdfProjection(
          malformed,
          workspacePath: '/demo',
          streaming: true,
        ).visibleText,
        malformed,
      );
    });

    test('HTML pre/code 示例不投影，普通正文同一指令仍生效', () {
      final source =
          '<pre>::zcode-file-citation{path="/demo/a.pdf"}</pre> '
          '<code>::zcode-file-citation{path="/demo/b.pdf"}</code>';
      final blocked = buildAssistantPdfProjection(
        source,
        workspacePath: '/demo',
      );
      expect(blocked.visibleText, source);
      expect(blocked.candidates, isEmpty);
      expect(
        buildAssistantPdfProjection(
          '$source ::zcode-file-citation{path="/demo/c.pdf"}',
          workspacePath: '/demo',
        ).candidates.map((item) => item.path),
        contains('/demo/c.pdf'),
      );
    });

    test('流式指令名称前缀被暂存，分叉名称保留', () {
      for (final prefix in [
        ':zcode',
        '::zcode-file-cit',
        ':::zcode-file-cit',
      ]) {
        expect(
          buildAssistantPdfProjection(
            '生成中 $prefix',
            workspacePath: '/demo',
            streaming: true,
          ).visibleText,
          '生成中 ',
        );
      }
      const other = '生成中 ::zcode-other';
      expect(
        buildAssistantPdfProjection(
          other,
          workspacePath: '/demo',
          streaming: true,
        ).visibleText,
        other,
      );
    });

    test('通用 Markdown Home 路径出卡，非 PDF citation 只投影正文', () {
      final home = buildAssistantPdfProjection(
        '[Home](~/报告.pdf)',
        workspacePath: '/demo',
        hostHomePath: '/opt/sample-home',
      );
      expect(home.candidates.single.path, '/opt/sample-home/报告.pdf');
      final docx = buildAssistantPdfProjection(
        '::zcode-file-citation{path="/demo/a.docx"}',
        workspacePath: '/demo',
      );
      expect(docx.visibleText, contains('a.docx'));
      expect(docx.visibleText, isNot(contains('](<')));
      expect(docx.candidates, isEmpty);
    });

    test('引号包裹的 Home 路径出卡，裸写 Home 仍按官方不自动出卡', () {
      for (final source in ['"~/b.pdf"', "'~/c.pdf'", '“~/d.pdf”']) {
        final result = buildAssistantPdfProjection(
          source,
          workspacePath: '/demo',
          hostHomePath: '/opt/sample-home',
        );
        expect(result.candidates, hasLength(1), reason: source);
        expect(result.candidates.single.path, startsWith('/opt/sample-home/'));
      }
      expect(
        buildAssistantPdfProjection(
          '~/bare.pdf',
          workspacePath: '/demo',
          hostHomePath: '/opt/sample-home',
        ).candidates,
        isEmpty,
      );
    });

    test('搜索用 plainText 不暴露合成 Markdown 链接', () {
      final result = buildAssistantPdfProjection(
        '已完成\n::zcode-file-citation{path="/demo/报告.pdf"}',
        workspacePath: '/demo',
      );
      expect(result.visibleText, contains('](<'));
      expect(result.plainText, '已完成\n报告.pdf');
    });

    test('错配或单侧引号不会绕出卡片', () {
      for (final source in ['"report.pdf\'', "' report.pdf", '“report.pdf"']) {
        expect(
          buildAssistantPdfProjection(
            source,
            workspacePath: '/demo',
          ).candidates,
          isEmpty,
          reason: source,
        );
      }
    });

    test('百分号路径解码一次，前导非系统根按工作区相对', () {
      final encoded = buildAssistantPdfProjection(
        '[报告](reports/audit%20report.pdf)',
        workspacePath: '/demo',
      );
      expect(encoded.candidates.single.path, '/demo/reports/audit report.pdf');
      final hardened = buildAssistantPdfProjection(
        '[报告](/docs/a.pdf)',
        workspacePath: '/demo',
      );
      expect(hardened.candidates.single.path, '/demo/docs/a.pdf');
      final systemRoot = buildAssistantPdfProjection(
        '[报告](/opt/a.pdf)',
        workspacePath: '/demo',
      );
      expect(systemRoot.candidates.single.path, '/opt/a.pdf');
    });

    test('中文与 %20 混合的真实链接可解码，%2520 只解一次', () {
      final chinese = buildAssistantPdfProjection(
        r'[季度 报告.pdf](G:\Demo App\季度%20报告.pdf)',
        workspacePath: r'G:\Demo App',
      );
      expect(chinese.candidates.single.path, 'G:/Demo App/季度 报告.pdf');
      final doubleEncoded = buildAssistantPdfProjection(
        r'[A](reports/a%2520b.pdf)',
        workspacePath: '/demo',
      );
      expect(doubleEncoded.candidates.single.path, '/demo/reports/a%20b.pdf');
      final separator = buildAssistantPdfProjection(
        r'[B](reports/a%2Fb.pdf)',
        workspacePath: '/demo',
      );
      expect(separator.candidates.single.path, '/demo/reports/a%2Fb.pdf');
      final invalid = buildAssistantPdfProjection(
        r'[C](reports/100%.pdf)',
        workspacePath: '/demo',
      );
      expect(invalid.candidates.single.path, '/demo/reports/100%.pdf');
    });

    test('行号／范围／#L 后缀在候选与正文目标前剥离', () {
      final result = buildAssistantPdfProjection(
        '[A](out/a.pdf#L12) [B](out/b.pdf:30-35) '
        '[C](out/c.pdf:30,40-41) [D](out/d.pdf:30)',
        workspacePath: '/demo',
      );
      expect(result.candidates.map((item) => item.path).toSet(), {
        '/demo/out/a.pdf',
        '/demo/out/b.pdf',
        '/demo/out/c.pdf',
        '/demo/out/d.pdf',
      });
    });

    test('citation、Markdown 与裸名同路径只生成一个候选', () {
      final result = buildAssistantPdfProjection(
        '::zcode-file-citation{path="/demo/a.pdf"} '
        '[A](/demo/a.pdf) a.pdf',
        workspacePath: '/demo',
      );
      expect(result.candidates, hasLength(1));
    });

    test('HTTP URL 不会被当成本地 PDF', () {
      final result = buildAssistantPdfProjection(
        '[外部](https://example.com/report.pdf)',
        workspacePath: '/demo',
      );
      expect(result.candidates, isEmpty);
    });
  });

  group('Agent PDF 卡片候选', () {
    test('citation 保护区避免同一路径被普通扫描重复抽取', () {
      final result = buildAssistantPdfProjection(
        citation('/demo/a.pdf'),
        workspacePath: '/demo',
      );
      expect(result.candidates, hasLength(1));
    });

    test('正文逆序、路径去重，候选窗口严格为 15', () {
      final text = List.generate(
        18,
        (index) => '报告${index + 1}.pdf',
      ).join('\n');
      final result = buildAssistantPdfProjection(
        '$text\n报告18.pdf',
        workspacePath: '/demo',
      );
      expect(result.candidates, hasLength(15));
      expect(result.candidates.first.path, '/demo/报告18.pdf');
      expect(result.candidates.last.path, '/demo/报告4.pdf');
      expect(
        result.candidates.where((item) => item.path == '/demo/报告18.pdf'),
        hasLength(1),
      );
    });

    test('存在性过滤后最多 10 张，不从第 16 个以后回填', () {
      final result = buildAssistantPdfProjection(
        List.generate(16, (index) => 'r${index + 1}.pdf').join('\n'),
        workspacePath: '/demo',
      );
      final existing = <String>{
        for (final item in result.candidates.take(9)) item.dedupeKey,
        '/demo/r1.pdf',
      };
      final visible = visibleAssistantPdfReferences(
        result.candidates,
        existing,
      );
      expect(visible, hasLength(9));
      expect(visible, hasLength(lessThanOrEqualTo(10)));
      expect(visible.any((item) => item.path == '/demo/r1.pdf'), isFalse);
    });

    test('Windows 大小写与分隔符去重，POSIX 保持大小写敏感', () {
      final windows = buildAssistantPdfProjection(
        '[A](C:/demo/Report.pdf) [B](C:\\demo\\REPORT.PDF)',
        workspacePath: 'C:/demo',
      );
      expect(windows.candidates, hasLength(1));
      final posix = buildAssistantPdfProjection(
        '[A](/demo/Report.pdf) [B](/demo/REPORT.PDF)',
        workspacePath: '/demo',
      );
      expect(posix.candidates, hasLength(2));
    });

    test('预览文本不混入 ExitPlanMode 计划或工具输出', () {
      final work = TurnWork(null);
      work.work.addAll([
        {'kind': 'assistantText', 'text': '正文 report.pdf'},
        {
          'kind': 'toolCall',
          'toolName': 'ExitPlanMode',
          'output': {'plan': '计划里的 other.pdf'},
        },
        {'kind': 'toolCall', 'toolName': 'Read', 'output': 'third.pdf'},
      ]);
      final items = buildChatItems([
        {'rowId': 1, 'kind': 'turnHeader', 'state': 'completedSuccess'},
        ...work.work,
      ]);
      final projected = items.whereType<TurnBarItem>().single.work;
      expect(projected.assistantPreviewText, '正文 report.pdf');
      expect(projected.assistantPreviewText, isNot(contains('other.pdf')));
      expect(projected.assistantPreviewText, isNot(contains('third.pdf')));
    });
  });
}
