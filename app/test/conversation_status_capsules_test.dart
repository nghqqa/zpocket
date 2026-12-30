import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/transport/z_transport.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/cache_policy.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/ui/background_bash_output_page.dart';
import 'package:zpocket/ui/conversation_page.dart';
import 'package:zpocket/ui/conversation_composer.dart';
import 'package:zpocket/ui/conversation_status_capsules.dart';
import 'package:zpocket/ui/conversation_tool_tiles.dart';
import 'package:zpocket/ui/goal_panel.dart';

import 'real_font_snapshot.dart';

class _StatusSub implements ConversationSubscription {
  _StatusSub(this.state);

  @override
  final ConversationState state;
  @override
  bool get hasLiveFrames => true;
  @override
  String get subscriptionId => 'sub-status';
  @override
  bool get isDisposed => false;
  @override
  String get topic => 'conversation/s1';
  @override
  Future<void> dispose() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StatusApp extends AppState {
  _StatusApp(this.snapshotControl) {
    liveState = ConversationState()
      ..snapshot = snapshotControl
      ..ready = true
      ..rows = const [
        {'rowId': 1, 'kind': 'userInput', 'text': '完成状态区'},
        {'rowId': 2, 'kind': 'turnHeader', 'state': 'completedSuccess'},
        {'rowId': 3, 'kind': 'assistantText', 'state': 'complete', 'text': '好'},
      ];
    sub = _StatusSub(liveState);
    activeProfile = AccountV2Profile(
      deviceSid: 'd-status',
      label: '测试电脑',
      addedAt: DateTime(2026, 1, 1),
    );
  }

  final Map<String, dynamic> snapshotControl;
  late final ConversationState liveState;
  late final _StatusSub sub;
  Object? subscribeError;
  LinkPhase? phaseOverride;
  final pauseCalls = <String>[];
  final resumeCalls = <String>[];
  final cancelCalls = <String>[];

  @override
  Map<String, ConversationState> get conversationStates => {'s1': liveState};

  @override
  LinkPhase get phase => phaseOverride ?? LinkPhase.online;

  @override
  Future<ConversationSubscription> ensureConversation(
    String sessionId, {
    Object? seedCacheEntry,
  }) async {
    final error = subscribeError;
    if (error != null) throw error;
    return sub;
  }

  @override
  Future<SessionCacheEntry?> readSessionCache(String id) async =>
      SessionCacheEntry(
        deviceSid: 'd-status',
        sessionId: id,
        rows: const [
          {'rowId': 1, 'kind': 'userInput', 'text': '完成状态区'},
          {'rowId': 2, 'kind': 'turnHeader', 'state': 'completedSuccess'},
          {'rowId': 3, 'kind': 'assistantText', 'state': 'complete', 'text': '好'},
        ],
        logEpoch: 'e1',
        lastSeq: 3,
        firstRowId: 1,
        totalCount: 3,
        snapshotControl: snapshotControl,
        savedAt: DateTime(2026, 1, 1).millisecondsSinceEpoch,
        byteSize: 1024,
      );

  @override
  Future<dynamic> pauseGoal(String sessionId) async {
    pauseCalls.add(sessionId);
    return {'status': 'accepted'};
  }

  @override
  Future<dynamic> resumeGoal(String sessionId) async {
    resumeCalls.add(sessionId);
    return {'status': 'accepted'};
  }

  @override
  Future<dynamic> cancelBackgroundWork(String sessionId, String workId) async {
    cancelCalls.add(workId);
    return {'status': 'accepted'};
  }

  @override
  Future<dynamic> backgroundBashOutput(String sessionId, String workId) async =>
      {'text': 'line 1\nline 2', 'truncated': false};
}

Map<String, dynamic> _latestHeader() => {
  'rowId': 2,
  'kind': 'turnHeader',
  'entityId': 'th-1',
  'state': 'completedSuccess',
  'fileChanges': {
    'files': 2,
    'additions': 14,
    'deletions': 3,
    'state': 'active',
    'version': 1,
  },
};

Map<String, dynamic> _snapshot({bool goalPaused = false, bool manyTodos = false}) => {
  'title': '完整状态区',
  'control': const {'phase': 'completed'},
  'config': const {'mode': 'yolo', 'planEnabled': true},
  'availability': const {
    'pauseGoal': {'allowed': true},
    'resumeGoal': {'allowed': true},
  },
  'usage': {
    'contextWindow': {'usedTokens': 259000, 'maxTokens': 500000},
  },
  'goal': {
    'objective': '完成完整状态区',
    'summaryTitle': '完整状态区',
    'status': goalPaused ? 'paused' : 'active',
    'iteration': 1,
    'timeUsedSeconds': 5,
    'iterations': [
      {
        'iteration': 1,
        'items': [
          {'id': 'g1', 'content': '完成投影', 'status': 'completed'},
        ],
      },
    ],
    'verifications': const [],
  },
  'plan': {
    'items': [
      if (manyTodos)
        for (var i = 0; i < 30; i++)
          {'id': 'done-$i', 'content': '已完成任务 $i', 'status': 'completed'},
      {'id': 'current', 'content': '当前任务', 'status': 'inProgress'},
      {'id': 'next', 'content': '下一任务', 'status': 'pending'},
    ],
  },
  'latestFileChanges': _latestHeader(),
  'backgroundWorks': [
    {
      'workId': 'b1',
      'kind': 'bash',
      'title': '后台测试',
      'status': 'running',
      'startedAt': DateTime.now().millisecondsSinceEpoch - 5000,
      'cancellable': true,
    },
  ],
  'workflowRuns': const {'runs': []},
  'subagents': {
    'endedTotal': 1,
    'running': const [],
    'ended': [
      {
        'childSessionId': 'child-old',
        'title': '旧代理',
        'subagentType': 'reviewer',
        'status': 'success',
        'endedAt': 5000,
      },
    ],
  },
  'activitySummaryDismissed': {
    'at': 6000,
    'workIds': const [],
    'subagentIds': ['child-old'],
    'workflowRunIds': const [],
  },
  'activityAvatarDismissed': {
    'at': 6000,
    'workIds': const [],
    'subagentIds': ['child-old'],
    'workflowRunIds': const [],
  },
};

Map<String, dynamic> _activitySnapshotMany() {
  final snapshot = _snapshot();
  final works = snapshot['backgroundWorks'] as List;
  for (var i = 2; i <= 8; i++) {
    works.add({
      'workId': 'b$i',
      'kind': 'bash',
      'title': '后台任务 $i',
      'status': 'running',
      'startedAt': DateTime.now().millisecondsSinceEpoch - i * 1000,
      'cancellable': true,
    });
  }
  return snapshot;
}

Future<void> _pumpFrames(WidgetTester tester, [int count = 12]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<_StatusApp> _pumpPage(
  WidgetTester tester, {
  Map<String, dynamic>? snapshot,
  Brightness brightness = Brightness.light,
  Size size = const Size(375, 806),
  double scale = 1,
  bool english = false,
  bool readOnly = false,
  Object? subscribeError,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  if (english) {
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
  }
  final app = _StatusApp(snapshot ?? _snapshot())
    ..subscribeError = subscribeError;
  await tester.pumpWidget(
    RepaintBoundary(
      key: realFontShotKey,
      child: AppStateScope(
        app: app,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: reviewTheme(brightness),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
            ),
            child: child!,
          ),
          home: ConversationPage(
            sessionId: 's1',
            title: '完整状态区',
            readOnly: readOnly,
          ),
        ),
      ),
    ),
  );
  await _pumpFrames(tester);
  return app;
}

