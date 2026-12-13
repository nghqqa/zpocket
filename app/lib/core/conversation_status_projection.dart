// 输入侧状态区的唯一数据投影（官方 ConversationStatusPanel 对位）。
// 不读 timeline 猜状态，不伪造协议未提供的计数；所有字段都可空安全读取。
import '../transport/conversation.dart';
import 'payload_guard.dart';

class GoalIterationProjection {
  final int iteration;
  final String? title;
  final List<TodoItemProjection> items;
  final int completedCount;
  final int totalCount;
  final bool completed;
  final bool visible;
  final String? verificationOutcome;

  const GoalIterationProjection({
    required this.iteration,
    required this.title,
    required this.items,
    required this.completedCount,
    required this.totalCount,
    required this.completed,
    required this.visible,
    required this.verificationOutcome,
  });
}

class GoalStatusProjection {
  final String title;
  final String objective;
  final String status;
  final int iteration;
  final int elapsedSeconds;
  final bool isLive;
  final List<GoalIterationProjection> iterations;

  const GoalStatusProjection({
    required this.title,
    required this.objective,
    required this.status,
    required this.iteration,
    required this.elapsedSeconds,
    required this.isLive,
    required this.iterations,
  });

  bool get isVerified => status == 'verified';
}

class TodoItemProjection {
  final String id;
  final String content;
  final String status;

  const TodoItemProjection({
    required this.id,
    required this.content,
    required this.status,
  });
}

enum TodoPhase { running, completed, pending }

class TodoStatusProjection {
  final List<TodoItemProjection> items;
  final int completedCount;
  final int totalCount;
  final TodoPhase phase;

  const TodoStatusProjection({
    required this.items,
    required this.completedCount,
    required this.totalCount,
    required this.phase,
  });
}

enum ActivityItemKind { bash, workflow, subagent }

enum ActivityResult { running, completed, stopped, failed }

enum ActivityLabel { running, finished, history }

class ActivityItemProjection {
  final String id;
  final ActivityItemKind kind;
  final String title;
  final String? summary;
  final String status;
  final ActivityResult result;
  final int? startedAt;
  final int? endedAt;
  final bool cancellable;
  final bool parked;
  final String? workId;
  final String? runId;
  final String? toolCallId;
  final String? childSessionId;
  final String? taskId;
  final String? executionId;

  const ActivityItemProjection({
    required this.id,
    required this.kind,
    required this.title,
    required this.status,
    required this.result,
    this.summary,
    this.startedAt,
    this.endedAt,
    this.cancellable = false,
    this.parked = false,
    this.workId,
    this.runId,
    this.toolCallId,
    this.childSessionId,
    this.taskId,
    this.executionId,
  });
}

class ActivityStatusProjection {
  final List<ActivityItemProjection> runningItems;
  final List<ActivityItemProjection> endedItems;
  final int? completedCount;
  final int failedCount;
  final int stoppedCount;
  final bool hasCompletedResult;
  final bool hasFinishedResult;
  final bool hasHistoryEntry;
  final bool showSubagentDirectory;
  final bool showWorkflowDirectory;

  const ActivityStatusProjection({
    required this.runningItems,
    required this.endedItems,
    required this.completedCount,
    required this.failedCount,
    required this.stoppedCount,
    required this.hasCompletedResult,
    required this.hasFinishedResult,
    required this.hasHistoryEntry,
    required this.showSubagentDirectory,
    required this.showWorkflowDirectory,
  });

  int get runningCount => runningItems.length;

  int? get finishedCount =>
      completedCount == null ? null : completedCount! + failedCount;

  int? get primaryCount =>
      runningItems.isNotEmpty
          ? runningCount
          : (hasFinishedResult ? finishedCount : null);

  ActivityLabel get label {
    if (runningItems.isNotEmpty) return ActivityLabel.running;
    if (hasFinishedResult || endedItems.isNotEmpty) {
      return ActivityLabel.finished;
    }
    return ActivityLabel.history;
  }

