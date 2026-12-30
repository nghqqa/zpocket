import 'dart:async';

import 'package:flutter/material.dart' hide Text;

import '../core/conversation_status_projection.dart';
import '../core/l10n.dart';
import '../core/localized_text.dart';
import '../core/theme.dart';
import '../transport/conversation.dart';
import 'conversation_composer.dart';
import 'goal_panel.dart';

int? activityElapsedSeconds(
  int? startedAt,
  int? endedAt, {
  int? nowMs,
}) {
  if (startedAt == null || startedAt <= 0) return null;
  final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
  final end = endedAt ?? now;
  if (end < startedAt) return null;
  final seconds = (end - startedAt) ~/ 1000;
  // 秒级时间戳、未来时间和异常旧值不得显示成几十万小时。
  if (seconds < 0 || seconds > 365 * 24 * 3600) return null;
  return seconds;
}

String formatStatusDuration(int seconds, {bool english = false}) {
  final safe = seconds < 0 ? 0 : seconds;
  final hours = safe ~/ 3600;
  final minutes = (safe % 3600) ~/ 60;
  final rest = safe % 60;
  final parts = <String>[
    if (hours > 0) english ? '${hours}h' : '$hours 小时',
    if (minutes > 0) english ? '${minutes}m' : '$minutes 分钟',
    if (rest > 0 || (hours == 0 && minutes == 0))
      english ? '${rest}s' : '$rest 秒',
  ];
  return parts.join(english ? ' ' : ' ');
}

String _goalStatusText(String status) => switch (status) {
  'paused' => tr('已暂停'),
  'verifying' => tr('验证中'),
  'notSatisfied' => tr('未达成'),
  'failed' => tr('失败'),
  'completed' || 'verified' => tr('已完成'),
  _ => '',
};

/// Goal 摘要保留标题；active 每秒只驱动自己的读数，不重建整条状态区。
class GoalStatusCapsule extends StatefulWidget {
  final GoalStatusProjection projection;
  final VoidCallback onTap;

  const GoalStatusCapsule({
    super.key,
    required this.projection,
    required this.onTap,
  });

  @override
  State<GoalStatusCapsule> createState() => _GoalStatusCapsuleState();
}

class _GoalStatusCapsuleState extends State<GoalStatusCapsule> {
  Timer? _timer;
  late int _elapsed;

  @override
  void initState() {
    super.initState();
    _elapsed = widget.projection.elapsedSeconds;
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant GoalStatusCapsule oldWidget) {
    super.didUpdateWidget(oldWidget);
    _elapsed = widget.projection.elapsedSeconds;
    _syncTimer();
  }

  void _syncTimer() {
    _timer?.cancel();
    if (!widget.projection.isLive || widget.projection.status != 'active') {
      return;
    }
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _elapsed++);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final projection = widget.projection;
    final verified = projection.isVerified;
    final secondary = projection.isVerified
        ? null
        : projection.status == 'active'
        ? formatStatusDuration(
            _elapsed,
            english: L10n.resolvedLocale == 'en-US',
          )
        : _goalStatusText(projection.status);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 220),
      child: ToolbarPill(
        key: const ValueKey('goal-capsule'),
        icon: verified ? Icons.check_circle_outline : Icons.flag_outlined,
        iconColor: verified
            ? context.colors.success
            : context.colors.foregroundSubtle,
        label: projection.title,
        translate: false,
        subLabel: (secondary == null || secondary.isEmpty) ? null : secondary,
        outlined: true,
        onTap: widget.onTap,
      ),
    );
  }
}

class TodoStatusCapsule extends StatelessWidget {
  final TodoStatusProjection projection;
  final VoidCallback onTap;

  const TodoStatusCapsule({
    super.key,
    required this.projection,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    final label = switch (projection.phase) {
      TodoPhase.completed => tr('已完成'),
      TodoPhase.pending => tr('待办'),
      TodoPhase.running => tr('进行中'),
    };
    return ToolbarPill(
      key: const ValueKey('todo-capsule'),
      icon: projection.phase == TodoPhase.completed
          ? Icons.check_circle_outline
          : Icons.checklist,
      iconColor: projection.phase == TodoPhase.completed
          ? context.colors.success
          : context.colors.foregroundSubtle,
      label: compact ? '' : label,
      subLabel: '${projection.completedCount}/${projection.totalCount}',
      outlined: true,
      onTap: onTap,
    );
  }
}

class ActivityStatusCapsule extends StatelessWidget {
  final ActivityStatusProjection projection;
  final VoidCallback onTap;

