import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/conversation_status_projection.dart';
import 'package:zpocket/transport/conversation.dart';

Map<String, dynamic> _goal() => {
  'objective': '完成输入区改造',
  'summaryTitle': '完整状态区',
  'status': 'active',
  'iteration': 2,
  'timeUsedSeconds': 12,
  'activeRunStartedAtMs': 9000,
  'iterations': [
    {
      'iteration': 1,
      'items': [
        {'id': 'a', 'content': '完成投影', 'status': 'completed'},
      ],
    },
    {
      'iteration': 2,
      'items': [
        {'id': 'b', 'content': '完成 UI', 'status': 'inProgress'},
        {'id': 'c', 'content': '验收', 'status': 'pending'},
      ],
    },
  ],
  'verifications': [
    {'iteration': 1, 'outcome': 'pass', 'nextAction': '继续做 UI'},
  ],
};

Map<String, dynamic> _activitySnapshot() => {
  'backgroundWorks': [
    {
      'workId': 'b1',
      'kind': 'bash',
      'title': '运行测试',
      'status': 'running',
      'startedAt': 1000,
      'cancellable': true,
    },
    {
      'workId': 'run-1',
      'kind': 'workflow',
      'title': '发布工作流',
      'status': 'running',
      'startedAt': 2000,
    },
    {
      'workId': 'old-bash',
      'kind': 'bash',
      'title': '旧命令',
      'status': 'resultPending',
      'startedAt': 500,
      'endedAt': 3000,
      'resultSummary': '完成 3 项',
    },
  ],
  'workflowRuns': {
    'runs': [
      {
        'runId': 'run-1',
        'toolCallId': 'tool-1',
        'status': 'running',
        'actors': [
          {'sessionId': 'child-workflow'},
        ],
      },
      {'runId': 'run-2', 'status': 'completed', 'actors': const []},
      {'runId': 'run-3', 'status': 'errored', 'actors': const []},
    ],
  },
  'subagents': {
    'endedTotal': 2,
    'running': [
      {
        'childSessionId': 'child-a',
        'title': '审查代理',
        'subagentType': 'reviewer',
        'status': 'running',
        'startedAt': 1500,
        'stopControl': {'taskId': 'task-a', 'executionId': 'exec-a'},
      },
      {
        'childSessionId': 'child-workflow',
        'title': '工作流子代理',
        'subagentType': 'worker',
        'status': 'running',
        'startedAt': 1200,
      },
    ],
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
};

void main() {
  group('Goal 投影', () {
    test('标题、active 实时耗时与逐轮摘要来自同一 goal', () {
      final projection = buildGoalStatusProjection(_goal(), nowMs: 15000)!;
      expect(projection.title, '完整状态区');
      expect(projection.objective, '完成输入区改造');
      expect(projection.elapsedSeconds, 18);
      expect(projection.iterations, hasLength(3));
      expect(projection.iterations.first.iteration, 1);
      expect(projection.iterations.first.completed, isTrue);
      expect(projection.iterations.first.totalCount, 1);
      expect(projection.iterations[1].title, '继续做 UI');
      expect(projection.iterations[1].completedCount, 0);
      expect(projection.iterations[1].totalCount, 2);
      expect(projection.iterations.last.iteration, 3);
    });

    test('暂停只显示基础耗时；空目标不显示', () {
      final goal = _goal()
        ..['status'] = 'paused'
        ..['summaryTitle'] = null;
      expect(goalElapsedSeconds(goal, 999999), 12);
      expect(buildGoalStatusProjection({'objective': '  '}), isNull);
      expect(buildGoalStatusProjection(null), isNull);
    });
  });

  group('Todo 投影', () {
    test('保留权威顺序，完成数与总数不从 timeline 猜', () {
      final projection = buildTodoStatusProjection({
        'items': [
          {'id': '2', 'content': '第二步', 'status': 'inProgress'},
          {'id': '1', 'content': '第一步', 'status': 'completed'},
          {'id': '3', 'content': '第三步', 'status': 'pending'},
        ],
      })!;
      expect(projection.items.map((e) => e.id), ['2', '1', '3']);
      expect(projection.completedCount, 1);
      expect(projection.totalCount, 3);
      expect(projection.phase, TodoPhase.running);
      expect(buildTodoStatusProjection({'items': const []}), isNull);
    });
  });

  group('Activity 投影', () {
    test('运行三族分组且 workflow 子代理不重复；完成与失败独立计数', () {
      final state = ConversationState()..snapshot = _activitySnapshot();
      final projection = buildActivityStatusProjection(state);
      expect(projection.isVisible, isTrue);
      expect(projection.label, ActivityLabel.running);
      expect(projection.runningCount, 3);
      expect(
        projection.runningItems.map((e) => e.id),
        ['b1', 'child-a', 'run-1'],
      );
      expect(projection.runningItems[2].toolCallId, 'tool-1');
      expect(projection.completedCount, 3);
      expect(projection.failedCount, 1);
      expect(projection.finishedCount, 4);
      expect(projection.endedItems.map((e) => e.id), contains('old-bash'));
      expect(projection.endedItems.map((e) => e.id), contains('run-3'));
      expect(projection.hasHistoryEntry, isFalse);
    });

    test('summary 控制详情，avatar 控制计数；历史目录仍保留', () {
      final snapshot = _activitySnapshot()
        ..['activitySummaryDismissed'] = {
          'at': 6000,
          'workIds': ['old-bash'],
          'subagentIds': ['child-old'],
          'workflowRunIds': ['run-2'],
        }
        ..['activityAvatarDismissed'] = {
          'at': 6000,
          'workIds': ['old-bash'],
          'subagentIds': ['child-old'],
          'workflowRunIds': ['run-2'],
        };
      final state = ConversationState()..snapshot = snapshot;
      final projection = buildActivityStatusProjection(state);
      expect(projection.endedItems.map((e) => e.id), isNot(contains('old-bash')));
      expect(projection.endedItems.map((e) => e.id), isNot(contains('run-2')));
      expect(projection.endedItems.map((e) => e.id), isNot(contains('child-old')));
      expect(projection.completedCount, 0);
      expect(projection.failedCount, 1);
      expect(projection.hasHistoryEntry, isTrue);
      expect(projection.showSubagentDirectory, isTrue);
      expect(projection.showWorkflowDirectory, isTrue);
    });

    test('summary 与 avatar 是不同边界，不能互换', () {
      final snapshot = _activitySnapshot()
        ..['activitySummaryDismissed'] = {
          'at': 6000,
          'workIds': const [],
          'subagentIds': ['child-old'],
          'workflowRunIds': const [],
        }
        ..['activityAvatarDismissed'] = {
          'at': 6000,
          'workIds': ['old-bash'],
          'subagentIds': const [],
          'workflowRunIds': const [],
        };
      final projection = buildActivityStatusProjection(
        ConversationState()..snapshot = snapshot,
      );
      expect(projection.endedItems.map((e) => e.id), isNot(contains('child-old')));
      expect(projection.endedItems.map((e) => e.id), contains('run-2'));
      // 官方 endedWorks 走 avatar 边界；old-bash 的详情和计数都被排除。
      expect(projection.endedItems.map((e) => e.id), isNot(contains('old-bash')));
      expect(projection.completedCount, 2);
    });

    test('显式 completedActivityCount 与 null 语义不混淆', () {
      final snapshot = _activitySnapshot()
        ..['completedActivityCount'] = 7
        ..['activityAvatarDismissed'] = {
          'at': 6000,
          'workIds': ['old-bash'],
          'subagentIds': ['child-old'],
          'workflowRunIds': ['run-2', 'run-3'],
        };
      expect(
        buildActivityStatusProjection(
          ConversationState()..snapshot = snapshot,
        ).completedCount,
        7,
      );
      snapshot['completedActivityCount'] = null;
      final unknown = buildActivityStatusProjection(
        ConversationState()..snapshot = snapshot,
      );
      expect(unknown.completedCount, isNull);
      expect(unknown.finishedCount, isNull);
      expect(unknown.failedCount, 0);
    });

    test('空快照与旧桌面缺字段不伪造活动', () {
      final projection = buildActivityStatusProjection(ConversationState());
      expect(projection.isVisible, isFalse);
      expect(projection.runningItems, isEmpty);
      expect(projection.endedItems, isEmpty);
      expect(projection.completedCount, 0);
      expect(projection.hasHistoryEntry, isFalse);
    });

    test('Todo 无 inProgress 的部分完成只能 pending', () {
      final projection = buildTodoStatusProjection({
        'items': [
          {'id': 'a', 'content': '已完成', 'status': 'completed'},
          {'id': 'b', 'content': '待办', 'status': 'pending'},
        ],
      })!;
      expect(projection.phase, TodoPhase.pending);
    });

    test('新 Goal 的空首轮占位不进入可见迭代', () {
      final projection = buildGoalStatusProjection({
        'objective': '新目标',
        'status': 'active',
        'iteration': 0,
        'iterations': const [],
        'verifications': const [],
      })!;
      expect(projection.iterations, hasLength(1));
      expect(projection.iterations.single.visible, isFalse);
    });

    test('verificationOutcome 非 String 只忽略该字段，不崩整页', () {
      final projection = buildGoalStatusProjection({
        'objective': '新目标',
        'status': 'active',
        'iteration': 1,
        'iterations': const [],
        'verifications': [
          {'iteration': 1, 'outcome': 1},
        ],
      })!;
      expect(
        projection.iterations
            .singleWhere((iteration) => iteration.iteration == 1)
            .verificationOutcome,
        isNull,
      );
    });

    test('journal 不在快照中的 workflow 历史仍显示目录', () {
      final projection = buildActivityStatusProjection(
        ConversationState()
          ..snapshot = {
            'workflowRuns': const {'runs': []},
            'activitySummaryDismissed': {
              'at': 1,
              'workIds': const [],
              'subagentIds': const [],
              'workflowRunIds': ['old-run'],
            },
          },
      );
      expect(projection.showWorkflowDirectory, isTrue);
      expect(projection.hasHistoryEntry, isTrue);
      expect(projection.isVisible, isTrue);
      expect(projection.label, ActivityLabel.history);
    });

    test('workflow 目录显式总数门控：0 关闭、正数开放', () {
      final state = ConversationState()
        ..snapshot = {
          'workflowRuns': const {'runs': []},
          'activitySummaryDismissed': {
            'at': 1,
            'workIds': const [],
            'subagentIds': const [],
            'workflowRunIds': ['old-run'],
          },
        };
      expect(
        buildActivityStatusProjection(state, endedWorkflowRunCount: 0)
            .showWorkflowDirectory,
        isFalse,
      );
      expect(
        buildActivityStatusProjection(state, endedWorkflowRunCount: 3)
            .showWorkflowDirectory,
        isTrue,
      );
    });

    test('summary 全排除、avatar 为空时计数不丢', () {
      final snapshot = _activitySnapshot()
        ..['activitySummaryDismissed'] = {
          'at': 6000,
          'workIds': ['old-bash'],
          'subagentIds': ['child-old'],
          'workflowRunIds': ['run-2'],
        };
      final projection = buildActivityStatusProjection(
        ConversationState()..snapshot = snapshot,
      );
      expect(projection.completedCount, 3);
      expect(projection.failedCount, 1);
    });

    test('null 不抹掉已观察成功；重跑越过 avatar.at 重新计入', () {
      final snapshot = _activitySnapshot()
        ..['completedActivityCount'] = null
        ..['activityAvatarDismissed'] = {
          'at': 4000,
          'workIds': const [],
          'subagentIds': const [],
          'workflowRunIds': const [],
        };
      final projection = buildActivityStatusProjection(
        ConversationState()..snapshot = snapshot,
      );
      expect(projection.completedCount, isNull);
      expect(projection.hasCompletedResult, isTrue);
      expect(projection.finishedCount, isNull);

      snapshot['activityAvatarDismissed'] = {
        'at': 6000,
        'workIds': const [],
        'subagentIds': ['child-old'],
        'workflowRunIds': const [],
      };
      snapshot.remove('completedActivityCount');
      final excluded = buildActivityStatusProjection(
        ConversationState()..snapshot = snapshot,
      );
      expect(excluded.completedCount, 2);
      // avatar 只收计数边界；详情是否隐藏由 summary 决定，不能混断言。
      expect(excluded.endedItems.map((e) => e.id), contains('child-old'));

      snapshot['activityAvatarDismissed']['at'] = 4500;
      final rerun = buildActivityStatusProjection(
        ConversationState()..snapshot = snapshot,
      );
      expect(rerun.completedCount, 3);
      expect(rerun.endedItems.map((e) => e.id), contains('child-old'));
    });

    test('旧 CLI workflow 降级保留运行与取消；ended 子代理也排除 workflow 子会话', () {
      final snapshot = _activitySnapshot();
      snapshot['workflowRuns'] = const {'runs': []};
      final fallback = buildActivityStatusProjection(
        ConversationState()..snapshot = snapshot,
      );
      expect(
        fallback.runningItems.map((e) => e.id),
        contains('run-1'),
      );
      expect(
        fallback.runningItems.singleWhere((e) => e.id == 'run-1').cancellable,
        isTrue,
      );

      snapshot['workflowRuns'] = {
        'runs': [
          {'runId': 'run-1', 'status': 'completed', 'actors': [
            {'sessionId': 'child-workflow'},
          ]},
        ],
      };
      final completedRun = buildActivityStatusProjection(
        ConversationState()..snapshot = snapshot,
      );
      expect(completedRun.runningItems.map((e) => e.id), contains('run-1'));

      final ended = snapshot['subagents'] as Map<String, dynamic>;
      (ended['ended'] as List).add({
        'childSessionId': 'child-workflow',
        'title': '工作流子代理',
        'subagentType': 'worker',
        'status': 'success',
        'endedAt': 5000,
      });
      final excluded = buildActivityStatusProjection(
        ConversationState()..snapshot = snapshot,
      );
      expect(
        excluded.endedItems.map((e) => e.id),
        isNot(contains('child-workflow')),
      );
    });
  });
}