  ActivityResult get result {
    if (failedCount > 0) return ActivityResult.failed;
    if (!hasCompletedResult && stoppedCount > 0) {
      return ActivityResult.stopped;
    }
    return ActivityResult.completed;
  }

  bool get isVisible =>
      runningItems.isNotEmpty ||
      endedItems.isNotEmpty ||
      hasFinishedResult ||
      hasHistoryEntry;
}

class _DismissBoundary {
  final int at;
  final Set<String> workIds;
  final Set<String> subagentIds;
  final Set<String> workflowRunIds;

  const _DismissBoundary({
    required this.at,
    required this.workIds,
    required this.subagentIds,
    required this.workflowRunIds,
  });

  factory _DismissBoundary.read(dynamic raw) {
    final map = mapOf(raw);
    Set<String> ids(dynamic value) => {
      for (final id in listOf(value) ?? const []) '$id',
    };
    return _DismissBoundary(
      at: intOrZero(map?['at']),
      workIds: ids(map?['workIds']),
      subagentIds: ids(map?['subagentIds']),
      workflowRunIds: ids(map?['workflowRunIds']),
    );
  }
}

String _text(dynamic value) => '${value ?? ''}'.trim();

String? _stringOrNull(dynamic value) => value is String ? value : null;

int _goalElapsedSeconds(Map<String, dynamic> goal, int nowMs) {
  final base = intOrZero(goal['timeUsedSeconds']);
  final status = _text(goal['status']);
  final running =
      status == 'active' || status == 'verifying' || status == 'notSatisfied';
  final startedAt = intOf(goal['activeRunStartedAtMs']);
  if (!running || startedAt == null) return base;
  return base + ((nowMs - startedAt) ~/ 1000).clamp(0, 1 << 62);
}

int goalElapsedSeconds(Map<String, dynamic> goal, int nowMs) =>
    _goalElapsedSeconds(goal, nowMs);

List<TodoItemProjection> _todoItems(dynamic raw) => [
  for (final entry in listOf(raw) ?? const [])
    if (mapOf(entry) case final item?)
      TodoItemProjection(
        id: _text(item['id']),
        content: _text(item['content']),
        status: _text(item['status']),
      ),
];

GoalStatusProjection? buildGoalStatusProjection(
  Map<String, dynamic>? goal, {
  int? nowMs,
}) {
  if (goal == null) return null;
  final objective = _text(goal['objective']);
  if (objective.isEmpty) return null;
  final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
  final title = _text(goal['summaryTitle']).isNotEmpty
      ? _text(goal['summaryTitle'])
      : objective;
  final currentIteration = intOrZero(goal['iteration']);
  final todoByIteration = <int, List<TodoItemProjection>>{};
  for (final entry in listOf(goal['iterations']) ?? const []) {
    final iteration = mapOf(entry);
    if (iteration == null) continue;
    todoByIteration[intOrZero(iteration['iteration'])] = _todoItems(
      iteration['items'],
    );
  }
  final verifications = <int, Map<String, dynamic>>{};
  for (final entry in listOf(goal['verifications']) ?? const []) {
    final verification = mapOf(entry);
    if (verification == null) continue;
    verifications[intOrZero(verification['iteration'])] = verification;
  }
  final latestVerification = verifications[currentIteration];
  final status = _text(goal['status']);
  final continuationOpen =
      status == 'active' ||
      status == 'notSatisfied' ||
      (status == 'paused' &&
          latestVerification?['outcome'] == 'notSatisfied');
  final statusIteration = continuationOpen
      ? currentIteration + 1
      : (currentIteration < 1 ? 1 : currentIteration);
  final maxTodoIteration = todoByIteration.keys.fold<int>(
    0,
    (a, b) => a > b ? a : b,
  );
  final maxVerificationIteration = verifications.keys.fold<int>(
    0,
    (a, b) => a > b ? a : b,
  );
  final requiredCount = [
    1,
    statusIteration,
    maxTodoIteration,
    maxVerificationIteration,
  ].reduce((a, b) => a > b ? a : b);
  final rows = <GoalIterationProjection>[];
  for (var iteration = 1; iteration <= requiredCount; iteration++) {
    final items = todoByIteration[iteration] ?? const <TodoItemProjection>[];
    final completedCount = items
        .where((item) => item.status == 'completed')
        .length;
    final previous = verifications[iteration - 1];
    final nextAction = _text(previous?['nextAction']);
    rows.add(
      GoalIterationProjection(
        iteration: iteration,
        title: iteration == 1
            ? title
            : (nextAction.isEmpty ||
                      nextAction ==
                          'Continue verifying and completing the goal.'
                  ? null
                  : nextAction),
        items: items,
        completedCount: completedCount,
        totalCount: items.length,
        completed: items.isNotEmpty && completedCount >= items.length,
        visible:
            iteration > 1 ||
            items.isNotEmpty ||
            verifications.containsKey(iteration) ||
            todoByIteration.containsKey(iteration),
        verificationOutcome: _stringOrNull(
          verifications[iteration]?['outcome'],
        ),
      ),
    );
  }
  rows.sort((a, b) {
    if (a.completed != b.completed) return a.completed ? -1 : 1;
    return a.iteration.compareTo(b.iteration);
  });
  return GoalStatusProjection(
    title: title,
    objective: objective,
    status: status,
    iteration: currentIteration,
    elapsedSeconds: _goalElapsedSeconds(goal, now),
    isLive:
        (status == 'active' ||
            status == 'verifying' ||
            status == 'notSatisfied') &&
        intOf(goal['activeRunStartedAtMs']) != null,
    iterations: rows,
  );
}

