import 'dart:async';
import 'dart:convert' show utf8;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/attachment_preview.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/pdf_preview_client.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/cache_policy.dart';
import 'package:zpocket/ui/artifact_pdf_page.dart';
import 'package:zpocket/ui/conversation_page.dart';
import 'package:zpocket/ui/file_preview.dart';

/// 会话附件预览（文本类与 PDF）：
/// - 可点判定与官方 media-preview.ts 的同一份白名单对齐；
/// - 文本与 PDF 经精确 target+attachmentIndex 读取，进全文预览页／逐页 PDF 页；
/// - 大文件先拦截，不为了提示而拉整包；旧桌面的授权拒绝换成人话；
/// - 视频、Office 与未知类型维持降级提示。
class _ReadRecord {
  final String ref;
  final Map<String, dynamic>? target;
  final int? attachmentIndex;
  _ReadRecord(this.ref, this.target, this.attachmentIndex);
}

class _AttachmentApp extends AppState {
  _AttachmentApp(this.rows);
  final List<Map<String, dynamic>> rows;
  final List<_ReadRecord> reads = [];
  Object? readError;
  List<int> responseBytes = const [];
  String? responseMediaType;
  Completer<void>? readGate;

  @override
  LinkPhase get phase => LinkPhase.online;

  @override
  Future<SessionCacheEntry?> readSessionCache(String id) async =>
      SessionCacheEntry(
        deviceSid: 'd1',
        sessionId: id,
        rows: rows,
        logEpoch: 'e1',
        lastSeq: rows.length,
        firstRowId: 1,
        totalCount: rows.length,
        snapshotControl: {
          'title': '附件预览',
          'control': {'phase': 'idle'},
        },
        savedAt: DateTime.now().millisecondsSinceEpoch,
        byteSize: 1024,
      );

  @override
  Future<({List<int> bytes, String? mediaType})> attachmentRead(
    String sessionId,
    String ref, {
    Map<String, dynamic>? target,
    int? attachmentIndex,
  }) async {
    reads.add(_ReadRecord(ref, target, attachmentIndex));
    await readGate?.future;
    final error = readError;
    if (error != null) throw error;
    return (bytes: responseBytes, mediaType: responseMediaType);
  }
}

Map<String, dynamic> _attachment(
  String fileName,
  String mime, {
  int bytes = 100,
}) => {'fileName': fileName, 'mime': mime, 'bytes': bytes, 'ref': 'r1'};

List<Map<String, dynamic>> _rows(Map<String, dynamic> attachment) => [
      {
        'rowId': 7,
        'kind': 'userInput',
        'text': '附件',
        'entityId': 'entity-7',
        'attachments': [attachment],
      },
      {'rowId': 8, 'kind': 'turnHeader', 'state': 'completedSuccess'},
      {'rowId': 9, 'kind': 'assistantText', 'state': 'complete', 'text': '好'},
    ];

Future<void> _pump(WidgetTester tester, [int rounds = 15]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _open(
  WidgetTester tester,
  _AttachmentApp app, {
  bool english = false,
}) async {
  if (english) {
    L10n.setTestLocale('en-US');
    addTearDown(() => L10n.setTestLocale('zh-CN'));
  }
  await tester.pumpWidget(
    AppStateScope(
      app: app,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(),
        home: const ConversationPage(sessionId: 'a1', title: '附件预览'),
      ),
    ),
  );
  await _pump(tester);
  await tester.tap(find.byKey(const ValueKey('attachment-r1')));
  await _pump(tester);
}

class _FakePdfBackend implements PdfPreviewBackend {
  final List<String> opened = [];
  int nextPageCount = 1;
  @override
  Future<PdfDocumentHandle> open(Uint8List bytes) async {
    opened.add('open');
    return PdfDocumentHandle(handle: 'doc', pageCount: nextPageCount);
  }

  @override
  Future<Uint8List> renderPage(
    String handle,
    int pageIndex, {
    int maxWidth = 1440,
  }) async => throw UnimplementedError('本例只验 PDF 页打开，不渲染');

  @override
  Future<void> close(String handle) async {}
}