  const ActivityStatusCapsule({
    super.key,
    required this.projection,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final label = switch (projection.label) {
      ActivityLabel.running => tr('活跃中'),
      ActivityLabel.finished => tr('已结束'),
      ActivityLabel.history => tr('活动历史'),
    };
    final count = projection.primaryCount;
    return ToolbarPill(
      key: const ValueKey('activity-capsule'),
      icon: Icons.monitor_outlined,
      iconColor: projection.result == ActivityResult.failed
          ? context.colors.destructive
          : context.colors.foregroundSubtle,
      label: label,
      subLabel: count == null ? null : '$count',
      outlined: true,
      onTap: onTap,
      trailing: projection.failedCount > 0
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline,
                  size: 13,
                  color: context.colors.destructive,
                ),
                const SizedBox(width: 2),
                Text(
                  '${projection.failedCount}',
                  translate: false,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: AppType.uiXs,
                    color: context.colors.destructive,
                  ),
                ),
              ],
            )
          : null,
    );
  }
}

class PlanItemRow extends StatelessWidget {
  final TodoItemProjection item;

  const PlanItemRow({super.key, required this.item});

  @override
  Widget build(BuildContext context) {
    final completed = item.status == 'completed';
    final current = item.status == 'inProgress';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            completed
                ? Icons.check_circle
                : current
                ? Icons.arrow_forward
                : Icons.radio_button_unchecked,
            size: 15,
            color: completed
                ? context.colors.success
                : current
                ? context.colors.running
                : context.colors.foregroundSubtlest,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              item.content,
              translate: false,
              style: TextStyle(
                fontSize: AppType.uiCaption,
                height: 1.4,
                color: completed
                    ? context.colors.foregroundSubtlest
                    : context.colors.foreground,
                decoration: completed ? TextDecoration.lineThrough : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 待办完成进度条（桌面端 4.2.3「待办任务显示完成进度」的手机版）。细条
/// 与工具行进度条同款样式：进行中用品牌色，全部完成换成成功色；总数为 0
/// 时不占位（空清单不出零刻度的空条）。
class TodoProgressBar extends StatelessWidget {
  final int completed;
  final int total;

  const TodoProgressBar({super.key, required this.completed, required this.total});

  double get progress =>
      total <= 0 ? 0 : (completed / total).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    if (total <= 0) return const SizedBox.shrink();
    final done = completed >= total;
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: SizedBox(
        height: 3,
        child: LinearProgressIndicator(
          value: progress,
          minHeight: 3,
          color: done ? context.colors.success : context.colors.brandAccent,
          backgroundColor: context.colors.foregroundSubtlest.withValues(
            alpha: AppAlpha.faint,
          ),
        ),
      ),
    );
  }
}

class PlanItemsList extends StatefulWidget {
  final List<TodoItemProjection> items;
  final bool shrinkWrap;
  final bool autoScrollToCurrent;

  const PlanItemsList({
    super.key,
    required this.items,
    this.shrinkWrap = false,
    this.autoScrollToCurrent = false,
  });

  @override
  State<PlanItemsList> createState() => _PlanItemsListState();
}

class _PlanItemsListState extends State<PlanItemsList> {
  final _controller = ScrollController();
  final _currentKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _scrollToCurrent();
  }

  @override
  void didUpdateWidget(covariant PlanItemsList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldCurrent = oldWidget.items
        .where((item) => item.status == 'inProgress')
        .map((item) => item.id)
        .firstOrNull;
    final newCurrent = widget.items
        .where((item) => item.status == 'inProgress')
        .map((item) => item.id)
        .firstOrNull;
    if (oldCurrent != newCurrent) _scrollToCurrent();
  }

