import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/conversation_status_projection.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/ui/conversation_composer.dart';
import 'package:zpocket/ui/conversation_composer_meta.dart';

/// 输入侧胶囊状态区：Goal／Todo／文件／Activity／上下文同排，空间不足整行横滑。
Finder _context() => find.byKey(const ValueKey('context-usage-entry'));
Finder _file() => find.byKey(const ValueKey('latest-file-changes-entry'));
Finder _mode() => find.byKey(const ValueKey('mode-switch'));
Finder _plan() => find.byKey(const ValueKey('plan-marker'));
Finder _scroll() => find.byKey(const ValueKey('status-capsules-scroll'));

ConversationState _usageState() => ConversationState()
  ..snapshot = {
    'usage': {
      'contextWindow': {'usedTokens': 5000, 'maxTokens': 200000},
    },
  };

GoalStatusProjection _goal() => const GoalStatusProjection(
  title: '完整状态区',
  objective: '完成状态区',
  status: 'active',
  iteration: 1,
  elapsedSeconds: 3,
  isLive: false,
  iterations: [],
);

TodoStatusProjection _todo() => const TodoStatusProjection(
  items: [
    TodoItemProjection(id: '1', content: '实现', status: 'inProgress'),
    TodoItemProjection(id: '2', content: '验收', status: 'pending'),
  ],
  completedCount: 0,
  totalCount: 2,
  phase: TodoPhase.running,
);

ActivityStatusProjection _activity() => const ActivityStatusProjection(
  runningItems: [
    ActivityItemProjection(
      id: 'work-1',
      kind: ActivityItemKind.bash,
      title: '后台任务',
      status: 'running',
      result: ActivityResult.running,
    ),
  ],
  endedItems: [],
  completedCount: 0,
  failedCount: 0,
  stoppedCount: 0,
  hasCompletedResult: false,
  hasFinishedResult: false,
  hasHistoryEntry: false,
  showSubagentDirectory: false,
  showWorkflowDirectory: false,
);

Future<void> _pump(
  WidgetTester tester, {
  double width = 375,
  double scale = 1,
  ConversationState? state,
  ConversationFileChangesStatus? fileChanges,
  GoalStatusProjection? goal,
  TodoStatusProjection? todo,
  ActivityStatusProjection? activity,
  bool english = false,
  bool inColumn = false,
  VoidCallback? onContextTap,
  VoidCallback? onFileChangesTap,
  VoidCallback? onGoalTap,
  VoidCallback? onTodoTap,
  VoidCallback? onActivityTap,
}) async {
  tester.view.physicalSize = Size(width, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  L10n.setTestLocale(english ? 'en-US' : 'zh-CN');
  final infoRow = InfoRow(
    state: state ?? ConversationState(),
    fileChanges: fileChanges,
    goal: goal,
    todo: todo,
    activity: activity,
    onContextTap: onContextTap,
    onFileChangesTap: onFileChangesTap,
    onGoalTap: onGoalTap,
    onTodoTap: onTodoTap,
    onActivityTap: onActivityTap,
  );
  await tester.pumpWidget(
    AppStateScope(
      app: AppState(),
      child: MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(
              size: Size(width, 700),
              textScaler: TextScaler.linear(scale),
            ),
            child: inColumn ? Column(children: [infoRow]) : infoRow,
          ),
        ),
      ),
    ),
  );
}

