import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/external_quota.dart';
import 'package:zpocket/core/official_account_quota.dart';
import 'package:zpocket/core/pdf_preview_client.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/transport/channel_client.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/rpc_frame_transport.dart';
import 'package:zpocket/ui/artifact_pdf_page.dart';
import 'package:zpocket/ui/file_preview.dart';
import 'package:zpocket/ui/quota_banner.dart';
import 'package:zpocket/ui/usage_page.dart';
import 'package:zpocket/ui/usage_quick_sheet.dart';

import 'real_font_snapshot.dart';

/// 加油包与附件预览界面的真字体采集：用量页加油包、速览加油包格、个人额度横幅、
/// 文本附件与 PDF 附件预览。字体不可用时跳过落盘，逻辑断言照常。
class _Channel extends ChannelClient {
  _Channel() : super(sendBody: (_) {});

  @override
  Future<dynamic> call(
    String channel,
    String method,
    List<Object?> args, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    switch (method) {
      case 'getEntitlementSnapshot':
        return {
          'authenticated': true,
          'provider': {'id': 'account:bigmodel-individual-coding-plan'},
          'subscription': {
            'details': [
              {'productName': 'Coding Pro'},
            ],
          },
          'quota': {
            'level': 'pro',
            'limits': [
              {'type': 'TOKENS_LIMIT', 'unit': 3, 'number': 5, 'percentage': 40},
              {'type': 'TOKENS_LIMIT', 'unit': 6, 'percentage': 30},
            ],
          },
        };
      case 'getCodingPlanUsageSnapshot':
        return {
          'activity': {'summary': <String, dynamic>{}},
        };
      case 'getSnapshot':
        return {
          'codingPlanBoosterPack': {'bigmodel': true},
        };
      case 'getCodingPlanCredits':
        return const {
          'balance': {
            'remainingPercent': 37.25,
            'packageCount': 2,
            'nearestExpireTime': '2026-12-31T12:30:00+08:00',
          },
        };
      default:
        return const {};
    }
  }
}

class _Bridge implements BridgeSession {
  final _Channel channel = _Channel();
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
  ChannelClient get channels => channel;
  @override
  String? get workspaceKey => 'ws-credits-capture';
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

class _App extends AppState {
  @override
  final BridgeSession bridge = _Bridge();
}

Widget _root(AppState app, Widget home, Brightness brightness) =>
    RepaintBoundary(
      key: realFontShotKey,
      child: AppStateScope(
        app: app,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: reviewTheme(brightness),
          home: home,
        ),
      ),
    );