void main() {
  setUpAll(loadRealFonts);
  tearDown(L10n.resetForTest);

  testWidgets('完整状态区顺序、唯一模式入口与无重复 Goal／后台面板', (tester) async {
    await _pumpPage(tester);

    expect(find.byType(GoalPanel), findsNothing);
    expect(find.byKey(const ValueKey('mode-switch')), findsOneWidget);
    expect(find.byKey(const ValueKey('plan-marker')), findsOneWidget);
    for (final key in const [
      'goal-capsule',
      'todo-capsule',
      'activity-capsule',
      'context-usage-entry',
      'latest-file-changes-entry',
    ]) {
      expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
    }
    expect(find.byKey(const ValueKey('background-works-panel')), findsNothing);

    final goal = tester.getRect(find.byKey(const ValueKey('goal-capsule')));
    final todo = tester.getRect(find.byKey(const ValueKey('todo-capsule')));
    final file = tester.getRect(
      find.byKey(const ValueKey('latest-file-changes-entry')),
    );
    final activity = tester.getRect(find.byKey(const ValueKey('activity-capsule')));
    final context = tester.getRect(find.byKey(const ValueKey('context-usage-entry')));
    expect(goal.left, 12);
    expect(todo.left, greaterThan(goal.left));
    expect(file.left, greaterThan(todo.left));
    expect(activity.left, greaterThan(file.left));
    expect(context.left, greaterThan(activity.left));

    await tester.tap(find.byKey(const ValueKey('mode-switch')));
    await _pumpFrames(tester, 4);
    expect(find.byKey(const ValueKey('plan-switch')), findsOneWidget);
    expect(find.byKey(const ValueKey('mode-yolo')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Goal 弹层保留迭代与暂停／恢复；缓存页也无顶部折叠卡', (tester) async {
    final app = await _pumpPage(tester);
    await tester.tap(find.byKey(const ValueKey('goal-capsule')));
    await _pumpFrames(tester, 5);

    expect(find.byType(GoalPanel), findsOneWidget);
    expect(find.text('暂停'), findsOneWidget);
    expect(find.text('1/1'), findsOneWidget);
    await snapWithRealFonts(tester, 'goal-status-sheet-light');

    await tester.tap(find.text('暂停'));
    await _pumpFrames(tester, 4);
    expect(app.pauseCalls, ['s1']);

    await tester.tapAt(const Offset(5, 5));
    await _pumpFrames(tester, 4);
    await tester.pumpWidget(const SizedBox());
    final pausedApp = await _pumpPage(
      tester,
      snapshot: _snapshot(goalPaused: true),
    );
    await tester.tap(find.byKey(const ValueKey('goal-capsule')));
    await _pumpFrames(tester, 4);
    expect(find.text('恢复'), findsOneWidget);
    await tester.tap(find.text('恢复'));
    await _pumpFrames(tester, 4);
    expect(pausedApp.resumeCalls, ['s1']);
    await tester.pumpWidget(const SizedBox());
    await _pumpPage(tester, brightness: Brightness.dark);
    await tester.tap(find.byKey(const ValueKey('goal-capsule')));
    await _pumpFrames(tester, 4);
    await snapWithRealFonts(tester, 'goal-status-sheet-dark');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Todo 详情保留顺序与 completed 删除线，并定位当前项', (tester) async {
    final app = await _pumpPage(tester, snapshot: _snapshot(manyTodos: true));
    await tester.tap(find.byKey(const ValueKey('todo-capsule')));
    await _pumpFrames(tester, 8);

    expect(find.byType(PlanItemsList), findsOneWidget);
    expect(find.text('当前任务'), findsOneWidget);
    final completed = tester.widget<Text>(find.text('已完成任务 0'));
    expect(completed.style?.decoration, TextDecoration.lineThrough);
    final scrollable = find.descendant(
      of: find.byType(PlanItemsList),
      matching: find.byType(Scrollable),
    );
    expect(
      tester.state<ScrollableState>(scrollable).position.pixels,
      greaterThan(0),
      reason: '当前项在列表尾部时必须自动滚到可见',
    );
    for (final item in app.liveState.snapshot!['plan']['items'] as List) {
      item['status'] = 'completed';
    }
    app.liveState.notifyListeners();
    await _pumpFrames(tester, 4);
    expect(
      tester.widget<Text>(find.text('当前任务')).style?.decoration,
      TextDecoration.lineThrough,
      reason: '弹层必须随 state 更新，不能停留在打开瞬间',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Todo 清单弹层带完成计数与进度条，并随快照推进', (tester) async {
    final app = await _pumpPage(tester);
    await tester.tap(find.byKey(const ValueKey('todo-capsule')));
    await _pumpFrames(tester, 8);

    // 计数文本挂在自定义 Text 组件上——按键向下找文本，不做类型转换。
    Finder count(String s) => find.descendant(
      of: find.byKey(const ValueKey('todo-sheet-progress')),
      matching: find.text(s),
    );
    double progress() => tester
        .widget<TodoProgressBar>(find.byKey(const ValueKey('todo-sheet-progress-bar')))
        .progress;
    // 默认清单：当前项进行中 + 下一项待办 → 0/2。
    expect(count('0/2'), findsOneWidget);
    expect(progress(), 0);

    final items = app.liveState.snapshot!['plan']['items'] as List;
    (items[0] as Map)['status'] = 'completed';
    app.liveState.notifyListeners();
    await _pumpFrames(tester, 4);
    expect(count('1/2'), findsOneWidget);
    expect(progress(), 0.5);

    (items[1] as Map)['status'] = 'completed';
    app.liveState.notifyListeners();
    await _pumpFrames(tester, 4);
    expect(count('2/2'), findsOneWidget);
    expect(progress(), 1, reason: '全部完成 → 进度条满格');
    expect(tester.takeException(), isNull);
  });

  testWidgets('TodoProgressBar：总数为 0 不占位，比例夹在 0..1', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(body: TodoProgressBar(completed: 3, total: 0)),
      ),
    );
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(const TodoProgressBar(completed: 5, total: 4).progress, 1);
    expect(const TodoProgressBar(completed: -1, total: 4).progress, 0);
  });

  testWidgets('Goal 副标题区分 active／verifying／verified 与空首轮', (
    tester,
  ) async {
    final verifying = _snapshot();
    verifying['goal']?['status'] = 'verifying';
    verifying['goal']?['activeRunStartedAtMs'] =
        DateTime.now().millisecondsSinceEpoch - 4000;
    await _pumpPage(tester, snapshot: verifying);
    expect(
      tester.widget<ToolbarPill>(
        find.byKey(const ValueKey('goal-capsule')),
      ).subLabel,
      '验证中',
    );

    await tester.pumpWidget(const SizedBox());
    final active = _snapshot();
    active['goal']!.remove('activeRunStartedAtMs');
    await _pumpPage(tester, snapshot: active);
    expect(
      tester.widget<ToolbarPill>(
        find.byKey(const ValueKey('goal-capsule')),
      ).subLabel,
      '5 秒',
    );

    await tester.pumpWidget(const SizedBox());
    final verified = _snapshot()
      ..['goal']?['status'] = 'verified'
      ..['goal']?['iterations'] = const []
      ..['goal']?['verifications'] = const [];
    await _pumpPage(tester, snapshot: verified);
    expect(
      tester.widget<ToolbarPill>(
        find.byKey(const ValueKey('goal-capsule')),
      ).subLabel,
      isNull,
    );
    await tester.tap(find.byKey(const ValueKey('goal-capsule')));
    await _pumpFrames(tester, 4);
    expect(find.text('0/0'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('宽屏与英文恢复完整 Todo／文件文案，且不省略', (tester) async {
    final snapshot = _snapshot();
    snapshot['plan'] = {
      'items': [
        {'id': 'done', 'content': '已完成', 'status': 'completed'},
        {'id': 'todo', 'content': '待办', 'status': 'pending'},
      ],
    };
    await _pumpPage(tester, snapshot: snapshot, size: const Size(700, 806));
    expect(find.text('待办'), findsOneWidget);
    expect(find.text('2 个文件变更'), findsOneWidget);
    expect(
      tester.renderObject<RenderParagraph>(find.text('2 个文件变更')).didExceedMaxLines,
      isFalse,
    );

    await tester.pumpWidget(const SizedBox());
    await _pumpPage(
      tester,
      snapshot: snapshot,
      size: const Size(700, 806),
      english: true,
    );
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('2 files changed'), findsOneWidget);
    expect(
      tester.renderObject<RenderParagraph>(find.text('2 files changed')).didExceedMaxLines,
      isFalse,
    );
    expect(L10n.missingTranslations, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('availability.allowed=false 时暂停按钮禁用且零调用', (tester) async {
    final snapshot = _snapshot()
      ..['availability'] = {
        'pauseGoal': {'allowed': false},
        'resumeGoal': {'allowed': false},
      };
    final app = await _pumpPage(tester, snapshot: snapshot);
    await tester.tap(find.byKey(const ValueKey('goal-capsule')));
    await _pumpFrames(tester, 4);
    final pause = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, '暂停'),
    );
    expect(pause.onPressed, isNull);
    await tester.tap(find.text('暂停'), warnIfMissed: false);
    expect(app.pauseCalls, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('readOnly 子会话只读展示，暂停／推进与 Activity 停止均禁用', (
    tester,
  ) async {
    final app = await _pumpPage(tester, readOnly: true);
    await tester.tap(find.byKey(const ValueKey('goal-capsule')));
    await _pumpFrames(tester, 4);
    expect(
      tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, '暂停'),
      ).onPressed,
      isNull,
    );
    expect(
      tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, '推进'),
      ).onPressed,
      isNull,
    );
    await tester.tapAt(const Offset(5, 5));
    await _pumpFrames(tester, 3);

    await tester.ensureVisible(
      find.byKey(const ValueKey('activity-capsule')),
    );
    await tester.tap(find.byKey(const ValueKey('activity-capsule')));
    await _pumpFrames(tester, 4);
    expect(find.byType(ActivityStatusSheet), findsOneWidget);
    expect(find.byKey(const ValueKey('activity-cancel-b1')), findsNothing);
    expect(app.pauseCalls, isEmpty);
    expect(app.cancelCalls, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('更新说明配图：完整状态区五项齐全，末项可横滑到达（浅/深）', (
    tester,
  ) async {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      final snapshot = _snapshot();
      snapshot['title'] = '整理季度报告';
      snapshot['goal'] = {
        ...snapshot['goal'] as Map<String, dynamic>,
        'objective': '整理季度报告',
        'summaryTitle': '整理季度报告',
      };
      await _pumpPage(
        tester,
        snapshot: snapshot,
        brightness: brightness,
        size: const Size(500, 806),
      );
      for (final key in const [
        'goal-capsule',
        'todo-capsule',
        'latest-file-changes-entry',
        'activity-capsule',
        'context-usage-entry',
      ]) {
        expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
      }
      final tag = brightness == Brightness.light ? 'light' : 'dark';
      await snapWithRealFonts(tester, 'whats-new-status-capsules-$tag');
      // 不同系统的 CJK 字体宽度不同，末项初始可能在屏外；
      // 产品保证的是可横滑到达，而不是所有字体下都必须首屏同框。
      await tester.ensureVisible(
        find.byKey(const ValueKey('context-usage-entry')),
      );
      await _pumpFrames(tester, 2);
      final context = tester.getRect(
        find.byKey(const ValueKey('context-usage-entry')),
      );
      expect(context.right, lessThanOrEqualTo(500));
    }
  });

  testWidgets('Activity 弹层可取消运行项并保留下钻与目录；浅深英文采集', (tester) async {
    for (final cfg in const [
      (name: 'light', brightness: Brightness.light, width: 375.0, scale: 1.0, english: false),
      (name: 'dark', brightness: Brightness.dark, width: 375.0, scale: 1.0, english: false),
      (name: 'en-320', brightness: Brightness.light, width: 320.0, scale: 1.3, english: true),
    ]) {
      final app = await _pumpPage(
        tester,
        snapshot: _activitySnapshotMany(),
        brightness: cfg.brightness,
        size: Size(cfg.width, 806),
        scale: cfg.scale,
        english: cfg.english,
      );
      await snapWithRealFonts(tester, 'full-status-row-${cfg.name}');

      await tester.ensureVisible(
        find.byKey(const ValueKey('activity-capsule')),
      );
      await tester.tap(find.byKey(const ValueKey('activity-capsule')));
      await _pumpFrames(tester, 5);
      expect(find.byType(ActivityStatusSheet), findsOneWidget);
      expect(find.byKey(const ValueKey('activity-cancel-b1')), findsOneWidget);
      await snapWithRealFonts(tester, 'activity-status-sheet-${cfg.name}');
      final directoryScroll = find.descendant(
        of: find.byType(ActivityStatusSheet),
        matching: find.byType(Scrollable),
      );
      await tester.drag(directoryScroll.first, const Offset(0, -280));
      await _pumpFrames(tester, 3);
      expect(
        find.byKey(const ValueKey('activity-subagent-directory')),
        findsOneWidget,
      );
      if (cfg.name == 'light') {
        final sheetScroll = find.descendant(
          of: find.byType(ActivityStatusSheet),
          matching: find.byType(Scrollable),
        );
        await tester.drag(sheetScroll.first, const Offset(0, -280));
        await _pumpFrames(tester, 4);
        expect(
          find.byKey(const ValueKey('activity-item-bash-b8')),
          findsOneWidget,
          reason: '多条活动必须可滚动到尾部',
        );
        await snapWithRealFonts(tester, 'activity-status-sheet-light-scrolled');
      }
      await tester.ensureVisible(
        find.byKey(const ValueKey('activity-cancel-b1')),
      );
      await tester.tap(find.byKey(const ValueKey('activity-cancel-b1')));
      await _pumpFrames(tester, 4);
      expect(app.cancelCalls, ['b1']);

      await tester.tap(find.byKey(const ValueKey('activity-item-bash-b1')));
      await _pumpFrames(tester, 6);
      expect(find.byType(BackgroundBashOutputPage), findsOneWidget);
      Navigator.of(tester.element(find.byType(BackgroundBashOutputPage))).pop();
      await _pumpFrames(tester, 4);
      expect(
        find.byType(ActivityStatusSheet),
        findsNothing,
        reason: '下钻必须先关闭活动弹层，返回不得落在旧列表上',
      );
      await tester.tapAt(const Offset(5, 5));
      await _pumpFrames(tester, 4);
      if (cfg.english) {
        expect(L10n.missingTranslations, isEmpty);
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Activity 最后一个运行项结束后弹层立即移除旧行', (tester) async {
    final app = await _pumpPage(tester);
    await tester.ensureVisible(
      find.byKey(const ValueKey('activity-capsule')),
    );
    await tester.tap(find.byKey(const ValueKey('activity-capsule')));
    await _pumpFrames(tester, 4);
    expect(find.byKey(const ValueKey('activity-item-bash-b1')), findsOneWidget);

    app.liveState.snapshot?['backgroundWorks'].clear();
    app.liveState.notifyListeners();
    await _pumpFrames(tester, 4);
    expect(find.byKey(const ValueKey('activity-item-bash-b1')), findsNothing);
    expect(find.byKey(const ValueKey('activity-cancel-b1')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('英文断连同步失败横幅整句翻译并采集', (tester) async {
    await _pumpPage(
      tester,
      size: const Size(320, 806),
      scale: 1.3,
      english: true,
      subscribeError: StateError('no active computer'),
    );
    expect(find.textContaining('Sync failed:'), findsOneWidget);
    expect(find.textContaining('showing cached content; tap to retry'), findsOneWidget);
    expect(find.textContaining('当前没有已连接'), findsNothing);
    expect(find.textContaining('当前显示本地缓存'), findsNothing);
    await snapWithRealFonts(tester, 'full-status-sync-error-en-320');
    expect(tester.takeException(), isNull);
  });

  testWidgets('断链时 Goal／Activity 操作禁用；打开后掉线也不发取消命令', (
    tester,
  ) async {
    final app = await _pumpPage(tester);
    app.phaseOverride = LinkPhase.reconnecting;
    app.liveState.notifyListeners();
    await _pumpFrames(tester, 3);

    await tester.tap(find.byKey(const ValueKey('goal-capsule')));
    await _pumpFrames(tester, 3);
    expect(
      tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, '暂停'),
      ).onPressed,
      isNull,
    );
    expect(
      tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, '推进'),
      ).onPressed,
      isNull,
    );
    await tester.tapAt(const Offset(5, 5));
    await _pumpFrames(tester, 3);

    await tester.ensureVisible(find.byKey(const ValueKey('activity-capsule')));
    await tester.tap(find.byKey(const ValueKey('activity-capsule')));
    await _pumpFrames(tester, 3);
    expect(find.byKey(const ValueKey('activity-cancel-b1')), findsNothing);
    expect(app.cancelCalls, isEmpty);

    await tester.tapAt(const Offset(5, 5));
    await _pumpFrames(tester, 3);

    // 在线打开后掉线：点击时也必须短路，不等待 waitHealthy 的 45 秒。
    app.phaseOverride = LinkPhase.online;
    app.liveState.notifyListeners();
    await _pumpFrames(tester, 3);
    await tester.ensureVisible(find.byKey(const ValueKey('activity-capsule')));
    await tester.tap(find.byKey(const ValueKey('activity-capsule')));
    await _pumpFrames(tester, 3);
    app.phaseOverride = LinkPhase.reconnecting;
    app.liveState.notifyListeners();
    await _pumpFrames(tester, 2);
    await tester.tap(find.byKey(const ValueKey('activity-cancel-b1')));
    await _pumpFrames(tester, 3);
    expect(app.cancelCalls, isEmpty);
    expect(find.text('当前未连接电脑，操作未执行'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Goal 弹层在断链与恢复间实时更新操作可用性', (tester) async {
    final app = await _pumpPage(tester);
    await tester.tap(find.byKey(const ValueKey('goal-capsule')));
    await _pumpFrames(tester, 3);
    expect(
      tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, '暂停'),
      ).onPressed,
      isNotNull,
    );

    app.phaseOverride = LinkPhase.reconnecting;
    app.liveState.notifyListeners();
    await _pumpFrames(tester, 3);
    expect(
      tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, '暂停'),
      ).onPressed,
      isNull,
    );
    await tester.tap(find.text('暂停'), warnIfMissed: false);
    expect(app.pauseCalls, isEmpty);

    app.phaseOverride = LinkPhase.online;
    app.liveState.notifyListeners();
    await _pumpFrames(tester, 3);
    expect(
      tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, '暂停'),
      ).onPressed,
      isNotNull,
    );

    app.phaseOverride = LinkPhase.reconnecting;
    app.liveState.notifyListeners();
    await _pumpFrames(tester, 3);
    expect(
      tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, '暂停'),
      ).onPressed,
      isNull,
    );
    await tester.tap(find.text('暂停'), warnIfMissed: false);
    expect(app.pauseCalls, isEmpty);
    expect(tester.takeException(), isNull);
  });

  test('Activity 时间戳异常不显示荒谬时长', () {
    final now = DateTime(2026, 12, 8).millisecondsSinceEpoch;
    expect(activityElapsedSeconds(now - 5000, null, nowMs: now), 5);
    expect(activityElapsedSeconds(1000, null, nowMs: now), isNull);
    expect(activityElapsedSeconds(now + 1000, null, nowMs: now), isNull);
    expect(
      activityElapsedSeconds(
        now - const Duration(days: 366).inMilliseconds,
        null,
        nowMs: now,
      ),
      isNull,
    );
  });

  testWidgets('历史 TodoTile 仍是独立清单，不被状态胶囊替代', (tester) async {
    final row = <String, dynamic>{
      'rowId': 1,
      'status': 'success',
      'input': {
        'todos': [
          {'content': '已完成任务', 'status': 'completed'},
          {'content': '当前任务', 'status': 'in_progress'},
        ],
      },
    };
    expect(TodoTile.todosOf(row), hasLength(2));
    final openByRow = <int, bool>{1: false};
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: TodoTile(
            row: row,
            openByRow: openByRow,
            turnRunning: false,
          ),
        ),
      ),
    );
    expect(find.byType(TodoTile), findsOneWidget);
    expect(find.textContaining('当前任务'), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);
    expect(
      tester
          .widget<TodoProgressBar>(find.byKey(const ValueKey('todo-tile-progress-1')))
          .progress,
      0.5,
      reason: '收起态也常驻完成进度条（桌面端 4.2.3 对位）',
    );
    await tester.tap(find.byType(TodoTile));
    await tester.pump();
    expect(find.text('已完成任务'), findsOneWidget);
    expect(openByRow[1], isTrue);
    expect(tester.takeException(), isNull);
  });
}
