import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/assistant_preview_cards.dart';
import 'package:zpocket/transport/channel_client.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/rpc_frame_transport.dart';
import 'package:zpocket/transport/z_transport.dart';
import 'package:zpocket/core/host_pdf_preview.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/pdf_preview_client.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/cache_policy.dart';
import 'package:zpocket/ui/artifact_pdf_page.dart';
import 'package:zpocket/ui/assistant_pdf_preview_cards.dart';
import 'package:zpocket/ui/conversation_page.dart';
import 'package:zpocket/ui/markdown_view.dart';
import 'package:zpocket/ui/conversation_turn_view.dart';
import 'package:zpocket/ui/turn_model.dart';

import 'real_font_snapshot.dart';

final _pdfBytes = Uint8List.fromList(
  utf8.encode('%PDF-1.7\n1 0 obj\n<<>>\nendobj\n%%EOF\n'),
);
final _pngBytes = base64.decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

class _PdfBackend implements PdfPreviewBackend {
  final opened = <Uint8List>[];
  @override
  Future<PdfDocumentHandle> open(Uint8List bytes) async {
    opened.add(bytes);
    return PdfDocumentHandle(handle: 'doc', pageCount: 1);
  }

  @override
  Future<Uint8List> renderPage(
    String handle,
    int pageIndex, {
    int maxWidth = 1440,
  }) async => _pngBytes;

  @override
  Future<void> close(String handle) async {}
}

class _PdfApp extends AppState {
  _PdfApp(this.rows, {this.online = true, this.workspacePath = '/demo'});

  final List<Map<String, dynamic>> rows;
  bool online;
  String workspacePath;
  Uint8List bytes = _pdfBytes;
  Set<String> existingPaths = const {};
  List<Map<String, dynamic>?>? statScript;
  Object? existenceError;
  Object? statError;
  Completer<void>? readGate;
  Completer<void>? existenceGate;
  String? home = '/opt/sample-home';
  String? workspaceIdentity;
  BridgeSession? bridgeOverride;
  int existenceCalls = 0;
  int statCalls = 0;
  int rangeCalls = 0;
  int attachmentCalls = 0;
  int fileChangesCalls = 0;
  int homeCalls = 0;

  @override
  LinkPhase get phase => online ? LinkPhase.online : LinkPhase.offline;

  @override
  Map<String, dynamic>? get activeWorkspace => {
    'workspacePath': workspacePath,
    if (workspaceIdentity != null) 'workspaceIdentity': workspaceIdentity,
  };

  @override
  BridgeSession? get bridge => bridgeOverride;

  @override
  Future<SessionCacheEntry?> readSessionCache(String id) async =>
      SessionCacheEntry(
        deviceSid: 'demo-device',
        sessionId: id,
        rows: rows,
        logEpoch: 'epoch-1',
        lastSeq: rows.length,
        firstRowId: 1,
        totalCount: rows.length,
        snapshotControl: {
          'title': 'Agent PDF 预览',
          'control': {'phase': 'idle'},
        },
        savedAt: 1,
        byteSize: 1024,
      );

  @override
  Future<List<Map<String, dynamic>>> hostCheckFilesExist(
    List<String> paths,
  ) async {
    existenceCalls++;
    final error = existenceError;
    if (error != null) throw error;
    await existenceGate?.future;
    return [
      for (final path in paths)
        {'path': path, 'exists': existingPaths.contains(path)},
    ];
  }

  @override
  Future<Map<String, dynamic>?> hostFileStat(String path) async {
    statCalls++;
    final error = statError;
    if (error != null) throw error;
    final scripted = statScript;
    if (scripted != null) {
      return scripted[(statCalls - 1).clamp(0, scripted.length - 1)];
    }
    return {'type': 'file', 'size': bytes.length, 'mtimeMs': 7};
  }

  @override
  Future<Uint8List> hostFileReadRange(
    String path, {
    required int offset,
    required int length,
  }) async {
    rangeCalls++;
    await readGate?.future;
    if (offset >= bytes.length) return Uint8List(0);
    final end = (offset + length).clamp(0, bytes.length);
    return Uint8List.fromList(bytes.sublist(offset, end));
  }

  @override
  Future<Uint8List> hostFileLegacyPreview(String path, int maxBytes) async =>
      bytes;

  @override
  Future<String?> hostHomePath() async {
    homeCalls++;
    return home;
  }

  @override
  Future<({List<int> bytes, String? mediaType})> attachmentRead(
    String sessionId,
    String ref, {
    Map<String, dynamic>? target,
    int? attachmentIndex,
  }) async {
    attachmentCalls++;
    throw StateError('Agent PDF 不应调用用户附件通道');
  }