Future<void> _settle(WidgetTester tester, [int frames = 18]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void _size(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

class _PdfBackend implements PdfPreviewBackend {
  final png = File(
    'test/fixtures/pdf_preview_page.png',
  ).readAsBytesSync();
  @override
  Future<PdfDocumentHandle> open(Uint8List bytes) async =>
      const PdfDocumentHandle(handle: 'doc', pageCount: 2);
  @override
  Future<Uint8List> renderPage(
    String handle,
    int pageIndex, {
    int maxWidth = 1440,
  }) async => png;
  @override
  Future<void> close(String handle) async {}
}

void main() {
  setUpAll(loadRealFonts);
  setUp(() {
    // 未 mock 的安全存储 Future 不完成，速览会一直停在账号列表加载态。
    FlutterSecureStorage.setMockInitialValues({});
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    final tag = brightness == Brightness.light ? 'light' : 'dark';
    testWidgets('采集：用量页加油包（$tag）', (tester) async {
      _size(tester, const Size(375, 806));
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('companion/timezone'),
        (_) async => 'Asia/Shanghai',
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('companion/timezone'),
          null,
        );
      });
      final app = _App()..uiPrefs.debugMarkLoadedForTest();
      await tester.pumpWidget(_root(app, const UsagePage(), brightness));
      await _settle(tester, 22);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('usage-credits-card')),
        250,
        scrollable: find
            .descendant(
              of: find.byType(RefreshIndicator),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await _settle(tester, 4);
      expect(find.text('剩余 37.3% · 2 包'), findsOneWidget);
      await snapWithRealFonts(tester, 'usage-credits-$tag');
    });

    testWidgets('采集：速览加油包格（$tag）', (tester) async {
      _size(tester, const Size(375, 806));
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('companion/timezone'),
        (_) async => 'Asia/Shanghai',
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('companion/timezone'),
          null,
        );
      });
      final app = _App()..uiPrefs.markMemoryReady();
      late BuildContext ctx;
      await tester.pumpWidget(
        _root(
          app,
          Builder(
            builder: (context) {
              ctx = context;
              return Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () => showUsageQuickSheet(
                      ctx,
                      externalClient: ExternalQuotaClient(),
                      startPlanClient: OfficialStartPlanDirectClient(
                        httpGet: (uri, headers) async =>
                            (statusCode: 500, body: ''),
                      ),
                    ),
                    child: const Text('open'),
                  ),
                ),
              );
            },
          ),
          brightness,
        ),
      );
      await tester.tap(find.text('open'));
      await _settle(tester, 22);
      expect(
        find.byKey(const ValueKey('usage-quick-official-card')),
        findsOneWidget,
        reason: '官方个人额度卡须先入画',
      );
      expect(find.text('加油包'), findsOneWidget);
      expect(find.text('剩余 37.3%'), findsOneWidget);
      await snapWithRealFonts(tester, 'usage-quick-credits-$tag');
    });

    testWidgets('采集：个人额度耗尽后自动使用加油包横幅（$tag）', (tester) async {
      _size(tester, const Size(375, 240));
      final state = buildPersonalQuotaBannerState(
        {
          'authenticated': true,
          'provider': {'id': 'account:bigmodel-individual-coding-plan'},
          'subscription': {
            'details': [
              {'productName': 'Coding Pro'},
            ],
          },
          'quota': {
            'limits': [
              {
                'type': 'TOKENS_LIMIT',
                'unit': 3,
                'number': 5,
                'percentage': 100,
              },
            ],
          },
        },
        activeProviderId: 'account:bigmodel-individual-coding-plan',
        credits: const {
          'balance': {'remainingPercent': 35, 'packageCount': 2},
        },
        creditsRolloutEnabled: true,
      );
      expect(state, isNotNull);
      await tester.pumpWidget(
        RepaintBoundary(
          key: realFontShotKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: reviewTheme(brightness),
            home: Scaffold(
              body: QuotaBanner(
                state: state!,
                dismissedKeys: const {},
                onDismiss: () {},
              ),
            ),
          ),
        ),
      );
      await _settle(tester, 4);
      expect(find.textContaining('自动使用加油包'), findsOneWidget);
      await snapWithRealFonts(tester, 'personal-credits-banner-$tag');
    });
  }

  testWidgets('采集：文本附件预览（浅色）', (tester) async {
    _size(tester, const Size(375, 806));
    await tester.pumpWidget(
      RepaintBoundary(
        key: realFontShotKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: reviewTheme(Brightness.light),
          home: const TextFilePreviewPage(
            title: 'release-notes.md',
            fileName: 'release-notes.md',
            content: '# 发布说明\n\n- 支持文本与 PDF 附件预览\n- 中文、emoji 🌟 与代码\n\n```json\n{"enabled": true}\n```',
          ),
        ),
      ),
    );
    await _settle(tester, 4);
    expect(find.textContaining('支持文本与 PDF 附件预览'), findsOneWidget);
    await snapWithRealFonts(tester, 'attachment-text-preview-light');
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    final tag = brightness == Brightness.light ? 'light' : 'dark';
    testWidgets('采集：PDF 附件预览（$tag）', (tester) async {
      _size(tester, const Size(375, 806));
      final previous = debugPdfPreviewBackend;
      final backend = _PdfBackend();
      debugPdfPreviewBackend = backend;
      addTearDown(() => debugPdfPreviewBackend = previous);
      await tester.pumpWidget(
        RepaintBoundary(
          key: realFontShotKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: reviewTheme(brightness),
            home: ArtifactPdfPage(
              title: 'quarterly-report.pdf',
              bytes: Uint8List.fromList(const [37, 80, 68, 70]),
              backend: backend,
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        await precacheImage(
          ResizeImage.resizeIfNeeded(563, null, MemoryImage(backend.png)),
          tester.element(find.byType(ArtifactPdfPage)),
        );
      });
      await _settle(tester, 12);
      expect(find.text('1 / 2'), findsOneWidget);
      await snapWithRealFonts(tester, 'attachment-pdf-preview-$tag');
    });
  }
}