void main() {
  tearDown(L10n.resetForTest);

  testWidgets('上下文容量从长进度条改为胶囊，点按打开既有详情入口', (tester) async {
    var taps = 0;
    await _pump(tester, state: _usageState(), onContextTap: () => taps++);

    expect(_context(), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('上下文'), findsOneWidget);
    expect(find.text('3%'), findsOneWidget);
    expect(_mode(), findsNothing, reason: '权限与计划已移入 InputBar');
    expect(find.byKey(const ValueKey('compact-entry')), findsNothing);
    expect(tester.getSize(_context()).height, 32);
    await tester.tap(_context());
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('真实 Column 父级下胶囊行仍从 12dp 左缘开始，不随内容宽度居中', (
    tester,
  ) async {
    await _pump(tester, state: _usageState(), inColumn: true);
    expect(tester.getRect(_scroll()).left, 12);
    expect(tester.getRect(_scroll()).width, 375 - 24);
    expect(tester.getRect(_context()).left, 12);
    expect(tester.takeException(), isNull);
  });

  testWidgets('上下文高占用时百分比读数与标签同为 warning 色', (tester) async {
    final state = ConversationState()
      ..snapshot = {
        'usage': {
          'contextWindow': {'usedTokens': 460000, 'maxTokens': 500000},
        },
      };
    await _pump(tester, state: state);
    expect(find.text('92%'), findsOneWidget);
    final warning = tester.element(_context()).colors.warning;
    final paragraph = tester.renderObject<RenderParagraph>(find.text('92%'));
    expect(paragraph.text.style?.color, warning);
  });

  testWidgets('无 contextWindow：胶囊保留但显示未知，不再伪造 0/1000k', (
    tester,
  ) async {
    await _pump(tester);
    expect(_context(), findsOneWidget);
    expect(find.text('--'), findsOneWidget);
    expect(find.text('0/1000k'), findsNothing);
    expect(_file(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('文件改动并入同一状态行：增删数与 discontinuous 均保留', (
    tester,
  ) async {
    var taps = 0;
    await _pump(
      tester,
      state: _usageState(),
      fileChanges: (
        files: 2,
        additions: 14,
        deletions: 3,
        reverted: false,
        discontinuous: true,
      ),
      onFileChangesTap: () => taps++,
    );

    expect(find.descendant(of: find.byType(InfoRow), matching: _file()), findsOneWidget);
    expect(find.text('+14'), findsOneWidget);
    expect(find.text('-3'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('latest-file-changes-discontinuous')),
      findsOneWidget,
    );
    await tester.ensureVisible(_file());
    await tester.tap(_file());
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('已撤销状态仍在文件胶囊内，并保留增删数', (tester) async {
    await _pump(
      tester,
      fileChanges: (
        files: 1,
        additions: 5,
        deletions: 2,
        reverted: true,
        discontinuous: false,
      ),
    );
    expect(find.byKey(const ValueKey('latest-file-changes-reverted')), findsOneWidget);
    expect(find.text('已撤销'), findsOneWidget);
    expect(find.text('+5'), findsOneWidget);
    expect(find.text('-2'), findsOneWidget);
  });

  testWidgets('英文 320（系统 1.3 倍字、chrome 固定字号）：完整胶囊横向可达', (
    tester,
  ) async {
    await _pump(
      tester,
      width: 320,
      scale: 1.3,
      state: _usageState(),
      english: true,
      goal: _goal(),
      todo: _todo(),
      activity: _activity(),
      fileChanges: (
        files: 2,
        additions: 14,
        deletions: 3,
        reverted: false,
        discontinuous: false,
      ),
    );

    expect(find.text('Context'), findsOneWidget);
    final fileTooltip = tester.widget<Tooltip>(
      find.ancestor(of: _file(), matching: find.byType(Tooltip)),
    );
    expect(fileTooltip.message, '2 files changed');
    expect(find.byKey(const ValueKey('goal-capsule')), findsOneWidget);
    expect(find.byKey(const ValueKey('todo-capsule')), findsOneWidget);
    expect(find.byKey(const ValueKey('activity-capsule')), findsOneWidget);
    expect(_mode(), findsNothing);

    final scrollable = find.descendant(
      of: _scroll(),
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scrollable).position;
    expect(position.maxScrollExtent, greaterThan(0));
    await tester.drag(_scroll(), const Offset(-160, 0));
    await tester.pump();
    expect(position.pixels, greaterThan(0), reason: '用户真实横滑必须能带动胶囊行');
    Future<void> expectFullyVisible(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pump();
      final rect = tester.getRect(finder);
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(320));
    }

    await expectFullyVisible(_file());
    await expectFullyVisible(find.byKey(const ValueKey('activity-capsule')));
    await expectFullyVisible(_context());
    expect(tester.takeException(), isNull);
  });

  testWidgets('模式图标位于加号旁并保留计划角标，点击打开同一模式入口', (
    tester,
  ) async {
    var taps = 0;
    final controller = TextEditingController();
    final focusNode = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focusNode.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: InputBar(
            controller: controller,
            focusNode: focusNode,
            running: false,
            sending: false,
            onSend: () {},
            onStop: () {},
            onAdd: () {},
            modeLabel: '完全访问',
            modeIcon: Icons.gpp_maybe_outlined,
            modePending: true,
            planEnabled: true,
            onModeTap: () => taps++,
          ),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('add-trigger')), findsOneWidget);
    expect(_mode(), findsOneWidget);
    expect(_plan(), findsOneWidget);
    expect(
      tester.getRect(_mode()).left,
      moreOrLessEquals(
        tester.getRect(find.byKey(const ValueKey('add-trigger'))).right,
      ),
    );
    await tester.tap(_mode());
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });
}
