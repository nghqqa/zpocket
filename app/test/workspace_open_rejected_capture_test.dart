// 真字体渲染采集：工作区被桌面以「目标工作区不在当前桌面窗口中」拒绝
// 打开后的用户可见态——会话页错误态（具体原因+重试）、从首页点卡后的
// 会话页错误态（不叠底部提示）、首页空态错误，中文/英文、浅/深、
// 320dp 放大字体，供人工目检。
// 游览/金样管线用的是方块字，文字需真字体图核对；字体不可得（CI）时整体
// 跳过采集、断言照常。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/draft_store.dart';
import 'package:zpocket/state/send_queue_store.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/z_transport.dart';
import 'package:zpocket/ui/conversation_page.dart';
import 'package:zpocket/ui/task_center_page.dart';

import 'real_font_snapshot.dart';

/// 工作区层的人话档（与 companion_client.workspaceGoneDegradedMessage 同文）。
const _reason = '电脑端窗口里没有打开这个工作区：请在电脑上点开它，或切换到其他工作区';
const _reasonEn = "This workspace isn't open in the desktop window.";

class _FakeConv implements ConversationTransport {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MemDrafts extends DraftStore {
  _MemDrafts() : super(Directory.systemTemp);

  @override
  Future<ComposerDraft?> read(DraftIdentity identity) async => null;

  @override
  Future<void> save(ComposerDraft draft) async {}

  @override
  Future<void> flush() async {}
}

class _MemQueue extends SendQueueStore {
  _MemQueue() : super(File('nul'));

  @override
  Future<void> flush() async {}
}

/// 工作区打开被拒的夹具：当前工作区不是目标工作区、无桥、带人话档。
class _RejectedApp extends AppState {
  _RejectedApp() : super(draftStore: _MemDrafts()) {
    activeProfile = AccountV2Profile(
      deviceSid: 'device-q',
      accountId: 'account-q',
      label: '测试电脑',
      addedAt: DateTime.fromMillisecondsSinceEpoch(0),
    );
    sendQueue = _MemQueue();
    wsError = _reason;
  }

  String? wsError;

  @override
  bool get loaded => true;
  @override
  LinkPhase get phase => LinkPhase.online;
  @override
  ConversationTransport get conversation => _FakeConv();
  @override
  String? get workspaceError => wsError;
  @override
  void clearStaleHomePreview() {}
  @override
  Map<String, dynamic>? get activeWorkspace => const {
    'workspacePath': 'G:/Other',
    'workspaceIdentity': 'ws-other',
  };
  @override
  BridgeSession? get bridge => null;

  List<Map<String, dynamic>> tasks = const [
    {
      'taskId': 't-cross',
      'title': '跨区任务',
      'workspaceIdentity': 'ws-target',
      'workspacePath': 'G:/Demo App',
      'updatedAt': 1700000000000,
    },
  ];
  @override
  List<Map<String, dynamic>> get workspaceTasks => tasks;
  @override
  List<Map<String, dynamic>> get projectTasks => tasks;
  @override
  List<Map<String, dynamic>> get unclassifiedTasks => tasks;
  @override
  List<Map<String, dynamic>> get workspaces => const [
    {'workspacePath': 'G:/Demo App', 'workspaceIdentity': 'ws-target'},
  ];

  @override
  Future<void> switchWorkspace(
    Map<String, dynamic> workspace, {
    bool keepHomePreview = false,
  }) async {}
}

Future<void> _pumpFrames(WidgetTester tester, int frames) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

// AppStateScope 必须包在 MaterialApp 外：根导航器推入的会话页路由不在
// home 子树内（与 push_first_open_test 同款挂法）。
Widget _host(ThemeData theme, Widget home, _RejectedApp app) =>
    RepaintBoundary(
      key: realFontShotKey,
      child: AppStateScope(
        app: app,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme,
          home: home,
        ),
      ),
    );

const _page = ConversationPage(
  sessionId: 't-cross',
  title: '跨区任务',
  waitForWorkspace: 'ws-target',
);

/// 路由态：从最小首页把会话页推入（带返回箭头=真实打开路径）。直接当
/// home 挂没有返回槽，标题贴边属夹具假象（非嵌入态 titleSpacing 为 0，
/// 依赖返回槽让位），不可拿来签收。
Widget _pushHost(ThemeData theme, _RejectedApp app) => _host(
  theme,
  Builder(
    builder: (context) => Scaffold(
      body: Center(
        child: TextButton(
          key: const ValueKey('open-page'),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => _page),
          ),
          child: const Text('open'),
        ),
      ),
    ),
  ),
  app,
);

Future<void> _pushPage(WidgetTester tester) async {
  await _pumpFrames(tester, 2);
  await tester.tap(find.byKey(const ValueKey('open-page')));
  await _pumpFrames(tester, 8);
}