void main() {
  group('官方文本类判定', () {
    test('mime 取分号前并转小写；扩展名大小写不敏感', () {
      expect(
        resolveAttachmentPreviewKind('note.bin', ' Text/Markdown ; charset=utf-8'),
        AttachmentPreviewKind.text,
      );
      expect(
        resolveAttachmentPreviewKind('note.txt', ''),
        AttachmentPreviewKind.text,
      );
      expect(
        resolveAttachmentPreviewKind('settings.JSON', 'application/octet-stream'),
        AttachmentPreviewKind.text,
      );
      expect(
        resolveAttachmentPreviewKind('query.sql', 'application/sql'),
        AttachmentPreviewKind.text,
      );
      expect(
        resolveAttachmentPreviewKind('unknown.bin', 'application/octet-stream'),
        AttachmentPreviewKind.unsupported,
      );
    });

    test('精确分类顺序：PDF、视频、Office 优先于文本类', () {
      expect(
        resolveAttachmentPreviewKind('report.pdf', 'text/plain'),
        AttachmentPreviewKind.pdf,
        reason: '与官方顺序一致：扩展名 PDF 不会被 text/plain 误判成文本',
      );
      expect(
        resolveAttachmentPreviewKind('clip.mp4', 'video/mp4'),
        AttachmentPreviewKind.video,
      );
      expect(
        resolveAttachmentPreviewKind('report.docx', 'application/octet-stream'),
        AttachmentPreviewKind.office,
      );
    });

    test('阈值与文本预览页的钳制上限相同', () {
      expect(kAttachmentTextPreviewMaxBytes, kConversationTextPreviewMaxBytes);
    });
  });

  group('会话旅程', () {
    testWidgets('Markdown 附件：精确读取后进全文预览页，可选择复制', (
      tester,
    ) async {
      final app = _AttachmentApp(_rows(_attachment('notes.md', 'text/markdown')))
        ..responseBytes = utf8.encode('第一行\n中文与 emoji 🌟\n第二行')
        ..responseMediaType = 'text/markdown';
      await _open(tester, app);

      expect(find.byType(TextFilePreviewPage), findsOneWidget);
      expect(find.byType(SelectableText), findsOneWidget);
      expect(find.textContaining('中文与 emoji 🌟'), findsOneWidget);
      expect(app.reads, hasLength(1));
      expect(app.reads.single.ref, 'r1');
      expect(app.reads.single.target, {'rowId': 7, 'entityId': 'entity-7'});
      expect(app.reads.single.attachmentIndex, 0);
    });

    // ZPocket 文件下载：预览超限的文本/PDF、视频/Office/未知类型不走
    // 上游的「到电脑端查看」提示，而是转入「保存到手机」确认流——确认前
    // 同样不发起读取（不为提示「太大」白拉整包字节）。
    testWidgets('文本超过 512KiB：转保存确认，确认前不发起读取', (tester) async {
      final app = _AttachmentApp(
        _rows(_attachment('large.json', 'application/json', bytes: 512 * 1024 + 1)),
      );
      await _open(tester, app);
      expect(find.text('保存附件到手机'), findsOneWidget);
      expect(app.reads, isEmpty);
      expect(find.byType(TextFilePreviewPage), findsNothing);
    });

    testWidgets('旧桌面拒绝文本精确读取：人话提示，不显示协议原文', (
      tester,
    ) async {
      final app = _AttachmentApp(_rows(_attachment('main.py', 'text/x-python')))
        ..readError = StateError('fault.attachment.previewRefNotAuthorized');
      await _open(tester, app);
      expect(find.textContaining('请在电脑端查看'), findsOneWidget);
      expect(find.textContaining('previewRefNotAuthorized'), findsNothing);
    });

    testWidgets('旧桌面 previewNotMedia：同样人话提示，不显示协议原文', (
      tester,
    ) async {
      final app = _AttachmentApp(_rows(_attachment('main.py', 'text/x-python')))
        ..readError = StateError('fault.attachment.previewNotMedia');
      await _open(tester, app);
      expect(find.textContaining('请在电脑端查看'), findsOneWidget);
      expect(find.textContaining('previewNotMedia'), findsNothing);
    });

    testWidgets('PDF：精确读取后进应用内 PDF 预览页', (tester) async {
      final previous = debugPdfPreviewBackend;
      final backend = _FakePdfBackend();
      debugPdfPreviewBackend = backend;
      addTearDown(() => debugPdfPreviewBackend = previous);
      final app = _AttachmentApp(_rows(_attachment('report.pdf', 'application/pdf')))
        ..responseBytes = const [37, 80, 68, 70]
        ..responseMediaType = 'application/pdf';
      await _open(tester, app);
      expect(find.byType(ArtifactPdfPage), findsOneWidget);
      expect(backend.opened, ['open']);
      expect(app.reads.single.target, {'rowId': 7, 'entityId': 'entity-7'});
      expect(app.reads.single.attachmentIndex, 0);
    });

    testWidgets('PDF 超过 16MiB：转保存确认，确认前不发起读取', (tester) async {
      final app = _AttachmentApp(
        _rows(_attachment('large.pdf', 'application/pdf', bytes: 16 * 1024 * 1024 + 1)),
      );
      await _open(tester, app);
      expect(find.text('保存附件到手机'), findsOneWidget);
      expect(app.reads, isEmpty);
    });

    testWidgets('视频：转保存确认，不读取', (tester) async {
      final video = _AttachmentApp(_rows(_attachment('demo.mp4', 'video/mp4')));
      await _open(tester, video);
      expect(find.text('保存附件到手机'), findsOneWidget);
      expect(video.reads, isEmpty);
    });

    testWidgets('英文界面：保存确认流不残留中文', (tester) async {
      final app = _AttachmentApp(
        _rows(_attachment('large.txt', 'text/plain', bytes: 512 * 1024 + 1)),
      );
      await _open(tester, app, english: true);
      expect(find.text('Save attachment to phone'), findsOneWidget);
      expect(find.text('Save to phone'), findsOneWidget);
      expect(find.text('保存附件到手机'), findsNothing);
      // 附件标签上也有文件名——只看确认框正文。
      final message = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining('large.txt'),
      );
      expect(message, findsOneWidget);
      final text = tester.widget<Text>(message).data!;
      expect(
        RegExp(r'[\u4e00-\u9fff]').hasMatch(text),
        isFalse,
        reason: '确认框正文残留中文：$text',
      );
    });
    testWidgets('英文界面：读取失败前缀也有译文', (tester) async {
      final app = _AttachmentApp(_rows(_attachment('main.py', 'text/x-python')))
        ..readError = StateError('network down');
      await _open(tester, app, english: true);
      expect(find.textContaining('Could not read attachment:'), findsOneWidget);
      expect(find.textContaining('附件读取失败'), findsNothing);
    });
  });
}