  @override
  Future<dynamic> fileChanges(
    String sessionId, {
    required Map<String, dynamic> target,
  }) async {
    fileChangesCalls++;
    throw StateError('PDF 卡片不需要 fileChanges');
  }
}

List<Map<String, dynamic>> _rows(
  String text, {
  String state = 'complete',
  String? headerState,
}) => [
  {'rowId': 1, 'kind': 'userInput', 'text': '生成 PDF'},
  {
    'rowId': 2,
    'kind': 'turnHeader',
    'state': headerState ?? 'completedSuccess',
    'entityId': 'turn-1',
  },
  {'rowId': 3, 'kind': 'assistantText', 'state': state, 'text': text},
];

const _citation =
    '::zcode-file-citation{path="/demo/审计 报告.pdf", purpose="output"}';
const _cardKey = ValueKey('assistant-pdf-card-/demo/审计 报告.pdf');

Finder _bodyLink(String label) => find.descendant(
  of: find.byType(MarkdownBody),
  matching: find.text(label, findRichText: true),
);

Future<void> _tapBodyLink(WidgetTester tester, String label) async {
  final finder = _bodyLink(label).first;
  final rich = tester.widget<RichText>(finder);
  TapGestureRecognizer? recognizer;
  rich.text.visitChildren((span) {
    if (span is TextSpan && span.recognizer is TapGestureRecognizer) {
      recognizer ??= span.recognizer! as TapGestureRecognizer;
    }
    return true;
  });
  expect(recognizer, isNotNull, reason: '正文链接没有 TapGestureRecognizer');
  recognizer!.onTap!();
  await tester.pump();
}