void _phone(WidgetTester tester, {double width = 375, double scale = 1}) {
  tester.view.physicalSize = Size(width, width == 320 ? 640 : 806);
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// 当前语言下的原因文案（英文档只钉住首句，防词表微调脆断）。
Finder _reasonText() =>
    find.textContaining(L10n.resolvedLocale == 'en-US' ? _reasonEn : _reason);

/// 文案不贴屏：文本框两侧各留 ≥16dp（目检修复前长原因顶满屏宽、
/// 贴两侧边缘）。
void _expectInsetFromScreenEdges(
  WidgetTester tester,
  Finder text,
  double width,
) {
  final box = tester.renderObject<RenderBox>(text);
  final left = box.localToGlobal(Offset.zero).dx;
  expect(left, greaterThanOrEqualTo(16), reason: '文案左缘贴屏（修复前 0）');
  expect(
    left + box.size.width,
    lessThanOrEqualTo(width - 16),
    reason: '文案右缘贴屏（修复前=屏宽）',
  );
}

/// 从首页点开跨工作区任务卡（push-first：会话页先推入，再等转场落地）。
Future<void> _tapCrossTask(WidgetTester tester) async {
  await _pumpFrames(tester, 3);
  await tester.tap(find.text('跨区任务'));
  await _pumpFrames(tester, 7);
}

void main() {
  setUpAll(loadRealFonts);
  tearDown(L10n.resetForTest);

  for (final brightness in [Brightness.light, Brightness.dark]) {
    final tag = brightness == Brightness.dark ? 'dark' : 'light';

    // 会话页错误态（路由态）：具体原因+重试钮，文案两侧留白。
    testWidgets('渲染·会话页工作区打开被拒的错误态（$tag）', (tester) async {
      _phone(tester);
      await tester.pumpWidget(_pushHost(reviewTheme(brightness), _RejectedApp()));
      await _pushPage(tester);
      final reason = find.textContaining('电脑端窗口里没有打开这个工作区');
      expect(reason, findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('首次打开需要唤醒会话，可能要等一会'), findsNothing);
      _expectInsetFromScreenEdges(tester, reason, 375);
      expect(tester.takeException(), isNull);
      await snapWithRealFonts(tester, 'ws-rejected-conv-$tag');
    });

    // 从首页点卡（真实路径，带返回箭头）：会话页错误态承接原因，不叠底部提示
    // （此前同一段文案在页面中央与底部提示条各出现一遍，已收敛为一处）。
    testWidgets('渲染·跨区点卡被拒后的会话页错误态（$tag）', (tester) async {
      _phone(tester);
      await tester.pumpWidget(
        _host(reviewTheme(brightness), const TaskCenterPage(), _RejectedApp()),
      );
      await _tapCrossTask(tester);
      final page = find.byType(ConversationPage, skipOffstage: false);
      expect(page, findsOneWidget);
      expect(
        find.descendant(of: page, matching: _reasonText()),
        findsOneWidget,
      );
      expect(
        find.byType(SnackBar, skipOffstage: false),
        findsNothing,
        reason: '原因已在页面错误态，不再叠一条相同文案的底部提示',
      );
      expect(tester.takeException(), isNull);
      await snapWithRealFonts(tester, 'ws-rejected-tap-$tag');
    });

    // 首页空态错误：原因展示（切到未打开的工作区后列表为空）。
    testWidgets('渲染·首页空态错误透出原因（$tag）', (tester) async {
      _phone(tester);
      await tester.pumpWidget(
        _host(
          reviewTheme(brightness),
          const TaskCenterPage(),
          _RejectedApp()..tasks = const [],
        ),
      );
      await _pumpFrames(tester, 4);
      expect(
        find.textContaining('电脑端窗口里没有打开这个工作区'),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);
      await snapWithRealFonts(tester, 'ws-rejected-home-$tag');
    });
  }

  testWidgets('渲染·会话页工作区打开被拒的错误态（英文·320dp·1.3 倍字）', (
    tester,
  ) async {
    L10n.setTestLocale('en-US');
    _phone(tester, width: 320, scale: 1.3);
    await tester.pumpWidget(_pushHost(reviewTheme(Brightness.light), _RejectedApp()));
    await _pushPage(tester);
    expect(_reasonText(), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    _expectInsetFromScreenEdges(tester, _reasonText(), 320);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('The first open may take a moment'), findsNothing);
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(tester, 'ws-rejected-conv-en-320');
  });

  testWidgets('渲染·跨区点卡被拒后的会话页错误态（英文·浅色）', (tester) async {
    L10n.setTestLocale('en-US');
    _phone(tester);
    await tester.pumpWidget(
      _host(reviewTheme(Brightness.light), const TaskCenterPage(), _RejectedApp()),
    );
    await _tapCrossTask(tester);
    final page = find.byType(ConversationPage, skipOffstage: false);
    expect(
      find.descendant(of: page, matching: _reasonText()),
      findsOneWidget,
    );
    expect(find.byType(SnackBar, skipOffstage: false), findsNothing);
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(tester, 'ws-rejected-tap-en-light');
  });

  testWidgets('渲染·首页空态错误透出原因（英文·320dp·1.3 倍字）', (tester) async {
    L10n.setTestLocale('en-US');
    _phone(tester, width: 320, scale: 1.3);
    await tester.pumpWidget(
      _host(
        reviewTheme(Brightness.light),
        const TaskCenterPage(),
        _RejectedApp()..tasks = const [],
      ),
    );
    await _pumpFrames(tester, 4);
    expect(_reasonText(), findsWidgets);
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(tester, 'ws-rejected-home-en-320');
  });
}
