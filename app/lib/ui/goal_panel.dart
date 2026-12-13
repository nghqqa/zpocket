import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import '../core/conversation_status_projection.dart';
import '../core/localized_text.dart';

import '../core/theme.dart';
import '../core/payload_guard.dart';
import '../state/app_state_scope.dart';
import '../state/link_phase.dart';
import '../transport/conversation.dart';

/// Goal 面板（2.4，设计稿）：会话页顶部目标卡。
/// 数据源 snapshot.goal（goalStateSchema：objective/status/iteration/
/// verifications/timeUsedSeconds）；操作 sendGoalCommand/pauseGoal/resumeGoal。
class GoalPanel extends StatefulWidget {
  final ConversationState state;
  final String? sessionId;
  final bool initiallyExpanded;
  final bool readOnly;

  const GoalPanel({
    super.key,
    required this.state,
    required this.sessionId,
    this.initiallyExpanded = false,
    this.readOnly = false,
  });

  @override
  State<GoalPanel> createState() => _GoalPanelState();
}

class _GoalPanelState extends State<GoalPanel> {
  /// 默认折叠为一行（chrome 区堆叠会挤压内容区）；
  /// 点击展开详情与操作。
  late bool _expanded;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant GoalPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
  }

  void _syncTicker() {
    _ticker?.cancel();
    final live = buildGoalStatusProjection(widget.state.goal)?.isLive ?? false;
    if (!live) return;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  String get _statusLabel => switch (goal?['status']) {
    'active' => '运行中',
    'paused' => '已暂停',
    'verifying' => '验证中',
    'verified' => '已达成',
    'notSatisfied' => '未满足',
    'failed' => '失败',
    _ => '',
  };

  Map<String, dynamic>? get goal => widget.state.goal;

  IconData get _statusIcon => switch (goal?['status']) {
    'active' => Icons.play_arrow,
    'paused' => Icons.pause,
    'verifying' => Icons.fact_check_outlined,
    'verified' => Icons.verified,
    'failed' => Icons.error_outline,
    _ => Icons.flag_outlined,
  };

  Color get _statusColor => switch (goal?['status']) {
    'active' => context.colors.running,
    'paused' => context.colors.warning,
    'verifying' => context.colors.interactionAskForeground,
    'verified' => context.colors.success,
    'notSatisfied' || 'failed' => context.colors.destructive,
    _ => context.colors.idleTask,
  };

  Future<void> _act(
    BuildContext context,
    Future<dynamic> Function() run,
  ) async {
    if (AppStateScope.of(context).phase != LinkPhase.online) {
      if (context.mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('当前未连接电脑，操作未执行')),
        );
      }
      return;
    }
    try {
      await run();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('操作失败：$e'),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  bool _goalActionAllowed(String name) {
    final availability = widget.state.snapshot?['availability'];
    if (availability is! Map) return true;
    final rule = availability[name];
    return rule is! Map || rule['allowed'] != false;
  }

  Future<void> _advance(BuildContext context) {
    if (AppStateScope.of(context).phase != LinkPhase.online) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前未连接电脑，操作未执行')),
      );
      return Future<void>.value();
    }
    final id = widget.sessionId;
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => _AdvanceDialog(
        onSubmit: (text) => _act(
          context,
          () => AppStateScope.of(context).sendGoalCommand(id!, text),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final goal = this.goal;
    final id = widget.sessionId;
    if (goal == null || id == null) return const SizedBox.shrink();

    final objective = '${goal['objective'] ?? ''}'.trim();
    if (objective.isEmpty) return const SizedBox.shrink();
    final iteration = intOrZero(goal['iteration']) < 1
        ? 1
        : intOrZero(goal['iteration']);
    final timeUsed = intOrZero(goal['timeUsedSeconds']);
    final verifications =
        listOf(goal['verifications'])?.whereType<Map>().toList() ?? const [];
    final passed = verifications.where((v) => v['outcome'] == 'pass').length;
    final status = '${goal['status']}';
    final actionsEnabled = AppStateScope.of(context).phase == LinkPhase.online;
    final statusProjection = buildGoalStatusProjection(goal);
    final visibleIterations =
        statusProjection?.iterations
            .where((iteration) => iteration.visible)
            .toList() ??
        const <GoalIterationProjection>[];

    if (!_expanded) {
      // 折叠态：单行（状态点 + 目标摘要 + 轮次），点击展开
      return Container(
        margin: const EdgeInsets.fromLTRB(8, 2, 8, 0),
        child: InkWell(
          key: const ValueKey('goal-panel-collapsed'),
          borderRadius: BorderRadius.circular(AppRadius.sm),
          onTap: () => setState(() => _expanded = true),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: context.colors.card,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              border: Border.all(color: _statusColor.withValues(alpha: AppAlpha.mid)),
            ),
            child: Row(
              children: [
                const Icon(Icons.flag_outlined, size: 13), // 批次4：emoji→Icon（无障碍/跨端渲染一致）
                const SizedBox(width: 6),
                Icon(_statusIcon, size: 13, color: _statusColor),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    objective,
                    translate: false,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppType.uiCaption,
                      color: context.colors.foregroundSubtle,
                    ),
                  ),
                ),
                Text(
                  tr('第$iteration轮'),
                  style: TextStyle(
                    fontSize: AppType.uiXs,
                    color: context.colors.foregroundSubtlest,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.expand_less,
                  size: 14,
                  color: context.colors.foregroundSubtlest,
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 4, 8, 0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: _statusColor.withValues(alpha: AppAlpha.mid)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.flag_outlined, size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${tr('目标')} · ${tr('第 $iteration 轮')} · ${tr(_statusLabel)}',
                  style: TextStyle(
                    fontSize: AppType.uiCaption,
                    fontWeight: FontWeight.w600,
                    color: _statusColor,
                  ),
                ),
              ),
              InkWell(
                key: const ValueKey('goal-panel-collapse'),
                onTap: () => setState(() => _expanded = false),
                child: Icon(
                  Icons.expand_more,
                  size: 16,
                  color: context.colors.foregroundSubtlest,
                ),
              ),
              const SizedBox(width: 4),
              Icon(_statusIcon, size: 16, color: _statusColor),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            objective,
            translate: false,
            style: const TextStyle(
              fontSize: AppType.uiBase,
              height: 1.4,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(
                Icons.timer_outlined,
                size: 12,
                color: context.colors.foregroundSubtlest,
              ),
              const SizedBox(width: 4),
              Text(
                _formatDuration(statusProjection?.elapsedSeconds ?? timeUsed),
                style: TextStyle(
                  fontSize: AppType.uiXs,
                  color: context.colors.foregroundSubtlest,
                ),
              ),
              if (verifications.isNotEmpty) ...[
                const SizedBox(width: 12),
                Text(
                  '验证 $passed/${verifications.length}',
                  style: TextStyle(
                    fontSize: AppType.uiXs,
                    color: context.colors.foregroundSubtlest,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              if (status == 'active' ||
                  status == 'verifying' ||
                  status == 'notSatisfied')
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    minimumSize: Size.zero,
                  ),
                  onPressed: actionsEnabled && !widget.readOnly && _goalActionAllowed('pauseGoal')
                      ? () => _act(
                          context,
                          () => AppStateScope.of(context).pauseGoal(id),
                        )
                      : null,
                  icon: const Icon(Icons.pause, size: 14),
                  label: const Text(
                    '暂停',
                    style: TextStyle(fontSize: AppType.uiCaption),
                  ),
                ),
              if (status == 'paused')
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    minimumSize: Size.zero,
                  ),
                  onPressed: actionsEnabled && !widget.readOnly && _goalActionAllowed('resumeGoal')
                      ? () => _act(
                          context,
                          () => AppStateScope.of(context).resumeGoal(id),
                        )
                      : null,
                  icon: const Icon(Icons.play_arrow, size: 14),
                  label: const Text(
                    '恢复',
                    style: TextStyle(fontSize: AppType.uiCaption),
                  ),
                ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  minimumSize: Size.zero,
                ),
                onPressed: !actionsEnabled || widget.readOnly
                    ? null
                    : () => _advance(context),
                icon: const Icon(Icons.arrow_forward, size: 14),
                label: const Text(
                  '推进',
                  style: TextStyle(fontSize: AppType.uiCaption),
                ),
              ),
            ],
          ),
          if (visibleIterations.isNotEmpty) ...[
            const SizedBox(height: 8),
            Divider(height: 1, color: context.colors.border),
            for (final iteration in visibleIterations)
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      iteration.completed
                          ? Icons.check_circle_outline
                          : Icons.flag_outlined,
                      size: 14,
                      color: iteration.completed
                          ? context.colors.success
                          : context.colors.foregroundSubtle,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        iteration.title ?? tr('第 ${iteration.iteration} 轮'),
                        translate: false,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: AppType.uiCaption),
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (iteration.totalCount > 0)
                      Text(
                        '${iteration.completedCount}/${iteration.totalCount}',
                      translate: false,
                      style: TextStyle(
                        fontSize: AppType.uiXs,
                        color: context.colors.foregroundSubtle,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

String _formatDuration(int seconds) {
  if (seconds < 60) return '$seconds 秒';
  final m = seconds ~/ 60;
  if (m < 60) return '$m 分钟';
  final h = m ~/ 60;
  return '$h 小时 ${m % 60} 分';
}

/// 推进对话框：输入新的指示 → sendGoalCommand。
class _AdvanceDialog extends StatefulWidget {
  final void Function(String text) onSubmit;

  const _AdvanceDialog({required this.onSubmit});

  @override
  State<_AdvanceDialog> createState() => _AdvanceDialogState();
}

class _AdvanceDialogState extends State<_AdvanceDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('推进目标', style: TextStyle(fontSize: AppType.uiLg)),
      content: TextField(
        controller: _controller,
        maxLines: 3,
        autofocus: true,
        decoration: InputDecoration(
          hintText: tr('补充指示或调整方向…'),
          border: OutlineInputBorder(),
          isDense: true,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: context.colors.brand,
            foregroundColor: context.colors.onBrand,
          ),
          onPressed: () {
            final text = _controller.text.trim();
            if (text.isEmpty) return;
            widget.onSubmit(text);
            Navigator.of(context).pop();
          },
          child: const Text('发送'),
        ),
      ],
    );
  }
}
