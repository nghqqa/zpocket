import 'package:flutter/material.dart' hide Text;
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/localized_text.dart';
import 'package:zpocket/core/oem_vendor.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/marketing_client.dart';
import 'package:zpocket/ui/diff_viewer_page.dart';
import 'package:zpocket/ui/device_list_page.dart';
import 'package:zpocket/ui/goal_panel.dart';
import 'package:zpocket/ui/inline_diff_preview.dart';
import 'package:zpocket/ui/interaction_banner.dart';
import 'package:zpocket/ui/login_page.dart';
import 'package:zpocket/ui/marketing_captcha_page.dart';
import 'package:zpocket/ui/notify_guide_page.dart';
import 'package:zpocket/ui/profiles_sheet.dart';
import 'package:zpocket/ui/conversation_page.dart';
import 'package:zpocket/ui/subagent_list_sheet.dart';
import 'package:zpocket/ui/voice_input_sheet.dart';

class _DiffApp extends AppState {
  @override
  Future<dynamic> fileChanges(
    String sessionId, {
    required Map<String, dynamic> target,
  }) async {
    return {'items': const []};
  }
}

class _SubagentApp extends AppState {
  @override
  Future<Map<String, dynamic>?> sessionSubagents(
    String sessionId, {
    String? endedCursor,
    int endedLimit = 20,
  }) async {
    return {
      'running': const [],
      'ended': {'items': const [], 'total': 0},
    };
  }
}

void _expectNoMissing(String label) {
  expect(
    L10n.missingTranslations,
    isEmpty,
    reason: '$label 英文未命中：${L10n.missingTranslations.join(' | ')}',
  );
  L10n.resetForTest();
}

void main() {
  tearDown(L10n.resetForTest);

  testWidgets('英文·DeviceListPage 加载态无未翻译项', (tester) async {
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    await tester.pumpWidget(
      AppStateScope(
        app: AppState()..loaded = true,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const DeviceListPage(),
        ),
      ),
    );
    await tester.pump();
    _expectNoMissing('DeviceListPage');
  });

  testWidgets('英文·LoginPage 降级态无未翻译项', (tester) async {
    LoginPage.debugDisableWebView = true;
    addTearDown(() => LoginPage.debugDisableWebView = false);
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    await tester.pumpWidget(
      AppStateScope(
        app: AppState()..loaded = true,
        child: MaterialApp(theme: buildAppTheme(), home: const LoginPage()),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    _expectNoMissing('LoginPage');
  });

  testWidgets('英文·ProfilesSheet 空清单无未翻译项', (tester) async {
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    await tester.pumpWidget(
      AppStateScope(
        app: AppState()..loaded = true,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showProfilesSheet(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    _expectNoMissing('ProfilesSheet');
  });

  testWidgets('英文·GoalPanel 无未翻译项', (tester) async {
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    final state = ConversationState()
      ..snapshot = {
        'goal': {
          'objective': '示例目标',
          'status': 'active',
          'iteration': 1,
          'timeUsedSeconds': 60,
        },
      };
    await tester.pumpWidget(
      AppStateScope(
        app: AppState()..loaded = true,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: GoalPanel(state: state, sessionId: 's1'),
          ),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    _expectNoMissing('GoalPanel');
  });

  testWidgets('英文·DiffViewerPage 空态无未翻译项', (tester) async {
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    await tester.pumpWidget(
      AppStateScope(
        app: _DiffApp()..loaded = true,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const DiffViewerPage(sessionId: 's1'),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    _expectNoMissing('DiffViewerPage');
  });

  testWidgets('英文·NotifyGuidePage 无未翻译项（含 notify-guide-oem-1 各档）', (
    tester,
  ) async {
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const NotifyGuidePage()),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    _expectNoMissing('NotifyGuidePage');
    // 厂商档位文案（oem_vendor.dart 新增档）全部过一遍英文命中。
    for (final vendor in OemVendor.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: NotifyGuidePage(vendorOverrideForTest: vendor),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      _expectNoMissing('NotifyGuidePage(${vendor.name})');
    }
  });

  testWidgets('英文·VoiceInputSheet 失败降级无未翻译项', (tester) async {
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(body: VoiceInputSheet(onSend: (_) {})),
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    _expectNoMissing('VoiceInputSheet');
  });

  testWidgets('英文·SubagentListSheet 空态无未翻译项', (tester) async {
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    await tester.pumpWidget(
      AppStateScope(
        app: _SubagentApp()..loaded = true,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showSubagentListSheet(
                context,
                sessionId: 's1',
                openSession:
                    (
                      context, {
                      required sessionId,
                      required title,
                      required readOnly,
                    }) async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ConversationPage(
                            sessionId: sessionId,
                            title: title,
                            readOnly: readOnly,
                          ),
                        ),
                      );
                    },
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    _expectNoMissing('SubagentListSheet');
  });

  testWidgets('英文·InteractionBanner 的 AI 提问保持原文', (tester) async {
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    final state = ConversationState()
      ..snapshot = {
        'pendingInteractions': [
          {
            'interactionId': 'q1',
            'payload': {
              'kind': 'userInput',
              'questions': [
                {
                  'header': '设置',
                  'question': '设置',
                  'multiSelect': false,
                  'options': [
                    {'label': '设置', 'value': '设置', 'description': '设置'},
                  ],
                },
              ],
            },
          },
        ],
      };
    await tester.pumpWidget(
      AppStateScope(
        app: AppState()..loaded = true,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: InteractionBanner(state: state, sessionId: 's1'),
          ),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('设置', findRichText: true), findsNWidgets(2));
    expect(find.text('设置  设置', findRichText: true), findsOneWidget);
    expect(find.text('Settings'), findsNothing);
    _expectNoMissing('InteractionBanner');
  });

  testWidgets('英文·InlineDiffPreview 代码保持原文', (tester) async {
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: const Scaffold(
          body: InlineDiffPreview(
            display: {
              'filePath': 'lib/example.dart',
              'structuredPatch': [
                {
                  'lines': ['@@ -1 +1 @@', '-旧内容', '+新内容'],
                },
              ],
            },
          ),
        ),
      ),
    );
    _expectNoMissing('InlineDiffPreview');
  });

  // marketing-native-captcha-1：验证页 WebView 缺席降级态。
  testWidgets('英文·MarketingCaptchaPage 降级态无未翻译项', (tester) async {
    MarketingCaptchaPage.debugDisableWebView = true;
    addTearDown(() => MarketingCaptchaPage.debugDisableWebView = false);
    L10n.resetForTest();
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: const MarketingCaptchaPage(
          config: MarketingCaptchaConfig(
            region: 'cn',
            prefix: 'no8xfe',
            sceneId: '11xygtvd',
          ),
          language: 'en-US',
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    _expectNoMissing('MarketingCaptchaPage');
  });
}