TodoStatusProjection? buildTodoStatusProjection(Map<String, dynamic>? plan) {
  if (plan == null) return null;
  final items = _todoItems(plan['items']);
  if (items.isEmpty) return null;
  final completed = items.where((item) => item.status == 'completed').length;
  final hasInProgress = items.any((item) => item.status == 'inProgress');
  final phase = completed == items.length
      ? TodoPhase.completed
      : hasInProgress
      ? TodoPhase.running
      : TodoPhase.pending;
  return TodoStatusProjection(
    items: items,
    completedCount: completed,
    totalCount: items.length,
    phase: phase,
  );
}

ActivityItemProjection _bash(
  Map<String, dynamic> work, {
  required bool running,
}) {
  final status = _text(work['status']);
  return ActivityItemProjection(
    id: _text(work['workId']),
    kind: ActivityItemKind.bash,
    title: _text(work['title']),
    summary: _text(work['resultSummary']).isEmpty
        ? null
        : _text(work['resultSummary']),
    status: status,
    result: running
        ? ActivityResult.running
        : status == 'failed'
        ? ActivityResult.failed
        : status == 'cancelled'
        ? ActivityResult.stopped
        : ActivityResult.completed,
    startedAt: intOf(work['startedAt']),
    endedAt: intOf(work['endedAt']),
    cancellable: running && work['cancellable'] != false,
    parked: work['parked'] == true,
    workId: _text(work['workId']),
    childSessionId: _text(work['childSessionId']).isEmpty
        ? null
        : _text(work['childSessionId']),
  );
}

ActivityItemProjection _workflow(
  Map<String, dynamic> run,
  Map<String, dynamic>? work, {
  required bool running,
}) {
  final runId = _text(run['runId']);
  final status = _text(run['status']);
  final workStatus = _text(work?['status']);
  final workIsRunning = workStatus == 'running';
  return ActivityItemProjection(
    id: runId,
    kind: ActivityItemKind.workflow,
    title: _text(work?['title']).isNotEmpty
        ? _text(work!['title'])
        : runId,
    summary: _text(run['error']).isNotEmpty
        ? _text(run['error'])
        : _text(run['resultPreview']).isNotEmpty
        ? _text(run['resultPreview'])
        : null,
    status: status,
    result: running
        ? ActivityResult.running
        : status == 'errored'
        ? ActivityResult.failed
        : status == 'stopped'
        ? ActivityResult.stopped
        : ActivityResult.completed,
    startedAt: intOf(work?['startedAt']),
    endedAt: intOf(work?['endedAt']),
    cancellable: running && workIsRunning && work?['cancellable'] != false,
    workId: running && workIsRunning ? runId : null,
    runId: runId,
    toolCallId: _text(run['toolCallId']).isEmpty
        ? null
        : _text(run['toolCallId']),
  );
}

