import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/ui/conversation_file_summary_card.dart';
import 'package:zpocket/ui/conversation_composer_meta.dart';
import 'package:zpocket/ui/conversation_page.dart';
import 'package:zpocket/ui/diff_viewer_page.dart';
import 'package:zpocket/ui/workflow_runs_page.dart';

import 'real_font_snapshot.dart';

// ─────────────────────────────────────────────────────────────────────────────
// 「最新一轮文件改动」fixtures
// ─────────────────────────────────────────────────────────────────────────────

class _Pf11Sub implements ConversationSubscription {
  _Pf11Sub(this.state);
  @override
  final ConversationState state;
  @override
  bool get hasLiveFrames => true;
  @override
  String? get subscriptionId => 'sub-pf11';
  @override
  bool get isDisposed => false;
  @override
  String get topic => 'conversation/s-pf11';
  @override
  Future<void> dispose() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Pf11App extends AppState {
  final _Pf11Sub sub;
  final List<Map<String, dynamic>> fileChangesCalls = [];
  Map<String, dynamic> fileChangesResponse;
  Future<dynamic> Function(Map<String, dynamic> target)? fileChangesOverride;

  _Pf11App(this.sub, {Map<String, dynamic>? fileChangesResponse})
    : fileChangesResponse =
          fileChangesResponse ??
          {
            'files': 2,
            'additions': 14,
            'deletions': 3,
            'state': 'active',
            'items': [
              {
                'path': 'lib/main.dart',
                'additions': 10,
                'deletions': 2,
                // 对齐官方 4.1.2 k3s：patch 直接带 lines 数组（无外层 hunks）。
                'patches': [
                  {
                    'lines': [
                      '@@ -1,2 +1,2 @@',
                      '-final x = 0;',
                      '+final x = 1;',
                    ],
                  },
                ],
              },
              {
                'path': 'lib/util.dart',
                'additions': 4,
                'deletions': 1,
                'patches': [
                  {
                    'lines': [
                      '@@ -5,1 +5,2 @@',
                      '+int helper() => 42;',
                    ],
                  },
                ],
              },
            ],
          };

  @override
  LinkPhase get phase => LinkPhase.online;

  @override
  Future<ConversationSubscription> ensureConversation(
    String sessionId, {
    Object? seedCacheEntry,
  }) async => sub;

  @override
  Future<dynamic> fileChanges(
    String sessionId, {
    required Map<String, dynamic> target,
  }) async {
    fileChangesCalls.add(target);
    if (fileChangesOverride != null) {
      return fileChangesOverride!(target);
    }
    return fileChangesResponse;
  }
}

String _fileCapsuleTooltip(WidgetTester tester) => tester
    .widget<Tooltip>(
      find.ancestor(
        of: find.byKey(const ValueKey('latest-file-changes-entry')),
        matching: find.byType(Tooltip),
      ),
    )
    .message ?? '';

Map<String, dynamic> _snapshotFrame({
  Map<String, dynamic>? latestFileChanges,
  bool includeKey = true,
  List<Map<String, dynamic>>? window,
  Map<String, dynamic>? contextWindow,
  int toSeq = 5,
}) => {
  'toSeq': toSeq,
  'payload': {
    'kind': 'snapshot',
    'snapshot': {
      'logEpoch': 'e1',
      'revision': toSeq,
      'title': '文件改动审查',
      'control': const {'phase': 'completed'},
      if (contextWindow != null)
        'usage': {'contextWindow': contextWindow},
      if (includeKey) 'latestFileChanges': latestFileChanges,
      'rows': {
        'firstRowId': 1,
        'totalCount': (window ?? const []).length,
        'window': window ??
            const [
              {
                'rowId': 4,
                'kind': 'userInput',
                'turnId': 't2',
                'entityId': 'u-2',
                'text': '刚才改了什么？',
                'createdAt': 1700000001000,
              },
              {
                'rowId': 5,
                'kind': 'assistantText',
                'turnId': 't2',
                'entityId': 'a-2',
                'state': 'complete',
                'text': '本轮仅为说明，没有再修改代码。',
                'createdAt': 1700000002000,
              },
            ],
      },
    },
  },
};

Map<String, dynamic> _latestHeader({
  int rowId = 1,
  String entityId = 'th-1',
  int files = 2,
  int additions = 14,
  int deletions = 3,
  String state = 'active',
  int version = 2,
  bool discontinuous = false,
}) => {
  'rowId': rowId,
  'kind': 'turnHeader',
  'turnId': 't1',
  'entityId': entityId,
  'state': 'completedSuccess',
  'fileChanges': {
    'files': files,
    'additions': additions,
    'deletions': deletions,
    'state': state,
    'version': version,
    if (discontinuous) 'discontinuous': true,
  },
  'actions': const {'canRewindFiles': true},
};

// ─────────────────────────────────────────────────────────────────────────────
// 并行工作流阶段 fixtures
// ─────────────────────────────────────────────────────────────────────────────

class _Pf12App extends AppState {
  final ConversationState projection = ConversationState();
  int resumeCalls = 0;

  @override
  Map<String, ConversationState> get conversationStates => {
    's-pf12': projection,
  };

  @override
  LinkPhase get phase => LinkPhase.online;

  @override
  Future<dynamic> workflowRunEvents(
    String sessionId,
    String runId, {
    int? afterSequence,
    int? limit,
  }) async => {
    'events': const [
      {'sequence': 1, 'type': 'run.started'},
      {'sequence': 2, 'type': 'phase.entered'},
    ],
    'hasMore': false,
  };

  @override
  Future<dynamic> workflowRunArtifacts(String sessionId, String runId) async =>
      const {'artifacts': []};