  void _scrollToCurrent() {
    if (!widget.autoScrollToCurrent) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final currentContext = _currentKey.currentContext;
      if (currentContext != null) {
        Scrollable.ensureVisible(
          currentContext,
          alignment: 0.35,
          duration: const Duration(milliseconds: 180),
        );
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentIndex = widget.items.indexWhere(
      (item) => item.status == 'inProgress',
    );
    return SingleChildScrollView(
      key: const ValueKey('plan-items-list'),
      controller: _controller,
      physics: widget.shrinkWrap
          ? const NeverScrollableScrollPhysics()
          : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var index = 0; index < widget.items.length; index++)
            if (index == currentIndex)
              KeyedSubtree(
                key: _currentKey,
                child: PlanItemRow(item: widget.items[index]),
              )
            else
              PlanItemRow(item: widget.items[index]),
        ],
      ),
    );
  }
}

Future<void> showGoalStatusSheet(
  BuildContext context, {
  required ConversationState state,
  required String sessionId,
  bool readOnly = false,
}) {
  FocusManager.instance.primaryFocus?.unfocus();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => SafeArea(
      child: AnimatedBuilder(
        animation: state,
        builder: (_, _) => SingleChildScrollView(
          child: GoalPanel(
            state: state,
            sessionId: sessionId,
            initiallyExpanded: true,
            readOnly: readOnly,
          ),
        ),
      ),
    ),
  );
}