ActivityItemProjection _subagent(
  Map<String, dynamic> agent, {
  required bool running,
}) {
  final status = _text(agent['status']);
  final id = _text(agent['childSessionId']);
  final stop = mapOf(agent['stopControl']);
  return ActivityItemProjection(
    id: id,
    kind: ActivityItemKind.subagent,
    title: _text(agent['title']),
    summary: _text(agent['summary']).isEmpty ? null : _text(agent['summary']),
    status: status,
    result: running
        ? ActivityResult.running
        : status == 'failed'
        ? ActivityResult.failed
        : status == 'cancelled'
        ? ActivityResult.stopped
        : ActivityResult.completed,
    startedAt: intOf(agent['startedAt']),
    endedAt: intOf(agent['endedAt']),
    cancellable:
        running &&
        _text(stop?['taskId']).isNotEmpty &&
        _text(stop?['executionId']).isNotEmpty,
    parked: agent['parked'] == true,
    childSessionId: id,
    taskId: _text(stop?['taskId']).isEmpty ? null : _text(stop!['taskId']),
    executionId: _text(stop?['executionId']).isEmpty
        ? null
        : _text(stop!['executionId']),
  );
}

String _activitySortKey(ActivityItemProjection item) {
  final prefix = switch (item.kind) {
    ActivityItemKind.bash => 'bash',
    ActivityItemKind.workflow => 'workflow',
    ActivityItemKind.subagent => 'agent',
  };
  return '$prefix:${item.id}';
}