  @override
  Future<dynamic> resumeWorkflowRun(
    String sessionId,
    String workId, {
    String? name,
  }) async {
    resumeCalls++;
    return {'status': 'accepted'};
  }
}

void main() {
  setUpAll(loadRealFonts);

  // ═══════════════════════════════════════════════════════════════════════════
  // 「最新一轮文件改动」常驻审查入口
  // ═══════════════════════════════════════════════════════════════════════════
  group('最新一轮文件改动常驻审查入口', () {
    test('状态层：snapshot 与 state.updated 无损保留、多轮纯问答保持、null 清空、旧桌面缺字段为 null', () {
      final st = ConversationState();
      // 1) 旧桌面缺字段
      st.applyFrame(_snapshotFrame(includeKey: false, toSeq: 1), onGap: () {});
      expect(st.latestFileChanges, isNull);
      expect(resolveLatestFileChanges(st.latestFileChanges), isNull);

      // 2) snapshot 带完整 latestFileChanges
      final header = _latestHeader(discontinuous: true, version: 3);
      st.applyFrame(
        _snapshotFrame(latestFileChanges: header, toSeq: 5),
        onGap: () {},
      );
      final p1 = resolveLatestFileChanges(st.latestFileChanges);
      expect(p1, isNotNull);
      expect(p1!.files, 2);
      expect(p1.additions, 14);
      expect(p1.deletions, 3);
      expect(p1.version, 3);
      expect(p1.discontinuous, isTrue);

      // 3) 后续多轮纯问答 delta（不带 latestFileChanges 补丁）保持原投影（对齐官方桌面端）
      st.applyFrame(
        const {
          'fromSeq': 5,
          'toSeq': 6,
          'payload': {
            'kind': 'deltas',
            'deltas': [
              {
                'op': 'row.appended',
                'row': {
                  'rowId': 6,
                  'kind': 'turnHeader',
                  'turnId': 't3',
                  'state': 'completedSuccess',
                },
              },
              {
                'op': 'row.appended',
                'row': {
                  'rowId': 7,
                  'kind': 'userInput',
                  'turnId': 't3',
                  'text': '再解释一下',
                },
              },
              {
                'op': 'row.appended',
                'row': {
                  'rowId': 8,
                  'kind': 'assistantText',
                  'turnId': 't3',
                  'state': 'complete',
                  'text': '好的',
                },
              },
            ],
          },
        },
        onGap: () {},
      );
      expect(resolveLatestFileChanges(st.latestFileChanges)?.version, 3);

      // 4) state.updated 更新 latestFileChanges
      st.applyFrame(
        {
          'fromSeq': 6,
          'toSeq': 7,
          'payload': {
            'kind': 'deltas',
            'deltas': [
              {
                'op': 'state.updated',
                'patch': {
                  'latestFileChanges': _latestHeader(
                    rowId: 9,
                    entityId: 'th-9',
                    files: 1,
                    additions: 5,
                    deletions: 0,
                    version: 4,
                  ),
                },
              },
            ],
          },
        },
        onGap: () {},
      );
      final p2 = resolveLatestFileChanges(st.latestFileChanges);
      expect(p2!.files, 1);
      expect(p2.additions, 5);
      expect(p2.version, 4);
      expect(p2.discontinuous, isFalse);

      // 5) state.updated 将 latestFileChanges 置 null（例如回滚/删轮后）→ 清空
      st.applyFrame(
        const {
          'fromSeq': 7,
          'toSeq': 8,
          'payload': {
            'kind': 'deltas',
            'deltas': [
              {
                'op': 'state.updated',
                'patch': {'latestFileChanges': null},
              },
            ],
          },
        },
        onGap: () {},
      );
      expect(st.latestFileChanges, isNull);
    });

    testWidgets('点按常驻入口复用 FileSummaryCard 与 DiffViewerPage 同源加载，discontinuous 明确提示', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(375, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final st = ConversationState();
      st.applyFrame(
        _snapshotFrame(
          latestFileChanges: _latestHeader(discontinuous: true),
          toSeq: 5,
        ),
        onGap: () {},
      );
      final app = _Pf11App(_Pf11Sub(st));
      await tester.pumpWidget(
        AppStateScope(
          app: app,
          child: MaterialApp(
            theme: buildAppTheme(),
            home: const ConversationPage(sessionId: 's-pf11', title: '文件改动审查'),
          ),
        ),
      );
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // 入口不在 AppBar 内（避免挤占会话顶栏），而在正文下方状态胶囊行内。
      final entry = find.byKey(const ValueKey('latest-file-changes-entry'));
      expect(entry, findsOneWidget);
      expect(
        find.descendant(of: find.byType(AppBar), matching: entry),
        findsNothing,
        reason: '常驻入口不得挤占会话顶栏',
      );
      // 输入侧状态区已胶囊化：文件改动与上下文／模式同属一行，
      // 不再在 InfoRow 上方另叠一张整行卡。
      expect(
        find.descendant(of: find.byType(InfoRow), matching: entry),
        findsOneWidget,
      );
      expect(_fileCapsuleTooltip(tester), '2 个文件变更');
      expect(
        find.byKey(const ValueKey('latest-file-changes-discontinuous')),
        findsOneWidget,
      );
      expect(find.text('+14'), findsOneWidget);
      expect(find.text('-3'), findsOneWidget);

      // 点击入口 → 弹出审查弹层并自动调用同源 fileChanges RPC
      await tester.tap(entry);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(app.fileChangesCalls, [
        {'rowId': 1, 'entityId': 'th-1'},
      ]);
      expect(find.text('最新一轮文件改动'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('file-summary-discontinuous-banner')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('file-row-lib/main.dart')), findsOneWidget);
      expect(find.byKey(const ValueKey('file-row-lib/util.dart')), findsOneWidget);

      // 点击文件行 → 推入 DiffViewerPage 且带 discontinuous 提示、真实 diff 行与同源计数
      await tester.tap(find.byKey(const ValueKey('file-row-lib/main.dart')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(DiffViewerPage), findsOneWidget);
      expect(
        find.byKey(const ValueKey('diff-discontinuous-notice')),
        findsOneWidget,
      );
      expect(find.text('+14 '), findsOneWidget);
      expect(find.text('-3'), findsWidgets);
      expect(
        find.textContaining('final x = 1;'),
        findsOneWidget,
        reason: '对齐官方 patch.lines 形状，真实渲染代码 diff 行',
      );

      // 弹层打开期间收到 state.updated（回滚/清空）应实时热更新
      Navigator.of(tester.element(find.byType(DiffViewerPage))).pop();
      await tester.pumpAndSettle();

      st.applyFrame(
        {
          'fromSeq': 5,
          'toSeq': 6,
          'payload': {
            'kind': 'deltas',
            'deltas': [
              {
                'op': 'state.updated',
                'patch': {
                  'latestFileChanges': _latestHeader(
                    state: 'reverted',
                    version: 3,
                    discontinuous: true,
                  ),
                },
              },
            ],
          },
        },
        onGap: () {},
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('已撤销'), findsWidgets, reason: '弹层实时反映 reverted 状态');
      expect(
        find.byKey(const ValueKey('file-summary-rewind-1')),
        findsNothing,
        reason: '已撤销后弹层撤销按钮即时隐藏',
      );

      st.applyFrame(
        const {
          'fromSeq': 6,
          'toSeq': 7,
          'payload': {
            'kind': 'deltas',
            'deltas': [
              {
                'op': 'state.updated',
                'patch': {'latestFileChanges': null},
              },
            ],
          },
        },
        onGap: () {},
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey('latest-file-changes-sheet-empty')),
        findsOneWidget,
        reason: '弹层打开期间清空 latestFileChanges 应即时转空态',
      );

      Navigator.of(tester.element(find.text('最新一轮文件改动'))).pop();
      await tester.pumpAndSettle();
      expect(entry, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('时间线与弹层共享指纹缓存零冗余 RPC、版本变化失效重拉、items[i].discontinuous 与中文路径不误译', (
      tester,
    ) async {
      L10n.resetForTest();
      L10n.setTestLocale('en-US');
      L10n.collectMissing = true;
      addTearDown(L10n.resetForTest);
      tester.view.physicalSize = const Size(375, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final header = _latestHeader(rowId: 1, entityId: 'th-1', version: 2);
      final st = ConversationState();
      st.applyFrame(
        _snapshotFrame(
          latestFileChanges: header,
          window: [
            header,
            const {
              'rowId': 2,
              'kind': 'userInput',
              'turnId': 't1',
              'entityId': 'u-1',
              'text': '修改设置',
              'createdAt': 1700000001000,
            },
            const {
              'rowId': 3,
              'kind': 'assistantText',
              'turnId': 't1',
              'entityId': 'a-1',
              'state': 'complete',
              'text': '已完成',
              'createdAt': 1700000002000,
            },
          ],
          toSeq: 5,
        ),
        onGap: () {},
      );
      final app = _Pf11App(
        _Pf11Sub(st),
        fileChangesResponse: {
          'files': 1,
          'additions': 2,
          'deletions': 0,
          'state': 'active',
          'items': [
            {
              'path': '设置/配置.dart',
              'additions': 2,
              'deletions': 0,
              'discontinuous': true,
              'patches': [
                {
                  'lines': ['@@ -1,1 +1,2 @@', '+// 设置'],
                },
              ],
            },
          ],
        },
      );
      await tester.pumpWidget(
        AppStateScope(
          app: app,
          child: MaterialApp(
            theme: buildAppTheme(),
            home: const ConversationPage(sessionId: 's-pf11', title: '缓存与本地化'),
          ),
        ),
      );
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // 1) 先在时间线展开文件卡 → 发起 1 次 RPC，且英文下中文路径保持原文不译成 Settings
      await tester.tap(find.byKey(const ValueKey('file-summary-card-1')));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(app.fileChangesCalls, hasLength(1));
      expect(find.text('配置.dart'), findsOneWidget);
      expect(find.text('设置/配置.dart'), findsOneWidget);

      // 2) 再点底部常驻入口 → 复用同指纹缓存，零冗余 RPC
      await tester.tap(find.byKey(const ValueKey('latest-file-changes-entry')));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        app.fileChangesCalls,
        hasLength(1),
        reason: '时间线已拉取同指纹明细时，打开常驻弹层应零冗余 RPC 复用缓存',
      );

      // 3) 即使外层 widget.discontinuous==false，DiffViewerPage 也能识别 items[i].discontinuous
      await tester.tap(
        find.byKey(const ValueKey('file-row-设置/配置.dart')).last,
      );
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(DiffViewerPage), findsOneWidget);
      expect(
        find.byKey(const ValueKey('diff-discontinuous-notice')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('diff-file-discontinuous-设置/配置.dart')),
        findsOneWidget,
      );

      // 4) 回归：返回审查弹层后，fileChanges.version 2 → 3 触发缓存失效并重新拉取（RPC +1）
      Navigator.of(tester.element(find.byType(DiffViewerPage))).pop();
      await tester.pumpAndSettle();
      final callsBeforeV3 = app.fileChangesCalls.length;
      app.fileChangesResponse = {
        'files': 1,
        'additions': 5,
        'deletions': 0,
        'state': 'active',
        'items': [
          {
            'path': 'lib/v3_new.dart',
            'additions': 5,
            'deletions': 0,
          },
        ],
      };
      final headerV3 = _latestHeader(rowId: 1, entityId: 'th-1', version: 3);
      st.applyFrame(
        {
          'fromSeq': 5,
          'toSeq': 6,
          'payload': {
            'kind': 'deltas',
            'deltas': [
              {
                'op': 'state.updated',
                'patch': {'latestFileChanges': headerV3},
              },
            ],
          },
        },
        onGap: () {},
      );
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        app.fileChangesCalls,
        hasLength(callsBeforeV3 + 1),
        reason: 'version 2 → 3 必须使指纹缓存失效并重拉一次 fileChanges',
      );
      expect(find.byKey(const ValueKey('file-row-lib/v3_new.dart')), findsOneWidget);
      expect(L10n.missingTranslations, isEmpty);
    });

    testWidgets('宿主销毁关闭残留审查弹层 + FileSummaryCard 指纹切换复位旧错误/在飞加载', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(375, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // 1) 嵌入式 ConversationPage 卸载时自动关闭仍打开的「最新一轮文件改动」弹层
      final st = ConversationState();
      st.applyFrame(
        _snapshotFrame(latestFileChanges: _latestHeader(version: 2), toSeq: 5),
        onGap: () {},
      );
      final app = _Pf11App(_Pf11Sub(st));
      final showConv = ValueNotifier<bool>(true);
      await tester.pumpWidget(
        AppStateScope(
          app: app,
          child: MaterialApp(
            theme: buildAppTheme(),
            home: ValueListenableBuilder<bool>(
              valueListenable: showConv,
              builder: (_, visible, _) => visible
                  ? const ConversationPage(
                      sessionId: 's-pf11',
                      title: '嵌入式宿主',
                      embedded: true,
                    )
                  : const Scaffold(body: Text('empty-pane')),
            ),
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.byKey(const ValueKey('latest-file-changes-entry')));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('最新一轮文件改动'), findsOneWidget);

      showConv.value = false;
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('empty-pane'), findsOneWidget);
      expect(
        find.text('最新一轮文件改动'),
        findsNothing,
        reason: '宿主卸载时不得在根 Navigator 留下孤儿审查弹层',
      );
      expect(tester.takeException(), isNull);
      showConv.dispose();

      // 2) FileSummaryCard 旧指纹在飞请求报错或挂起时，指纹升级立即复位并加载新版
      final gateV1 = Completer<dynamic>();
      var callIdx = 0;
      app.fileChangesOverride = (_) async {
        callIdx++;
        if (callIdx == 1) return gateV1.future;
        return {
          'files': 1,
          'additions': 3,
          'deletions': 0,
          'state': 'active',
          'items': const [
            {'path': 'lib/fresh_v2.dart', 'additions': 3, 'deletions': 0},
          ],
        };
      };
      final itemsCache = <int, List<Map<String, dynamic>>>{};
      final fpCache = <int, String>{};
      final openCache = <int, bool>{};
      final ver = ValueNotifier<int>(1);
      await tester.pumpWidget(
        AppStateScope(
          app: app,
          child: MaterialApp(
            theme: buildAppTheme(),
            home: Scaffold(
              body: ValueListenableBuilder<int>(
                valueListenable: ver,
                builder: (_, v, _) => FileSummaryCard(
                  sessionId: 's-pf11',
                  header: _latestHeader(version: v),
                  fileChanges: (_latestHeader(version: v)['fileChanges'] as Map)
                      .cast<String, dynamic>(),
                  openByCard: openCache,
                  itemsByCard: itemsCache,
                  fingerprintsByCard: fpCache,
                  logEpoch: 'e1',
                  openSession: (_, {required sessionId, required title, required readOnly}) async {},
                  initiallyOpen: true,
                  scrollIntoViewOnOpen: false,
                  collapsible: false,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(callIdx, 1);

      // v1 仍在飞时切到 v2：旧请求作废、v2 立刻加载；随后旧请求抛错不得覆写 v2 结果
      ver.value = 2;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      gateV1.completeError(StateError('stale v1 error'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(callIdx, 2);
      expect(find.byKey(const ValueKey('file-row-lib/fresh_v2.dart')), findsOneWidget);
      expect(find.textContaining('stale v1 error'), findsNothing);
      ver.dispose();
    });

    testWidgets('消息内本轮改动卡与输入侧文件胶囊同屏各司其职', (tester) async {
      tester.view.physicalSize = const Size(375, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final header = _latestHeader(rowId: 2, discontinuous: false);
      final st = ConversationState();
      st.applyFrame(
        _snapshotFrame(
          latestFileChanges: header,
          window: [
            {
              'rowId': 1,
              'kind': 'userInput',
              'turnId': 't1',
              'entityId': 'u-1',
              'text': '修改这三个文件',
            },
            header,
            {
              'rowId': 3,
              'kind': 'assistantText',
              'turnId': 't1',
              'entityId': 'a-1',
              'state': 'complete',
              'text': '已完成修改。',
            },
          ],
          toSeq: 3,
        ),
        onGap: () {},
      );
      await tester.pumpWidget(
        AppStateScope(
          app: _Pf11App(_Pf11Sub(st)),
          child: MaterialApp(
            theme: buildAppTheme(),
            home: const ConversationPage(sessionId: 's-pf11', title: '文件改动审查'),
          ),
        ),
      );
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // 消息卡负责本轮 Diff／撤销；胶囊负责常驻审查。
      expect(find.byType(FileSummaryCard), findsOneWidget);
      expect(find.text('2 个文件已更改'), findsOneWidget);
      expect(_fileCapsuleTooltip(tester), '2 个文件变更');
      final entry = find.byKey(const ValueKey('latest-file-changes-entry'));
      expect(entry, findsOneWidget);
      expect(find.descendant(of: find.byType(InfoRow), matching: entry), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('长会话上滑离底后打开/关闭常驻入口不回底', (tester) async {
      tester.view.physicalSize = const Size(375, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final longWindow = <Map<String, dynamic>>[];
      for (var i = 1; i <= 24; i++) {
        longWindow.add({
          'rowId': i * 2 - 1,
          'kind': 'userInput',
          'turnId': 't-$i',
          'entityId': 'u-$i',
          'text': '第 $i 轮提问：这是一段用于撑开长会话高度的用户消息内容。',
          'createdAt': 1700000000000 + i * 1000,
        });
        longWindow.add({
          'rowId': i * 2,
          'kind': 'assistantText',
          'turnId': 't-$i',
          'entityId': 'a-$i',
          'state': 'complete',
          'text': '第 $i 轮回复：\n第一段说明文字。\n第二段说明文字。\n第三段说明文字。',
          'createdAt': 1700000000500 + i * 1000,
        });
      }

      final st = ConversationState();
      st.applyFrame(
        _snapshotFrame(
          latestFileChanges: _latestHeader(discontinuous: false),
          window: longWindow,
          toSeq: 48,
        ),
        onGap: () {},
      );
      final app = _Pf11App(_Pf11Sub(st));
      await tester.pumpWidget(
        AppStateScope(
          app: app,
          child: MaterialApp(
            theme: buildAppTheme(),
            home: const ConversationPage(sessionId: 's-pf11', title: '长会话滚动'),
          ),
        ),
      );
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      final scrollable = find.byType(Scrollable).first;
      // 向上滑离底部
      await tester.drag(scrollable, const Offset(0, 500));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final beforePos = tester.state<ScrollableState>(scrollable).position.pixels;
      expect(
        find.byKey(const ValueKey('jump-bottom')),
        findsOneWidget,
        reason: '已离开底部',
      );

      // 点开常驻文件改动弹层再关闭
      await tester.tap(find.byKey(const ValueKey('latest-file-changes-entry')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tapAt(const Offset(5, 5));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      final afterPos = tester.state<ScrollableState>(scrollable).position.pixels;
      expect(
        (afterPos - beforePos).abs(),
        lessThan(2.0),
        reason: '打开与关闭最新文件改动弹层绝不得让长会话跳回底部',
      );
      expect(find.byKey(const ValueKey('jump-bottom')), findsOneWidget);
    });

    testWidgets('英文、320dp@1.3x、浅深主题零缺译零溢出 + 真字体采集', (tester) async {
      for (final cfg in const [
        (name: 'pf11-latest-files-light', brightness: Brightness.light, locale: 'zh-CN', width: 375.0, scale: 1.0, discont: true),
        (name: 'pf11-latest-files-dark', brightness: Brightness.dark, locale: 'zh-CN', width: 375.0, scale: 1.0, discont: true),
        (name: 'pf11-latest-files-en-320', brightness: Brightness.light, locale: 'en-US', width: 320.0, scale: 1.3, discont: true),
      ]) {
        L10n.resetForTest();
        L10n.setTestLocale(cfg.locale);
        L10n.collectMissing = cfg.locale == 'en-US';
        tester.view.physicalSize = Size(cfg.width, 806);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        addTearDown(L10n.resetForTest);

        final st = ConversationState();
        st.applyFrame(
          _snapshotFrame(
            latestFileChanges: _latestHeader(discontinuous: cfg.discont),
            contextWindow: const {'usedTokens': 259000, 'maxTokens': 500000},
            toSeq: 5,
          ),
          onGap: () {},
        );
        final app = _Pf11App(_Pf11Sub(st));
        await tester.pumpWidget(
          RepaintBoundary(
            key: realFontShotKey,
            child: AppStateScope(
              app: app,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: reviewTheme(cfg.brightness),
                builder: (ctx, child) => MediaQuery(
                  data: MediaQuery.of(ctx).copyWith(
                    textScaler: TextScaler.linear(cfg.scale),
                  ),
                  child: child!,
                ),
                home: const ConversationPage(
                  sessionId: 's-pf11',
                  title: '文件改动审查',
                ),
                key: ValueKey('app-${cfg.name}'),
              ),
            ),
          ),
        );
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }

        if (cfg.locale == 'en-US') {
          expect(_fileCapsuleTooltip(tester), '2 files changed');
          expect(find.textContaining('Separate edits'), findsOneWidget);
        }
        await snapWithRealFonts(tester, cfg.name);

        if (cfg.name == 'pf11-latest-files-light' ||
            cfg.name == 'pf11-latest-files-dark' ||
            cfg.name == 'pf11-latest-files-en-320') {
          await tester.tap(
            find.byKey(const ValueKey('latest-file-changes-entry')),
          );
          for (var i = 0; i < 10; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          await snapWithRealFonts(tester, '${cfg.name}-sheet');
        }
        if (cfg.locale == 'en-US') {
          expect(L10n.missingTranslations, isEmpty);
        }
        expect(tester.takeException(), isNull);
      }
    });
  });

  // ═══════════════════════════════════════════════════════════════════════════
  // 并行工作流阶段计数与失败汇总
  // ═══════════════════════════════════════════════════════════════════════════
  group('并行工作流阶段计数与失败汇总', () {
    test('纯解析：嵌套 4.1.2 载荷、平铺/字符串/畸形数值宽容、零值/缺字段返回 null', () {
      // 1) 缺字段/旧桌面 → null
      expect(extractWorkflowRunParallelSummary(null), isNull);
      expect(
        extractWorkflowRunParallelSummary(const {
          'runId': 'r0',
          'status': 'completed',
          'lastEventSequence': 10,
        }),
        isNull,
      );
      expect(
        extractWorkflowRunParallelSummary(const {
          'runId': 'r0',
          'status': 'completed',
          'actors': [],
          'usage': {'spentTokens': 100, 'nodesUsed': 1},
        }),
        isNull,
      );

      // 2) 完整官方 4.1.2 嵌套载荷（已列出 + unlistedByPhase + usage.nodesUnlisted*）
      final s1 = extractWorkflowRunParallelSummary(const {
        'runId': 'r1',
        'status': 'running',
        'currentPhase': 'audit',
        'usage': {
          'spentTokens': 5000,
          'nodesUsed': 12,
          'nodesUnlisted': 6,
          'nodesUnlistedSettled': 4,
        },
        'actors': [
          {
            'siteId': 's1',
            'ordinal': 0,
            'status': 'completed',
            'phaseName': 'audit',
          },
          {
            'siteId': 's1',
            'ordinal': 1,
            'status': 'running',
            'phaseName': 'audit',
          },
        ],
        'nodes': [
          {
            'siteId': 's1',
            'ordinal': 0,
            'actorSiteId': 's1',
            'actorOrdinal': 0,
            'phase': 'settled',
            'outcome': 'failed',
          },
        ],
        'unlistedByPhase': [
          {
            'phaseName': 'audit',
            'actors': 4,
            'actorsSettled': 3,
            'actorsFailed': 1,
            'settled': 4,
          },
          {
            'phaseName': 'verify',
            'actors': 2,
            'actorsSettled': 2,
            'actorsFailed': 0,
            'settled': 2,
          },
        ],
      });
      expect(s1, isNotNull);
      expect(s1!.currentPhase, 'audit');
      expect(s1.actorsTotal, 8);
      expect(s1.actorsSettled, 6);
      expect(s1.actorsFailed, 2);
      expect(s1.nodesUnlisted, 6);
      expect(s1.nodesUnlistedSettled, 4);
    });

    test('纯解析：多阶段精确汇总 + 畸形字符串/负数/null 宽容不崩', () {
      final sMulti = extractWorkflowRunParallelSummary(const {
        'runId': 'r-multi',
        'currentPhase': 'audit',
        'usage': {'nodesUnlisted': '5', 'nodesUnlistedSettled': '3'},
        'actors': [
          {
            'siteId': 's1',
            'ordinal': 0,
            'status': 'completed',
            'phaseName': 'audit',
          },
        ],
        'nodes': [
          {
            'siteId': 's1',
            'ordinal': 0,
            'actorSiteId': 's1',
            'actorOrdinal': 0,
            'phase': 'settled',
            'outcome': 'failed',
          },
        ],
        'unlistedByPhase': [
          {
            'phaseName': 'audit',
            'actors': '3',
            'actorsSettled': '2',
            'actorsFailed': '1',
            'settled': '2',
          },
          {
            'phaseName': 'verify',
            'actors': 2,
            'actorsSettled': 2,
            'actorsFailed': 0,
            'settled': 1,
          },
        ],
      });
      expect(sMulti, isNotNull);
      expect(sMulti!.actorsTotal, 6);
      expect(sMulti.actorsSettled, 5);
      expect(sMulti.actorsFailed, 2);
      expect(sMulti.nodesUnlisted, 5);
      expect(sMulti.nodesUnlistedSettled, 3);
      expect(sMulti.phases, hasLength(2));

      // 畸形数值/null/负数/NaN/Infinity/非数字字符串：绝不抛异常，且负 ordinal 不得碰撞 ordinal==0
      final sBad = extractWorkflowRunParallelSummary({
        'runId': 'r-bad',
        'phaseName': 'scan',
        'actors': 'not-a-num',
        'actorsSettled': null,
        'actorsFailed': -3,
        'nodesUnlisted': '4',
        'nodesUnlistedSettled': 'NaN',
      });
      expect(sBad, isNotNull);
      expect(sBad!.currentPhase, 'scan');
      expect(sBad.actorsFailed, 0);
      expect(sBad.nodesUnlisted, 4);
      expect(sBad.nodesUnlistedSettled, 0);

      final sInfAndNegOrd = extractWorkflowRunParallelSummary({
        'runId': 'r-inf',
        'usage': {
          'nodesUnlisted': 'Infinity',
          'nodesUnlistedSettled': double.nan,
        },
        'actors': const [
          {
            'siteId': 's1',
            'ordinal': 0,
            'status': 'completed',
            'phaseName': 'verify',
          },
        ],
        'nodes': const [
          {
            'siteId': 's1',
            'ordinal': 9,
            'actorSiteId': 's1',
            'actorOrdinal': -1,
            'phase': 'settled',
            'outcome': 'failed',
          },
        ],
      })!;
      expect(
        sInfAndNegOrd.actorsFailed,
        0,
        reason: '非法负 actorOrdinal(-1) 不得钳位成 0 误污染 ordinal==0 的正常执行体',
      );
      expect(sInfAndNegOrd.nodesUnlisted, 0);
      expect(sInfAndNegOrd.nodesUnlistedSettled, 0);

      // 对抗审查发现 回归：活 actor 即使早先节点失败也不得计入 settled；无显式 currentPhase 不得反推
      final sLiveFail = extractWorkflowRunParallelSummary({
        'runId': 'r-live-fail',
        'actors': [
          {
            'siteId': 's1',
            'ordinal': 0,
            'status': 'running',
            'phaseName': 'retry-phase',
          },
        ],
        'nodes': [
          {
            'siteId': 's1',
            'ordinal': 0,
            'actorSiteId': 's1',
            'actorOrdinal': 0,
            'phase': 'settled',
            'outcome': 'failed',
          },
          {
            'siteId': 's1',
            'ordinal': 1,
            'actorSiteId': 's1',
            'actorOrdinal': 0,
            'phase': 'executing',
          },
        ],
      })!;
      expect(sLiveFail.actorsTotal, 1);
      expect(sLiveFail.actorsFailed, 1);
      expect(sLiveFail.actorsSettled, 0, reason: '仍在跑重试节点的活 actor 不得算已结束');
      expect(sLiveFail.currentPhase, isNull, reason: '缺显式 currentPhase 不得从桶反推');
    });

    test('传输层：ConversationState.applyFrame 消费官方 4.1.2 workflowRun.updated / workflowRun.removed（含头完整性、removedActors/Nodes、前快照缓冲）', () {
      // 0) 回归：快照到达前收到的 workflowRun.updated 应缓冲并在 snapshot 到达后回放
      final preSnap = ConversationState();
      preSnap.applyFrame(
        const {
          'fromSeq': 0,
          'toSeq': 1,
          'payload': {
            'kind': 'deltas',
            'deltas': [
              {
                'op': 'workflowRun.updated',
                'runId': 'run-pre',
                'revision': 2,
                'run': {
                  'runId': 'run-pre',
                  'status': 'running',
                  'usage': {},
                  'lastEventSequence': 1,
                  'currentPhase': 'early',
                },
              },
            ],
          },
        },
        onGap: () {},
      );
      preSnap.applyFrame(
        const {
          'toSeq': 1,
          'payload': {
            'kind': 'snapshot',
            'snapshot': {
              'logEpoch': 'ep-pre',
              'revision': 1,
              'control': {'phase': 'running'},
              'rows': {'firstRowId': 1, 'totalCount': 0, 'window': []},
              'workflowRuns': {'revision': 1, 'runs': []},
            },
          },
        },
        onGap: () {},
      );
      expect(
        preSnap.workflowRunsList.map((r) => r['runId']).toList(),
        ['run-pre'],
        reason: '快照前缓冲的 workflowRun.updated 应在快照就绪后回放',
      );

      final st = ConversationState();
      st.applyFrame(
        const {
          'toSeq': 1,
          'payload': {
            'kind': 'snapshot',
            'snapshot': {
              'logEpoch': 'ep-wf',
              'revision': 1,
              'control': {'phase': 'running'},
              'rows': {'firstRowId': 1, 'totalCount': 0, 'window': []},
              'workflowRuns': {'revision': 1, 'runs': []},
            },
          },
        },
        onGap: () {},
      );

      // 0.5) 回归：新 run 缺少 usage 或 lastEventSequence 的不完整头不得插入伪 run
      st.applyFrame(
        const {
          'fromSeq': 1,
          'toSeq': 2,
          'payload': {
            'kind': 'deltas',
            'deltas': [
              {
                'op': 'workflowRun.updated',
                'runId': 'run-incomplete',
                'revision': 2,
                'run': {'status': 'running'},
              },
            ],
          },
        },
        onGap: () {},
      );
      expect(
        st.workflowRunsList,
        isEmpty,
        reason: '对齐官方桌面 4.1.2：缺 usage/lastEventSequence 的不完整头不得插入新 run',
      );

      // 1) 新建完整 run（带 usage 与 lastEventSequence；runId 缺失时以顶层 runId 兜底）
      st.applyFrame(
        const {
          'fromSeq': 2,
          'toSeq': 3,
          'payload': {
            'kind': 'deltas',
            'deltas': [
              {
                'op': 'workflowRun.updated',
                'runId': 'run-delta',
                'revision': 3,
                'run': {
                  'status': 'running',
                  'usage': {},
                  'lastEventSequence': 0,
                  'currentPhase': 'phase-a',
                },
                'actors': [
                  {
                    'siteId': 's1',
                    'ordinal': 0,
                    'status': 'running',
                    'phaseName': 'phase-a',
                  },
                  {
                    'siteId': 's2',
                    'ordinal': 1,
                    'status': 'running',
                    'phaseName': 'phase-a',
                  },
                ],
                'nodes': [
                  {
                    'siteId': 's1',
                    'ordinal': 0,
                    'actorSiteId': 's1',
                    'actorOrdinal': 0,
                    'phase': 'executing',
                  },
                  {
                    'siteId': 's2',
                    'ordinal': 1,
                    'actorSiteId': 's2',
                    'actorOrdinal': 1,
                    'phase': 'settled',
                    'outcome': 'failed',
                  },
                ],
              },
            ],
          },
        },
        onGap: () {},
      );
      expect(st.workflowRunsList, hasLength(1));
      expect(st.workflowRunsList.first['runId'], 'run-delta');
      var sum = extractWorkflowRunParallelSummary(st.workflowRunsList.first)!;
      expect(sum.currentPhase, 'phase-a');
      expect(sum.actorsTotal, 2);
      expect(sum.actorsSettled, 1, reason: 's2/1 的唯一节点已 settled，s1/0 仍在 executing');

      // 2) 增量更新（cleared + removedActors/removedNodes 含字符串/数字 ordinal 归一 + actors/nodes upsert + usage）
      st.applyFrame(
        const {
          'fromSeq': 3,
          'toSeq': 4,
          'payload': {
            'kind': 'deltas',
            'deltas': [
              {
                'op': 'workflowRun.updated',
                'runId': 'run-delta',
                'revision': 4,
                'run': {
                  'status': 'running',
                  'usage': {
                    'nodesUnlisted': 4,
                    'nodesUnlistedSettled': 2,
                  },
                },
                'cleared': ['currentPhase'],
                'removedActors': [
                  {'siteId': 's2', 'ordinal': '1'},
                ],
                'removedNodes': [
                  {'siteId': 's2', 'ordinal': '1'},
                ],
                'actors': [
                  {
                    'siteId': 's1',
                    'ordinal': '0',
                    'status': 'completed',
                    'phaseName': 'phase-a',
                  },
                ],
                'nodes': [
                  {
                    'siteId': 's1',
                    'ordinal': '0',
                    'actorSiteId': 's1',
                    'actorOrdinal': 0,
                    'phase': 'settled',
                    'outcome': 'failed',
                  },
                ],
              },
            ],
          },
        },
        onGap: () {},
      );
      expect(st.workflowRunsList.first['actors'], hasLength(1));
      expect(st.workflowRunsList.first['nodes'], hasLength(1));
      sum = extractWorkflowRunParallelSummary(st.workflowRunsList.first)!;
      expect(sum.currentPhase, isNull);
      expect(sum.actorsTotal, 1);
      expect(sum.actorsSettled, 1);
      expect(sum.actorsFailed, 1);
      expect(sum.nodesUnlisted, 4);
      expect(sum.nodesUnlistedSettled, 2);

      // 3) workflowRun.removed
      st.applyFrame(
        const {
          'fromSeq': 4,
          'toSeq': 5,
          'payload': {
            'kind': 'deltas',
            'deltas': [
              {
                'op': 'workflowRun.removed',
                'runId': 'run-delta',
                'revision': 5,
              },
            ],
          },
        },
        onGap: () {},
      );
      expect(st.workflowRunsList, isEmpty);
    });

    testWidgets('缺字段零变化、失败仅作状态不推断可恢复、无失败隐藏失败徽标、动态更新生效', (tester) async {
      tester.view.physicalSize = const Size(375, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // 1) 旧桌面缺字段 → 详情页零变化
      final appLegacy = _Pf12App();
      appLegacy.projection.snapshot = {
        'workflowRuns': {
          'revision': 1,
          'runs': [
            {
              'runId': 'run-old',
              'status': 'completed',
              'lastEventSequence': 2,
            },
          ],
        },
      };
      await tester.pumpWidget(
        AppStateScope(
          app: appLegacy,
          child: MaterialApp(
            theme: buildAppTheme(),
            home: const WorkflowRunDetailPage(
              sessionId: 's-pf12',
              runId: 'run-old',
              title: '旧桌面工作流',
              lastEventSequence: 2,
            ),
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const ValueKey('workflow-parallel-summary')), findsNothing);

      // 2) 非失败并行态：隐藏 failed 徽标；通过真实 workflowRun.updated 增量更新为含失败后显示失败数，但 resumable!=true 时不出恢复钮、零自动重试
      final appPar = _Pf12App();
      appPar.projection.applyFrame(
        const {
          'toSeq': 1,
          'payload': {
            'kind': 'snapshot',
            'snapshot': {
              'logEpoch': 'ep-par',
              'revision': 2,
              'control': {'phase': 'completed'},
              'rows': {'firstRowId': 1, 'totalCount': 0, 'window': []},
              'workflowRuns': {
                'revision': 2,
                'runs': [
                  {
                    'runId': 'run-par',
                    'status': 'completed',
                    'currentPhase': 'collect',
                    'lastEventSequence': 2,
                    'usage': {
                      'spentTokens': 1000,
                      'nodesUsed': 6,
                      'nodesUnlisted': 3,
                      'nodesUnlistedSettled': 3,
                    },
                    'unlistedByPhase': [
                      {
                        'phaseName': 'collect',
                        'actors': 4,
                        'actorsSettled': 4,
                        'actorsFailed': 0,
                        'settled': 3,
                      },
                    ],
                  },
                ],
              },
            },
          },
        },
        onGap: () {},
      );
      await tester.pumpWidget(
        AppStateScope(
          app: appPar,
          child: MaterialApp(
            theme: buildAppTheme(),
            home: const WorkflowRunDetailPage(
              sessionId: 's-pf12',
              runId: 'run-par',
              title: '并行巡检',
              lastEventSequence: 2,
            ),
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const ValueKey('workflow-parallel-summary')), findsOneWidget);
      expect(find.byKey(const ValueKey('workflow-summary-actors')), findsOneWidget);
      expect(find.text('执行体 4/4'), findsOneWidget);
      expect(find.byKey(const ValueKey('workflow-summary-failed')), findsNothing);
      expect(find.text('未列出节点 3/3'), findsOneWidget);

      // 通过官方 4.1.2 workflowRun.updated 增量帧推送失败与纯松散节点阶段桶
      appPar.projection.applyFrame(
        const {
          'fromSeq': 1,
          'toSeq': 2,
          'payload': {
            'kind': 'deltas',
            'deltas': [
              {
                'op': 'workflowRun.updated',
                'runId': 'run-par',
                'revision': 3,
                'run': {
                  'status': 'errored',
                  'currentPhase': 'audit',
                  'usage': {
                    'spentTokens': 2000,
                    'nodesUsed': 10,
                    'nodesUnlisted': 5,
                    'nodesUnlistedSettled': 2,
                  },
                  'unlistedByPhase': [
                    {
                      'phaseName': 'audit',
                      'actors': 6,
                      'actorsSettled': 5,
                      'actorsFailed': 2,
                      'settled': 2,
                    },
                    {
                      'phaseName': 'loose-phase',
                      'actors': 0,
                      'settled': 5,
                    },
                  ],
                },
              },
            ],
          },
        },
        onGap: () {},
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('workflow-summary-failed')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('workflow-summary-failed')),
          matching: find.text('失败 2'),
        ),
        findsOneWidget,
      );
      expect(find.text('节点 5'), findsOneWidget, reason: '纯松散节点阶段不得显示 0/0');
      expect(find.text('0/0'), findsNothing);
      expect(
        find.byKey(const ValueKey('workflow-run-resume')),
        findsNothing,
        reason: '失败数只作状态呈现，不得擅自推断可恢复',
      );
      expect(appPar.resumeCalls, 0, reason: '不得新增自动重试');
    });

    testWidgets('英文、320dp@1.3x、浅深主题零缺译零溢出 + 真字体采集', (tester) async {
      for (final cfg in const [
        (name: 'pf12-workflow-summary-light', brightness: Brightness.light, locale: 'zh-CN', width: 375.0, scale: 1.0),
        (name: 'pf12-workflow-summary-dark', brightness: Brightness.dark, locale: 'zh-CN', width: 375.0, scale: 1.0),
        (name: 'pf12-workflow-summary-en-320', brightness: Brightness.light, locale: 'en-US', width: 320.0, scale: 1.3),
      ]) {
        L10n.resetForTest();
        L10n.setTestLocale(cfg.locale);
        L10n.collectMissing = cfg.locale == 'en-US';
        tester.view.physicalSize = Size(cfg.width, 806);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        addTearDown(L10n.resetForTest);

        final app = _Pf12App();
        app.projection.snapshot = {
          'workflowRuns': {
            'revision': 4,
            'runs': [
              {
                'runId': 'run-par-vis',
                'status': 'running',
                'currentPhase': 'parallel-audit',
                'lastEventSequence': 12,
                'usage': {
                  'spentTokens': 4200,
                  'nodesUsed': 18,
                  'nodesUnlisted': 6,
                  'nodesUnlistedSettled': 4,
                },
                'actors': [
                  {
                    'siteId': 's1',
                    'ordinal': 0,
                    'status': 'completed',
                    'phaseName': 'parallel-audit',
                  },
                  {
                    'siteId': 's1',
                    'ordinal': 1,
                    'status': 'running',
                    'phaseName': 'parallel-audit',
                  },
                ],
                'nodes': [
                  {
                    'siteId': 's1',
                    'ordinal': 0,
                    'actorSiteId': 's1',
                    'actorOrdinal': 0,
                    'phase': 'settled',
                    'outcome': 'failed',
                  },
                ],
                'unlistedByPhase': [
                  {
                    'phaseName': 'parallel-audit',
                    'actors': 4,
                    'actorsSettled': 3,
                    'actorsFailed': 1,
                    'settled': 4,
                  },
                  {
                    'phaseName': 'verify-pass',
                    'actors': 2,
                    'actorsSettled': 2,
                    'actorsFailed': 0,
                    'settled': 2,
                  },
                ],
              },
            ],
          },
        };

        await tester.pumpWidget(
          RepaintBoundary(
            key: realFontShotKey,
            child: AppStateScope(
              app: app,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: reviewTheme(cfg.brightness),
                builder: (ctx, child) => MediaQuery(
                  data: MediaQuery.of(ctx).copyWith(
                    textScaler: TextScaler.linear(cfg.scale),
                  ),
                  child: child!,
                ),
                home: const WorkflowRunDetailPage(
                  sessionId: 's-pf12',
                  runId: 'run-par-vis',
                  title: '并行巡检工作流',
                  lastEventSequence: 12,
                ),
              ),
            ),
          ),
        );
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }

        if (cfg.locale == 'en-US') {
          expect(find.text('Current phase: parallel-audit'), findsOneWidget);
          expect(find.textContaining('：'), findsNothing);
          expect(find.text('Actors 6/8'), findsOneWidget);
          expect(
            find.descendant(
              of: find.byKey(const ValueKey('workflow-summary-failed')),
              matching: find.text('Failed 2'),
            ),
            findsOneWidget,
          );
          expect(find.text('Unlisted nodes 4/6'), findsOneWidget);
          expect(L10n.missingTranslations, isEmpty);
        }
        await snapWithRealFonts(tester, cfg.name);
        expect(tester.takeException(), isNull);
      }
    });
  });
}
