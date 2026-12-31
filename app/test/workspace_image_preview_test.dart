import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/ui/file_preview.dart' show isPreviewableTextPath;
import 'package:zpocket/ui/workspace_image_preview_page.dart';
import 'package:zpocket/ui/workspace_path_actions.dart';

// 1x1 合法透明 PNG 字节。
final Uint8List _validPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

Widget _wrap(Widget child, {Brightness brightness = Brightness.light}) =>
    MaterialApp(
      theme: buildAppTheme(brightness),
      home: child,
    );

void main() {
  group('图片扩展名与路径判定', () {
    test('常见光栅图片扩展名放行，大小写不敏感，排除 svg', () {
      for (final ext in ['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp', 'PNG', 'WebP']) {
        expect(looksLikeImageFile('dir/pic.$ext'), isTrue, reason: ext);
        expect(looksLikeWorkspacePath('pic.$ext'), isTrue, reason: ext);
        expect(looksLikeTextFile('pic.$ext'), isFalse, reason: '$ext 不应走文本预览');
      }
      expect(looksLikeImageFile('icon.svg'), isFalse, reason: 'svg 保持原文本/HTML 逻辑');
      expect(isPreviewableTextPath('icon.svg'), isTrue);
      expect(looksLikeImageFile('doc.pdf'), isFalse);
      expect(looksLikeImageFile('main.dart'), isFalse);
      expect(looksLikeImageFile('noext'), isFalse);
    });

    test('光栅图片魔数校验', () {
      expect(isValidRasterImageBytes(_validPngBytes), isTrue);
      expect(isValidRasterImageBytes([0xFF, 0xD8, 0xFF, 0xE0]), isTrue); // JPEG
      expect(isValidRasterImageBytes([0x47, 0x49, 0x46, 0x38, 0x39, 0x61]), isTrue); // GIF
      expect(
        isValidRasterImageBytes([
          0x52, 0x49, 0x46, 0x46, 0x00, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50,
        ]),
        isTrue,
      ); // WEBP
      expect(isValidRasterImageBytes([0x42, 0x4D, 0x00, 0x00]), isTrue); // BMP
      expect(isValidRasterImageBytes(utf8.encode('<html>not an image</html>')), isFalse);
      expect(isValidRasterImageBytes([]), isFalse);
      expect(isValidRasterImageBytes([0x89, 0x50]), isFalse);
    });
  });

  group('WorkspaceImagePreviewPage', () {
    testWidgets('合法图片渲染 InteractiveViewer 且顶栏保存/分享触控 ≥48dp', (tester) async {
      Uint8List? saved;
      Uint8List? shared;
      await tester.pumpWidget(
        _wrap(
          WorkspaceImagePreviewPage(
            path: 'assets/sample.png',
            fileSizeLoader: (_) async => _validPngBytes.length,
            chunkLoader: (_) => Stream.value(_validPngBytes),
            onSaveBytesOverride: (_, _, bytes) async => saved = bytes,
            onShareOverride: (_, _, bytes) async => shared = bytes,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('workspace-image-viewer')), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);

      final saveSize = tester.getSize(find.byKey(const ValueKey('workspace-image-save')));
      final shareSize = tester.getSize(find.byKey(const ValueKey('workspace-image-share')));
      expect(saveSize.width, greaterThanOrEqualTo(48));
      expect(saveSize.height, greaterThanOrEqualTo(48));
      expect(shareSize.width, greaterThanOrEqualTo(48));
      expect(shareSize.height, greaterThanOrEqualTo(48));

      await tester.tap(find.byKey(const ValueKey('workspace-image-save')));
      await tester.pump();
      expect(saved, _validPngBytes);

      await tester.tap(find.byKey(const ValueKey('workspace-image-share')));
      await tester.pump();
      expect(shared, _validPngBytes);
    });

    testWidgets('超过 16 MiB 时不拉取分块并降级展示保存到手机按钮', (tester) async {
      var chunkCalled = false;
      var savePathCalled = false;
      await tester.pumpWidget(
        _wrap(
          WorkspaceImagePreviewPage(
            path: 'renders/huge.png',
            fileSizeLoader: (_) async => kWorkspaceImagePreviewMaxBytes + 1,
            chunkLoader: (_) {
              chunkCalled = true;
              return Stream.value(_validPngBytes);
            },
            onSavePathOverride: (_, _) async => savePathCalled = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(chunkCalled, isFalse, reason: '超限不得强行拉取进内存');
      expect(find.text('图片超过 16 MB，无法直接预览'), findsOneWidget);
      expect(find.byKey(const ValueKey('workspace-image-error-save')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('workspace-image-error-save')));
      await tester.pump();
      expect(savePathCalled, isTrue);
    });

    testWidgets('非图片魔数内容降级为错误态且可保存到手机', (tester) async {
      final badBytes = Uint8List.fromList(utf8.encode('not-a-real-png'));
      Uint8List? saved;
      await tester.pumpWidget(
        _wrap(
          WorkspaceImagePreviewPage(
            path: 'tmp/fake.png',
            fileSizeLoader: (_) async => badBytes.length,
            chunkLoader: (_) => Stream.value(badBytes),
            onSaveBytesOverride: (_, _, bytes) async => saved = bytes,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('不是有效的图片'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('workspace-image-error-save')));
      await tester.pump();
      expect(saved, badBytes);
    });

    testWidgets('加载异常展示重试按钮，点击可重新加载成功', (tester) async {
      var attempts = 0;
      await tester.pumpWidget(
        _wrap(
          WorkspaceImagePreviewPage(
            path: 'assets/retry.png',
            fileSizeLoader: (_) async {
              attempts++;
              if (attempts == 1) throw StateError('network error');
              return _validPngBytes.length;
            },
            chunkLoader: (_) => Stream.value(_validPngBytes),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('图片读取失败'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('workspace-image-retry')));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(find.byKey(const ValueKey('workspace-image-viewer')), findsOneWidget);
    });

    testWidgets('拉取途中退出页面不会触发 setState after dispose', (tester) async {
      final controller = StreamController<List<int>>();
      addTearDown(controller.close);
      await tester.pumpWidget(
        _wrap(
          WorkspaceImagePreviewPage(
            path: 'assets/slow.png',
            fileSizeLoader: (_) async => _validPngBytes.length,
            chunkLoader: (_) => controller.stream,
          ),
        ),
      );
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      controller.add(_validPngBytes);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('深色主题下正常渲染', (tester) async {
      await tester.pumpWidget(
        _wrap(
          WorkspaceImagePreviewPage(
            path: 'assets/dark.png',
            fileSizeLoader: (_) async => _validPngBytes.length,
            chunkLoader: (_) => Stream.value(_validPngBytes),
          ),
          brightness: Brightness.dark,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('workspace-image-viewer')), findsOneWidget);
    });
  });
}