ActivityStatusProjection buildActivityStatusProjection(
  ConversationState state, {
  int? endedWorkflowRunCount,
}) {
  final snapshot = state.snapshot;
  final works = state.backgroundWorks;
  final runs = state.workflowRunsList;
  final summary = _DismissBoundary.read(snapshot?['activitySummaryDismissed']);
  final avatar = _DismissBoundary.read(snapshot?['activityAvatarDismissed']);
  final workflowWorkById = <String, Map<String, dynamic>>{
    for (final work in works)
      if (_text(work['kind']) == 'workflow') _text(work['workId']): work,
  };
  final workflowChildren = <String>{
    for (final run in runs)
      for (final actor in listOf(run['actors']) ?? const [])
        if (mapOf(actor) case final value?)
          if (_text(value['sessionId']).isNotEmpty) _text(value['sessionId']),
  };
  final runningSubagents = [
    for (final agent in state.subagentsRunningList)
      if (!workflowChildren.contains(_text(agent['childSessionId']))) agent,
  ];
  final endedSubagents = state.subagentsEndedList;

  final runningItems = <ActivityItemProjection>[
    for (final work in works)
      if (_text(work['kind']) == 'bash' && _text(work['status']) == 'running')
        _bash(work, running: true),
    for (final run in runs)
      if (_text(run['status']) == 'pending' ||
          _text(run['status']) == 'running')
        _workflow(run, workflowWorkById[_text(run['runId'])], running: true),
    // 老桌面没有 workflowRuns 时，running work 仍要保住题名与取消入口。
    for (final work in works)
      if (_text(work['kind']) == 'workflow' &&
          _text(work['status']) == 'running' &&
          !runs.any(
            (run) =>
                _text(run['runId']) == _text(work['workId']) &&
                (_text(run['status']) == 'pending' ||
                    _text(run['status']) == 'running'),
          ))
        _workflow(
          {'runId': work['workId'], 'status': 'running'},
          work,
          running: true,
        ),
    for (final agent in runningSubagents) _subagent(agent, running: true),
  ];
  runningItems.sort((a, b) {
    final byTime = (a.startedAt ?? 1 << 62).compareTo(b.startedAt ?? 1 << 62);
    return byTime != 0 ? byTime : _activitySortKey(a).compareTo(_activitySortKey(b));
  });

  final endedWorks = [
    for (final work in works)
      if (_text(work['kind']) == 'bash' &&
          _text(work['status']) != 'running' &&
          !avatar.workIds.contains(_text(work['workId'])))
        _bash(work, running: false),
  ];
  final endedRuns = [
    for (final run in runs)
      if (_text(run['status']) != 'pending' &&
          _text(run['status']) != 'running' &&
          !summary.workflowRunIds.contains(_text(run['runId'])))
        _workflow(run, workflowWorkById[_text(run['runId'])], running: false),
  ];
  final endedAgents = [
    for (final agent in endedSubagents)
      if (!workflowChildren.contains(_text(agent['childSessionId'])) &&
          (!summary.subagentIds.contains(_text(agent['childSessionId'])) ||
              intOrZero(agent['endedAt']) > summary.at))
        _subagent(agent, running: false),
  ];
  final endedItems = <ActivityItemProjection>[
    ...endedWorks,
    ...endedRuns,
    ...endedAgents,
  ];

  final countedAgents = [
    for (final agent in endedSubagents)
      if (!workflowChildren.contains(_text(agent['childSessionId'])) &&
          (!avatar.subagentIds.contains(_text(agent['childSessionId'])) ||
              intOrZero(agent['endedAt']) > avatar.at))
        agent,
  ];
  final countedRuns = [
    for (final run in runs)
      if (!avatar.workflowRunIds.contains(_text(run['runId']))) run,
  ];
  final countedWorks = [
    for (final work in works)
      if (_text(work['kind']) == 'bash' &&
          !avatar.workIds.contains(_text(work['workId'])))
        work,
  ];
  final failedCount =
      countedAgents.where((a) => _text(a['status']) == 'failed').length +
      countedRuns.where((r) => _text(r['status']) == 'errored').length +
      countedWorks.where((w) => _text(w['status']) == 'failed').length;
  final completedBashCount = countedWorks
      .where((w) => _text(w['status']) == 'resultPending')
      .length;
  final previewCompletedCount =
      countedRuns.where((r) => _text(r['status']) == 'completed').length +
      countedAgents.where((a) => _text(a['status']) == 'success').length;
  final rawCompleted = snapshot?['completedActivityCount'];
  final completedCount =
      snapshot?.containsKey('completedActivityCount') == true &&
          rawCompleted == null
      ? null
      : completedBashCount + (intOf(rawCompleted) ?? previewCompletedCount);
  final hasCompletedResult =
      (completedCount ?? 0) > 0 ||
      completedBashCount + previewCompletedCount > 0;
  final hasFinishedResult = hasCompletedResult || failedCount > 0;
  final stoppedCount = endedItems
      .where((item) => item.result == ActivityResult.stopped)
      .length;
  final showSubagentDirectory =
      summary.subagentIds.isNotEmpty && state.endedSubagentTotal > 0;
  // workflowRunIds 本身是服务端写下的历史事实；journal 总数缺席时不得因
  // 快照只保留最近几条 run 而隐藏目录。权威总数在场时再按 >0 门控。
  final showWorkflowDirectory =
      summary.workflowRunIds.isNotEmpty && (endedWorkflowRunCount ?? 1) > 0;

  return ActivityStatusProjection(
    runningItems: runningItems,
    endedItems: endedItems,
    completedCount: completedCount,
    failedCount: failedCount,
    stoppedCount: stoppedCount,
    hasCompletedResult: hasCompletedResult,
    hasFinishedResult: hasFinishedResult,
    hasHistoryEntry: showSubagentDirectory || showWorkflowDirectory,
    showSubagentDirectory: showSubagentDirectory,
    showWorkflowDirectory: showWorkflowDirectory,
  );
}