Future<void> showTodoStatusSheet(
  BuildContext context, {
  required ConversationState state,
}) {
  FocusManager.instance.primaryFocus?.unfocus();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => SafeArea(
      child: AnimatedBuilder(
        animation: state,
        builder: (sheetContext, _) {
          final projection = buildTodoStatusProjection(state.plan);
          if (projection == null) {
            return Padding(
              padding: const EdgeInsets.all(24),
              child: Text(tr('当前没有计划')),
            );
          }
          return ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.62,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        tr('计划清单'),
                        style: TextStyle(
                          fontSize: AppType.uiBase,
                          fontWeight: FontWeight.w600,
                          color: sheetContext.colors.foreground,
                        ),
                      ),
                      const Spacer(),
                      // 完成计数 + 进度条（桌面端 4.2.3）：清单开着时随
                      // 快照实时推进。
                      Text(
                        '${projection.completedCount}/${projection.totalCount}',
                        key: const ValueKey('todo-sheet-progress'),
                        style: TextStyle(
                          fontSize: AppType.uiSm,
                          color: sheetContext.colors.foregroundSubtle,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TodoProgressBar(
                    key: const ValueKey('todo-sheet-progress-bar'),
                    completed: projection.completedCount,
                    total: projection.totalCount,
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: PlanItemsList(
                      items: projection.items,
                      autoScrollToCurrent: true,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}

class ActivityStatusSheet extends StatefulWidget {
  final ConversationState state;
  final Future<void> Function(ActivityItemProjection item) onOpenItem;
  final Future<void> Function(ActivityItemProjection item)? onCancelItem;
  final VoidCallback? onOpenSubagentDirectory;
  final VoidCallback? onOpenWorkflowDirectory;
  final bool readOnly;

  const ActivityStatusSheet({
    super.key,
    required this.state,
    required this.onOpenItem,
    required this.onCancelItem,
    this.onOpenSubagentDirectory,
    this.onOpenWorkflowDirectory,
    this.readOnly = false,
  });

  @override
  State<ActivityStatusSheet> createState() => _ActivityStatusSheetState();
}

class _ActivityStatusSheetState extends State<ActivityStatusSheet> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_onState);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && buildActivityStatusProjection(widget.state).runningItems.isNotEmpty) {
        setState(() {});
      }
    });
  }

  @override
  void didUpdateWidget(covariant ActivityStatusSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    oldWidget.state.removeListener(_onState);
    widget.state.addListener(_onState);
  }

  void _onState() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.state.removeListener(_onState);
    super.dispose();
  }

  String _subtitle(ActivityItemProjection item) {
    final status = switch (item.result) {
      ActivityResult.running => item.parked ? tr('停驻') : tr('执行中'),
      ActivityResult.completed => tr('已完成'),
      ActivityResult.stopped => tr('已取消'),
      ActivityResult.failed => tr('失败'),
    };
    final startedAt = item.startedAt;
    final elapsedSeconds = item.result != ActivityResult.running &&
            item.endedAt == null
        ? null
        : activityElapsedSeconds(startedAt, item.endedAt);
    final elapsed = elapsedSeconds == null
        ? ''
        : formatStatusDuration(
            elapsedSeconds,
            english: L10n.resolvedLocale == 'en-US',
          );
    return [
      status,
      if (elapsed.isNotEmpty) elapsed,
      if (item.summary != null && item.summary != item.title) item.summary!,
    ].join(' · ');
  }

  String _activityTitle(ActivityItemProjection item) {
    if (item.kind == ActivityItemKind.workflow &&
        (item.title.isEmpty || item.title == item.id)) {
      return tr('工作流任务');
    }
    return item.title;
  }

  Widget _row(ActivityItemProjection item) {
    final icon = switch (item.kind) {
      ActivityItemKind.bash => Icons.terminal_outlined,
      ActivityItemKind.workflow => Icons.account_tree_outlined,
      ActivityItemKind.subagent => Icons.smart_toy_outlined,
    };
    final color = switch (item.result) {
      ActivityResult.running => context.colors.running,
      ActivityResult.completed => context.colors.success,
      ActivityResult.stopped => context.colors.foregroundSubtlest,
      ActivityResult.failed => context.colors.destructive,
    };
    return ListTile(
      key: ValueKey('activity-item-${item.kind.name}-${item.id}'),
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, size: 20, color: color),
      title: Text(
        _activityTitle(item),
        translate: false,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: AppType.uiCaption),
      ),
      subtitle: Text(
        _subtitle(item),
        translate: false,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: AppType.uiXs,
          color: context.colors.foregroundSubtle,
        ),
      ),
      trailing: item.cancellable &&
          !widget.readOnly &&
          widget.onCancelItem != null
          ? IconButton(
              key: ValueKey('activity-cancel-${item.id}'),
              tooltip: tr('停止'),
              onPressed: () => widget.onCancelItem!(item),
              icon: Icon(
                Icons.stop_circle_outlined,
                color: context.colors.destructive,
              ),
            )
          : null,
      onTap: () {
        Navigator.of(context).pop();
        widget.onOpenItem(item);
      },
    );
  }

  Widget _directoryRow(
    String label,
    ValueKey<String> key,
    VoidCallback? onTap,
  ) {
    if (onTap == null) return const SizedBox.shrink();
    return ListTile(
      key: key,
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.folder_open_outlined, size: 20),
      title: Text(label),
      trailing: const Icon(Icons.chevron_right, size: 18),
      onTap: () {
        Navigator.of(context).pop();
        onTap();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final projection = buildActivityStatusProjection(widget.state);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.68,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text(
              tr('活动详情'),
              style: TextStyle(
                fontSize: AppType.uiBase,
                fontWeight: FontWeight.w600,
                color: context.colors.foreground,
              ),
            ),
            if (projection.runningItems.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                '${tr('运行中')} · ${projection.runningCount}',
                style: TextStyle(
                  fontSize: AppType.uiSm,
                  fontWeight: FontWeight.w600,
                  color: context.colors.running,
                ),
              ),
              for (final item in projection.runningItems) _row(item),
            ],
            if (projection.endedItems.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                tr('已结束'),
                style: TextStyle(
                  fontSize: AppType.uiSm,
                  fontWeight: FontWeight.w600,
                  color: context.colors.foregroundSubtle,
                ),
              ),
              for (final item in projection.endedItems) _row(item),
            ],
            if (projection.showSubagentDirectory)
              _directoryRow(
                tr('子智能体目录'),
                const ValueKey('activity-subagent-directory'),
                widget.onOpenSubagentDirectory,
              ),
            if (projection.showWorkflowDirectory)
              _directoryRow(
                tr('工作流目录'),
                const ValueKey('activity-workflow-directory'),
                widget.onOpenWorkflowDirectory,
              ),
          ],
        ),
      ),
    );
  }
}

Future<void> showActivityStatusSheet(
  BuildContext context, {
  required ConversationState state,
  required Future<void> Function(ActivityItemProjection item) onOpenItem,
  required Future<void> Function(ActivityItemProjection item)? onCancelItem,
  VoidCallback? onOpenSubagentDirectory,
  VoidCallback? onOpenWorkflowDirectory,
  bool readOnly = false,
}) {
  FocusManager.instance.primaryFocus?.unfocus();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => ActivityStatusSheet(
      state: state,
      onOpenItem: onOpenItem,
      onCancelItem: onCancelItem,
      onOpenSubagentDirectory: onOpenSubagentDirectory,
      onOpenWorkflowDirectory: onOpenWorkflowDirectory,
      readOnly: readOnly,
    ),
  );
}