Future<void> _pump(WidgetTester tester, [int count = 12]) async {
  for (var index = 0; index < count; index++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

Future<void> _openPage(WidgetTester tester, _PdfApp app) async {
  await tester.pumpWidget(
    AppStateScope(
      app: app,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(),
        home: const ConversationPage(sessionId: 's1', title: 'Agent PDF 预览'),
      ),
    ),
  );
  await _pump(tester);
}

class _TestBridge implements BridgeSession {
  @override
  Map<String, dynamic>? get projectIntent => null;
  @override
  Map<String, dynamic>? get taskIntent => null;
  @override
  final ValueNotifier<String?> degraded = ValueNotifier(null);
  @override
  final ValueNotifier<int> recovered = ValueNotifier(0);
  @override
  Future<void> waitHealthy({
    Duration timeout = const Duration(seconds: 45),
  }) async {}
  @override
  Map<String, dynamic> get bridge => const {};
  @override
  RpcFrameTransport get transport => throw UnimplementedError();
  @override
  ChannelClient get channels => throw UnimplementedError();
  @override
  String? get workspaceKey => '/demo';
  @override
  String? get initialTaskId => null;
  @override
  ConversationTransport conversation(
    Map<String, dynamic> scope, {
    void Function(String line)? onLog,
  }) => throw UnimplementedError();
  @override
  void dispose() {}
}

final _directReference = AssistantPdfReference(
  rawPath: '/demo/a.pdf',
  path: '/demo/a.pdf',
  start: 0,
  end: 0,
  fromCitation: true,
);

Future<void> _openDirectCard(
  WidgetTester tester,
  _PdfApp app,
  AssistantPdfPreviewCache cache,
) async {
  await tester.pumpWidget(
    AppStateScope(
      app: app,
      child: MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Center(
            child: AssistantPdfCard(reference: _directReference, cache: cache),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('Agent 对话内 PDF 直接预览', () {
    testWidgets('终态 citation 出卡，点击后走 file 分段读取并打开原生页', (tester) async {
      final previous = debugPdfPreviewBackend;
      final backend = _PdfBackend();
      debugPdfPreviewBackend = backend;
      addTearDown(() => debugPdfPreviewBackend = previous);
      final app = _PdfApp(_rows('已完成\n$_citation'))
        ..existingPaths = {'/demo/审计 报告.pdf'};
      await _openPage(tester, app);

      expect(find.byKey(_cardKey), findsOneWidget);
      expect(
        find.textContaining('zcode-file-citation', findRichText: true),
        findsNothing,
      );
      expect(app.existenceCalls, 1);
      expect(app.rangeCalls, 0, reason: '渲染阶段不得预取 PDF 内容');
      expect(app.fileChangesCalls, 0);

      await tester.tap(find.byKey(_cardKey));
      await _pump(tester);
      expect(find.byType(ArtifactPdfPage), findsOneWidget);
      expect(backend.opened, hasLength(1));
      expect(backend.opened.single, _pdfBytes);
      expect(app.statCalls, 2);
      expect(app.rangeCalls, greaterThan(0));
      expect(app.attachmentCalls, 0);
      expect(app.fileChangesCalls, 0);
    });

    testWidgets('正文 citation 链接与卡片共用 PDF 打开动作', (tester) async {
      final previous = debugPdfPreviewBackend;
      final backend = _PdfBackend();
      debugPdfPreviewBackend = backend;
      addTearDown(() => debugPdfPreviewBackend = previous);
      final app = _PdfApp(_rows(_citation));
      await _openPage(tester, app);

      expect(find.byKey(_cardKey), findsNothing);
      final link = find.text('审计 报告.pdf', findRichText: true);
      expect(link, findsOneWidget);
      await tester.tap(link);
      await _pump(tester);
      expect(find.byType(ArtifactPdfPage), findsOneWidget);
      expect(backend.opened, hasLength(1));
      expect(app.attachmentCalls, 0);
    });

    testWidgets('streaming/failed 不出卡，interrupted 可以恢复卡片', (tester) async {
      for (final state in ['streaming', 'failed']) {
        final app = _PdfApp(_rows(_citation, state: state))
          ..existingPaths = {'/demo/审计 报告.pdf'};
        await _openPage(tester, app);
        expect(find.byKey(_cardKey), findsNothing);
        expect(app.existenceCalls, 0);
        await tester.pumpWidget(const SizedBox.shrink());
      }
      final interrupted = _PdfApp(_rows(_citation, state: 'interrupted'))
        ..existingPaths = {'/demo/审计 报告.pdf'};
      await _openPage(tester, interrupted);
      expect(find.byKey(_cardKey), findsOneWidget);
    });

    testWidgets('离线不校验，恢复在线后同一页面出卡', (tester) async {
      final app = _PdfApp(_rows(_citation), online: false)
        ..existingPaths = {'/demo/审计 报告.pdf'};
      await _openPage(tester, app);
      expect(find.byKey(_cardKey), findsNothing);
      expect(app.existenceCalls, 0);

      app.online = true;
      app.notifyListeners();
      await _pump(tester);
      expect(find.byKey(_cardKey), findsOneWidget);
      expect(app.existenceCalls, 1);
    });

    testWidgets('等价重建复用存在性缓存，展开后仍只有一张卡', (tester) async {
      final app = _PdfApp(_rows('已完成\n$_citation'))
        ..existingPaths = {'/demo/审计 报告.pdf'};
      await _openPage(tester, app);
      expect(app.existenceCalls, 1);
      app.notifyListeners();
      await _pump(tester);
      expect(app.existenceCalls, 1);

      final processed = find.text('已处理');
      if (processed.evaluate().isNotEmpty) {
        await tester.tap(processed.last);
        await _pump(tester);
      }
      expect(find.byKey(_cardKey), findsOneWidget);
      expect(app.existenceCalls, 1);
    });

    testWidgets('Home 相对 citation 使用 Host Home，正文不裸显指令', (tester) async {
      final app = _PdfApp(
        _rows('::zcode-file-citation{path="~/报告.pdf", purpose="output"}'),
      )..existingPaths = {'/opt/sample-home/报告.pdf'};
      await _openPage(tester, app);
      expect(
        find.byKey(
          const ValueKey('assistant-pdf-card-/opt/sample-home/报告.pdf'),
        ),
        findsOneWidget,
      );
      expect(app.homeCalls, 1);
      expect(
        find.textContaining('zcode-file-citation', findRichText: true),
        findsNothing,
      );
    });

    testWidgets('12 个真实 PDF 引用只显示官方上限 10 张', (tester) async {
      final paths = List.generate(12, (index) => '/demo/r${index + 1}.pdf');
      final text = paths
          .map((path) => '[${path.split('/').last}]($path)')
          .join('\n');
      final app = _PdfApp(_rows(text))..existingPaths = paths.toSet();
      await _openPage(tester, app);
      expect(find.byType(AssistantPdfCard), findsNWidgets(10));
      expect(app.rangeCalls, 0);
      expect(app.existenceCalls, 1);
    });
    testWidgets('运行中但最新正文已 complete，仍按官方出卡', (tester) async {
      final app = _PdfApp(_rows(_citation, headerState: 'running'))
        ..existingPaths = {'/demo/审计 报告.pdf'};
      await _openPage(tester, app);
      expect(find.byKey(_cardKey), findsOneWidget);
      expect(app.existenceCalls, 1);
    });

    testWidgets('Windows 正斜杠＋空格／括号正文可预览且无裸 Markdown', (tester) async {
      const path = 'C:/demo/审计 报告(终版).pdf';
      const fileName = '审计 报告(终版).pdf';
      const source =
          r'::zcode-file-citation{path="C:\demo\审计 报告(终版).pdf", purpose="output"}';
      final previous = debugPdfPreviewBackend;
      final backend = _PdfBackend();
      debugPdfPreviewBackend = backend;
      addTearDown(() => debugPdfPreviewBackend = previous);
      final app = _PdfApp(_rows(source), workspacePath: r'C:\demo')
        ..existingPaths = {path};
      await _openPage(tester, app);
      expect(
        find.byKey(const ValueKey('assistant-pdf-card-c:/demo/审计 报告(终版).pdf')),
        findsOneWidget,
      );
      expect(find.textContaining('C:/demo', findRichText: true), findsNothing);
      expect(
        find.textContaining('zcode-file-citation', findRichText: true),
        findsNothing,
      );
      await _tapBodyLink(tester, fileName);
      await _pump(tester);
      expect(find.textContaining('PDF 路径无效'), findsNothing);
      expect(app.statCalls, greaterThan(0), reason: '正文链接未进入 PDF resolver');
      expect(find.byType(ArtifactPdfPage), findsOneWidget);
      expect(backend.opened, hasLength(1));
    });

    testWidgets('普通 Markdown 的 PDF 相对／裸名／Home／file URL 均可点', (tester) async {
      final previous = debugPdfPreviewBackend;
      final backend = _PdfBackend();
      debugPdfPreviewBackend = backend;
      addTearDown(() => debugPdfPreviewBackend = previous);
      final cases = <(String, String, String)>[
        ('[相对](<reports/审计 报告.pdf>)', '/demo/reports/审计 报告.pdf', '相对'),
        ('[无空格](reports/plain.pdf)', '/demo/reports/plain.pdf', '无空格'),
        ('[裸名](bare.pdf)', '/demo/bare.pdf', '裸名'),
        ('[Home](~/home.pdf)', '/opt/sample-home/home.pdf', 'Home'),
        ('[File](file:///C:/demo/a.pdf)', 'C:/demo/a.pdf', 'File'),
      ];
      var opened = 0;
      for (final (source, resolved, label) in cases) {
        final app = _PdfApp(_rows(source))..existingPaths = {resolved};
        await _openPage(tester, app);
        expect(
          find.byKey(
            ValueKey('assistant-pdf-card-${assistantPdfPathKey(resolved)}'),
          ),
          findsOneWidget,
          reason: source,
        );
        await _tapBodyLink(tester, label);
        await _pump(tester);
        expect(find.text('PDF 路径无效或不受支持'), findsNothing, reason: source);
        expect(app.statCalls, greaterThan(0), reason: source);
        opened++;
        expect(find.byType(ArtifactPdfPage), findsOneWidget, reason: source);
        expect(backend.opened, hasLength(opened));
        expect(find.textContaining('链接：'), findsNothing);
        await tester.pageBack();
        await _pump(tester);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('引用在较早正文段，最新正文段仍只出一张卡', (tester) async {
      final rows = _rows('前文\n$_citation')
        ..add({
          'rowId': 4,
          'kind': 'assistantText',
          'state': 'complete',
          'text': '最终说明',
        });
      final app = _PdfApp(rows)..existingPaths = {'/demo/审计 报告.pdf'};
      await _openPage(tester, app);
      expect(find.byKey(_cardKey), findsOneWidget);
      expect(app.existenceCalls, 1);
    });

    testWidgets('Home 路径从离线缓存恢复后会重新查询并出卡', (tester) async {
      final app = _PdfApp(
        _rows('::zcode-file-citation{path="~/报告.pdf"}'),
        online: false,
      )..existingPaths = {'/opt/sample-home/报告.pdf'};
      await _openPage(tester, app);
      expect(app.homeCalls, 0);
      app.online = true;
      app.notifyListeners();
      await _pump(tester);
      expect(app.homeCalls, 1);
      expect(
        find.byKey(
          const ValueKey('assistant-pdf-card-/opt/sample-home/报告.pdf'),
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('zcode-file-citation', findRichText: true),
        findsNothing,
      );
    });

    test('存在性缓存 60 秒后失效，文件删除会重新校验', () async {
      var now = 0;
      final cache = AssistantPdfPreviewCache(nowMs: () => now);
      final app = _PdfApp(_rows(_citation))
        ..existingPaths = {'/demo/审计 报告.pdf'};
      Future<List<AssistantPdfReference>> validate() => cache.validate(
        app: app,
        text: _citation,
        workspacePath: '/demo',
        sessionId: 's1',
        logEpoch: 'epoch-1',
        header: const {'rowId': 2, 'entityId': 'turn-1'},
      );
      expect(await validate(), hasLength(1));
      expect(await validate(), hasLength(1));
      expect(app.existenceCalls, 1);
      now += 60001;
      app.existingPaths = const {};
      expect(await validate(), isEmpty);
      expect(app.existenceCalls, 2);
    });

    test('Host 实例或工作区身份变化必须重新校验', () async {
      final cache = AssistantPdfPreviewCache();
      final app = _PdfApp(_rows(_citation))
        ..existingPaths = {'/demo/审计 报告.pdf'}
        ..bridgeOverride = _TestBridge();
      Future<void> validate() => cache.validate(
        app: app,
        text: _citation,
        workspacePath: '/demo',
        sessionId: 's1',
        logEpoch: 'epoch-1',
        header: const {'rowId': 2, 'entityId': 'turn-1'},
      );
      await validate();
      expect(app.existenceCalls, 1);
      await validate();
      expect(app.existenceCalls, 1);
      app.bridgeOverride!.recovered.value += 1;
      await validate();
      expect(app.existenceCalls, 2);
      app.bridgeOverride = _TestBridge();
      await validate();
      expect(app.existenceCalls, 3);
      app.workspaceIdentity = 'remote-demo';
      await validate();
      expect(app.existenceCalls, 4);
    });

    testWidgets('正文切换 PDF 时旧卡立即消失，新校验完成才显示新卡', (tester) async {
      const sourceA =
          '::zcode-file-citation{path="/demo/a.pdf", purpose="output"}';
      const sourceB =
          '::zcode-file-citation{path="/demo/b.pdf", purpose="output"}';
      final app = _PdfApp(_rows(sourceA))
        ..existingPaths = {'/demo/a.pdf', '/demo/b.pdf'};
      final cache = AssistantPdfPreviewCache();
      var cardsText = sourceA;
      late StateSetter setCardsText;
      await tester.pumpWidget(
        AppStateScope(
          app: app,
          child: MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  setCardsText = setState;
                  return AssistantPdfPreviewCards(
                    text: cardsText,
                    workspacePath: '/demo',
                    sessionId: 's1',
                    logEpoch: 'epoch-1',
                    header: const {'rowId': 2, 'entityId': 'turn-1'},
                    cache: cache,
                  );
                },
              ),
            ),
          ),
        ),
      );
      await _pump(tester);
      expect(
        find.byKey(const ValueKey('assistant-pdf-card-/demo/a.pdf')),
        findsOneWidget,
      );
      final gate = Completer<void>();
      app.existenceGate = gate;
      setCardsText(() => cardsText = sourceB);
      await tester.pump();
      expect(
        find.byKey(const ValueKey('assistant-pdf-card-/demo/a.pdf')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('assistant-pdf-card-/demo/b.pdf')),
        findsNothing,
      );
      gate.complete();
      await _pump(tester);
      expect(
        find.byKey(const ValueKey('assistant-pdf-card-/demo/b.pdf')),
        findsOneWidget,
      );
    });

    testWidgets('同正文 TTL 重验在飞时保留上一份卡片，不闪没', (tester) async {
      var now = 0;
      final cache = AssistantPdfPreviewCache(nowMs: () => now);
      final app = _PdfApp(_rows(_citation))
        ..existingPaths = {'/demo/审计 报告.pdf'};
      late StateSetter bump;
      await tester.pumpWidget(
        AppStateScope(
          app: app,
          child: MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  bump = setState;
                  return AssistantPdfPreviewCards(
                    text: _citation,
                    workspacePath: '/demo',
                    sessionId: 's1',
                    logEpoch: 'epoch-1',
                    header: const {'rowId': 2, 'entityId': 'turn-1'},
                    cache: cache,
                  );
                },
              ),
            ),
          ),
        ),
      );
      await _pump(tester);
      expect(find.byKey(_cardKey), findsOneWidget);
      expect(app.existenceCalls, 1);
      final gate = Completer<void>();
      app.existenceGate = gate;
      now = 60001;
      bump(() {});
      await tester.pump();
      expect(
        find.byKey(_cardKey),
        findsOneWidget,
        reason: 'TTL 重验在飞而正文未变，不得先用空白替换卡片',
      );
      gate.complete();
      await _pump(tester);
      expect(find.byKey(_cardKey), findsOneWidget);
      expect(app.existenceCalls, 2);
    });

    testWidgets('离线 Home citation 降级为文件名，不裸露协议且不出卡', (tester) async {
      final app = _PdfApp(
        _rows('::zcode-file-citation{path="~/报告.pdf"}'),
        online: false,
      )..existingPaths = {'/opt/sample-home/报告.pdf'};
      await _openPage(tester, app);
      expect(
        find.textContaining('zcode-file-citation', findRichText: true),
        findsNothing,
      );
      expect(find.textContaining('报告.pdf', findRichText: true), findsWidgets);
      expect(find.byType(AssistantPdfCard), findsNothing);
      expect(app.statCalls, 0);
    });

    testWidgets('正文 PDF 离线 Home、无 Host Home 与越界路径零读取并提示', (tester) async {
      final cases = <(String, bool, String?, String)>[
        ('[Home](~/a.pdf)', false, '/opt/sample-home', '当前未连接电脑，无法预览 PDF'),
        ('[Home](~/b.pdf)', true, null, 'PDF 路径无效或不受支持'),
        ('[越界](../outside.pdf)', true, '/opt/sample-home', 'PDF 路径无效或不受支持'),
      ];
      for (final (source, online, home, expected) in cases) {
        final app = _PdfApp(_rows(source), online: online)..home = home;
        await _openPage(tester, app);
        await _tapBodyLink(tester, source.substring(1, source.indexOf(']')));
        await _pump(tester);
        expect(find.text(expected), findsOneWidget, reason: source);
        expect(app.statCalls, 0, reason: source);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('存在性失败后不崩溃，下次重建会重试', (tester) async {
      final app = _PdfApp(_rows(_citation))
        ..existingPaths = {'/demo/审计 报告.pdf'}
        ..existenceError = StateError('offline');
      await _openPage(tester, app);
      expect(find.byKey(_cardKey), findsNothing);
      app.existenceError = null;
      app.notifyListeners();
      await _pump(tester);
      expect(app.existenceCalls, 2);
      expect(find.byKey(_cardKey), findsOneWidget);
    });

    testWidgets('正文链接双击只读取并打开一次', (tester) async {
      final previous = debugPdfPreviewBackend;
      final backend = _PdfBackend();
      debugPdfPreviewBackend = backend;
      addTearDown(() => debugPdfPreviewBackend = previous);
      final gate = Completer<void>();
      final app = _PdfApp(_rows(_citation))..readGate = gate;
      await _openPage(tester, app);
      final link = find.text('审计 报告.pdf', findRichText: true);
      await tester.tap(link);
      await tester.tap(link);
      await tester.pump();
      expect(app.rangeCalls, 1);
      gate.complete();
      await _pump(tester);
      expect(find.byType(ArtifactPdfPage), findsOneWidget);
      expect(backend.opened, hasLength(1));
    });

    testWidgets('读取中离开会话后不再推 PDF 页', (tester) async {
      final gate = Completer<void>();
      final app = _PdfApp(_rows(_citation))..readGate = gate;
      await _openPage(tester, app);
      await tester.tap(find.text('审计 报告.pdf', findRichText: true));
      await tester.pump();
      expect(app.rangeCalls, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      gate.complete();
      await _pump(tester);
      expect(find.byType(ArtifactPdfPage), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('离线与不支持的设备均有明确提示且不读取', (tester) async {
      final offline = _PdfApp(_rows(_citation), online: false);
      await _openDirectCard(tester, offline, AssistantPdfPreviewCache());
      await tester.tap(
        find.byKey(const ValueKey('assistant-pdf-card-/demo/a.pdf')),
      );
      await _pump(tester);
      expect(find.text('当前未连接电脑，无法预览 PDF'), findsOneWidget);
      expect(offline.statCalls, 0);
      await tester.pumpWidget(const SizedBox.shrink());

      debugDefaultTargetPlatformOverride = TargetPlatform.fuchsia;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final unsupported = _PdfApp(_rows(_citation));
      await _openDirectCard(tester, unsupported, AssistantPdfPreviewCache());
      await tester.tap(
        find.byKey(const ValueKey('assistant-pdf-card-/demo/a.pdf')),
      );
      await _pump(tester);
      expect(find.text('当前设备不支持应用内 PDF 预览，请在电脑端查看'), findsOneWidget);
      expect(unsupported.statCalls, 0);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('Host 读取错误逐类显示人话提示', (tester) async {
      final cases = <(String, void Function(_PdfApp))>[
        ('该 PDF 已不存在或无法读取', (app) => app.statScript = [null]),
        (
          'PDF 超过 16MB，暂不支持应用内预览，可在电脑端查看',
          (app) => app.statScript = [
            {'type': 'file', 'size': hostPdfPreviewMaxBytes + 1},
          ],
        ),
        (
          'PDF 在读取期间发生变化，请重试',
          (app) => app.statScript = [
            {'type': 'file', 'size': app.bytes.length, 'mtimeMs': 1},
            {'type': 'file', 'size': app.bytes.length, 'mtimeMs': 2},
          ],
        ),
        (
          '无法预览 PDF：文件为空或格式无效',
          (app) => app.bytes = Uint8List.fromList('NOTPDF!!'.codeUnits),
        ),
        (
          'PDF 读取失败，请重试或在电脑端查看',
          (app) => app.statError = StateError('synthetic'),
        ),
      ];
      for (final (expected, configure) in cases) {
        final app = _PdfApp(_rows(_citation));
        configure(app);
        await _openDirectCard(tester, app, AssistantPdfPreviewCache());
        await tester.tap(
          find.byKey(const ValueKey('assistant-pdf-card-/demo/a.pdf')),
        );
        await _pump(tester);
        expect(find.text(expected), findsOneWidget, reason: expected);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });
    testWidgets('收起态运行→完成不换正文缓存，也能在原地出卡', (tester) async {
      final app = _PdfApp(_rows(_citation))
        ..existingPaths = {'/demo/审计 报告.pdf'};
      final header = <String, dynamic>{
        'rowId': 2,
        'kind': 'turnHeader',
        'state': 'running',
        'entityId': 'turn-1',
      };
      final row = <String, dynamic>{
        'rowId': 3,
        'kind': 'assistantText',
        'state': 'streaming',
        'text': _citation,
      };
      var work = buildChatItems([header, row])
          .whereType<TurnBarItem>()
          .single
          .work;
      final cache = AssistantPdfPreviewCache();
      Widget host() => AppStateScope(
        app: app,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: TurnBar(
              sessionId: 's1',
              work: work,
              showTools: false,
              firstSeenOf: (_) => null,
              toolOpen: const {},
              elapsedMsOf: (_) => null,
              openSession: (
                _, {
                required sessionId,
                required title,
                required readOnly,
              }) async {},
              pdfPreviewCache: cache,
              workspacePath: '/demo',
              logEpoch: 'epoch-1',
            ),
          ),
        ),
      );
      await tester.pumpWidget(host());
      await _pump(tester);
      expect(find.byKey(_cardKey), findsNothing);
      row['state'] = 'complete';
      header['state'] = 'completedSuccess';
      work = buildChatItems([header, row]).whereType<TurnBarItem>().single.work;
      await tester.pumpWidget(host());
      await _pump(tester);
      expect(find.byKey(_cardKey), findsOneWidget);
      expect(app.existenceCalls, 1);
    });

    testWidgets('卡片按每轮最新终态正文投影，历史轮不被全局末轮抹掉', (tester) async {
      final rows = <Map<String, dynamic>>[
        {'rowId': 1, 'kind': 'userInput', 'text': '一'},
        {
          'rowId': 2,
          'kind': 'turnHeader',
          'state': 'completedSuccess',
          'entityId': 'turn-1',
        },
        {
          'rowId': 3,
          'kind': 'assistantText',
          'state': 'complete',
          'text': '[old.pdf](/demo/old.pdf)',
        },
        {'rowId': 4, 'kind': 'userInput', 'text': '二'},
        {
          'rowId': 5,
          'kind': 'turnHeader',
          'state': 'completedSuccess',
          'entityId': 'turn-2',
        },
        {
          'rowId': 6,
          'kind': 'assistantText',
          'state': 'complete',
          'text': '[new.pdf](/demo/new.pdf)',
        },
      ];
      final app = _PdfApp(rows)
        ..existingPaths = {'/demo/old.pdf', '/demo/new.pdf'};
      await _openPage(tester, app);
      expect(find.byType(AssistantPdfCard), findsNWidgets(2));
      expect(app.existenceCalls, 2);
      await tester.pumpWidget(const SizedBox.shrink());

      rows[4]['state'] = 'running';
      rows[5]['state'] = 'streaming';
      final running = _PdfApp(rows)
        ..existingPaths = {'/demo/old.pdf', '/demo/new.pdf'};
      await _openPage(tester, running);
      expect(find.byType(AssistantPdfCard), findsOneWidget);
      expect(running.existenceCalls, 1);
    });
    testWidgets('guided 计划工具不产生幽灵 PDF 卡', (tester) async {
      final app = _PdfApp([
        {'rowId': 1, 'kind': 'userInput', 'text': '规划'},
        {
          'rowId': 2,
          'kind': 'turnHeader',
          'state': 'completedSuccess',
          'entityId': 'turn-guided',
        },
        {
          'rowId': 3,
          'kind': 'assistantText',
          'state': 'complete',
          'text': '已规划',
        },
        {
          'rowId': 4,
          'kind': 'toolCall',
          'toolName': 'ExitPlanMode',
          'output': {'plan': '[plan.pdf](/demo/plan.pdf)'},
        },
        {'rowId': 5, 'kind': 'userInput', 'guided': true, 'text': '执行'},
        {
          'rowId': 6,
          'kind': 'assistantText',
          'state': 'complete',
          'text': '已执行',
        },
      ])..existingPaths = {'/demo/plan.pdf'};
      await _openPage(tester, app);
      expect(find.byType(AssistantPdfCard), findsNothing);
      expect(app.existenceCalls, 0);
    });

    testWidgets('guided 尾段只有工具时，前段终态 PDF 卡仍保留', (tester) async {
      final app = _PdfApp([
        {'rowId': 1, 'kind': 'userInput', 'text': '生成'},
        {
          'rowId': 2,
          'kind': 'turnHeader',
          'state': 'completedSuccess',
          'entityId': 'turn-guided',
        },
        {
          'rowId': 3,
          'kind': 'assistantText',
          'state': 'complete',
          'text': _citation,
        },
        {'rowId': 4, 'kind': 'userInput', 'guided': true, 'text': '继续'},
        {
          'rowId': 5,
          'kind': 'toolCall',
          'toolName': 'Bash',
          'status': 'completed',
          'inputText': 'echo done',
          'output': 'done',
        },
      ])..existingPaths = {'/demo/审计 报告.pdf'};
      await _openPage(tester, app);
      expect(find.byKey(_cardKey), findsOneWidget);
      expect(app.existenceCalls, 1);
    });

    testWidgets('MarkdownView 不改写 ~~~ 与 HTML 代码块里的 PDF 链接', (tester) async {
      const source =
          '~~~md\n[报告](reports/审计 报告.pdf)\n~~~\n'
          '<pre>[代码](reports/代码.pdf)</pre>';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MarkdownView(data: source, onOpenPdf: (_) async {}),
          ),
        ),
      );
      await tester.pump();
      final body = tester.widget<MarkdownBody>(find.byType(MarkdownBody));
      expect(body.data, source);
      expect(body.data, isNot(contains('%E5')));
      expect(body.data, isNot(contains('%20')));
    });
  });

  group('Agent PDF 卡片真字体采集', () {
    setUpAll(loadRealFonts);

    Future<void> capture(
      WidgetTester tester,
      String name,
      Brightness brightness, {
      bool english = false,
      bool narrow = false,
    }) async {
      tester.view.physicalSize = Size(narrow ? 320 : 375, narrow ? 700 : 806);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      if (narrow) {
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      if (english) {
        L10n.setTestLocale('en-US');
        addTearDown(() => L10n.setTestLocale('zh-CN'));
      }
      const fileName = 'quarterly-report.pdf';
      final app = _PdfApp(
        _rows(
          '${english ? 'PDF generated.' : 'PDF 已生成，可直接在对话内预览。'}\n'
          '::zcode-file-citation{path="/demo/$fileName", purpose="output"}',
        ),
      )..existingPaths = {'/demo/$fileName'};
      app.activeProfile = AccountV2Profile(
        deviceSid: 'demo-device',
        label: 'Demo computer',
        addedAt: DateTime(2026, 1, 1),
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: realFontShotKey,
          child: AppStateScope(
            app: app,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: reviewTheme(brightness),
              home: const ConversationPage(sessionId: 's1', title: 'Agent PDF'),
            ),
          ),
        ),
      );
      await _pump(tester);
      expect(find.byType(AssistantPdfCard), findsOneWidget);
      await snapWithRealFonts(tester, name);
    }

    testWidgets('浅色', (tester) async {
      await capture(tester, 'assistant-pdf-card-light', Brightness.light);
    });
    testWidgets('深色', (tester) async {
      await capture(tester, 'assistant-pdf-card-dark', Brightness.dark);
    });
    testWidgets('英文 320dp + 1.3x', (tester) async {
      await capture(
        tester,
        'assistant-pdf-card-en-w320-s13',
        Brightness.dark,
        english: true,
        narrow: true,
      );
    });
  });
}
