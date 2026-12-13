// 会话子代理列表（2026-10-26 批④拍板，方案 A——官方
// SubagentSessionSidePane 的手机化）：会话顶栏入口 → 底部弹层分
// 「运行中 / 已结束」两段，已结束分页（endedCursor，官方默认 20/页）；
// 点条目经 childSessionId 下钻现有只读会话页（官方同款 drill-in）。
import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import '../core/localized_text.dart';

import '../core/theme.dart';
import '../state/app_state_scope.dart';
import 'conversation_session_opener.dart';

Future<void> showSubagentListSheet(
  BuildContext context, {
  required String sessionId,
  required ConversationSessionOpener openSession,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    // 独立视觉复核必修2（2026-11-07）：不再吃 M3 出厂紫调 sheet 面——
    // 随全局 bottomSheetTheme（' 后=智谱蓝 4% 面），此处不覆写。
    builder: (_) => SafeArea(
      child: _SubagentListSheet(sessionId: sessionId, openSession: openSession),
    ),
  );
}

class _SubagentListSheet extends StatefulWidget {
  final String sessionId;
  final ConversationSessionOpener openSession;
  const _SubagentListSheet({required this.sessionId, required this.openSession});

  @override
  State<_SubagentListSheet> createState() => _SubagentListSheetState();
}

class _SubagentListSheetState extends State<_SubagentListSheet> {
  List<Map<String, dynamic>>? _running;
  List<Map<String, dynamic>> _ended = [];
  int _endedTotal = 0;
  String? _nextCursor;

  /// 首屏加载错误（整页错误态）。
  String? _error;

  /// 分页加载错误（页脚行内错误——不得把已加载列表整页替换成错误页）。
  String? _moreError;
  bool _loadingMore = false;

  /// ② 逐条停止（早前批次）：在途停止键（taskId/executionId）——
  /// pending 期间禁用防双发；ACK accepted 后乐观移除该行（投影随后
  /// 收敛；刷新若仍在则自然回显，不撒谎）。
  final _stopping = <String>{};
  int? _observedSubagentsRev;
  bool _reloading = false;
  bool _reloadQueued = false;

  /// 后台刷新失败：已加载列表保留（含已翻出的条目），顶部只出一条紧凑
  /// 提示——不退化成整页错误态把用户正看的列表冲掉。
  bool _refreshFailed = false;

  /// 列表整体换代号：首页与已加载列表无交集时整体替换并递增；在途的
  /// 「加载更多」回包若属于旧代直接丢弃——否则旧页条目会拼到新首页后面，
  /// 旧游标还会盖掉新首页的翻页入口。
  int _listGen = 0;

  @override
  void initState() {
    super.initState();
    // initState 内不得读 inherited（AppStateScope）——首帧后再取。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  void _syncSubagentsRevision(Map<String, dynamic>? snapshot) {
    final sub = snapshot?['subagents'];
    final rev = sub is Map && sub['revision'] is num
        ? (sub['revision'] as num).toInt()
        : null;
    if (rev == null) return;
    if (_observedSubagentsRev == null) {
      _observedSubagentsRev = rev;
      return;
    }
    if (rev != _observedSubagentsRev) {
      _observedSubagentsRev = rev;
      if (_reloading) {
        // 拉取在途（含首载）：在途回包可能早于本次变更，结束后补拉一次
        // ——否则首载带回的旧列表会一直挂到下一次变更。
        _reloadQueued = true;
      } else if (_running != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_load());
        });
      }
    }
  }

  static String _itemId(Map<String, dynamic> item) =>
      '${item['childSessionId'] ?? ''}';

  Future<void> _load() async {
    if (_reloading) {
      _reloadQueued = true;
      return;
    }
    _reloading = true;
    // 列表已加载过=后台刷新（保住已翻出的条目）；否则首载/重试=整体替换。
    final isRefresh = _running != null;
    try {
      final res = await AppStateScope.of(context)
          .sessionSubagents(widget.sessionId) ??
          (throw StateError('未连接电脑'));
      if (!mounted) return;
      setState(() {
        _running = [
          for (final r in (res['running'] as List?) ?? const [])
            if (r is Map) r.cast<String, dynamic>(),
        ];
        final ended = res['ended'];
        final firstPage = ended is Map
            ? [
                for (final e in (ended['items'] as List?) ?? const [])
                  if (e is Map) e.cast<String, dynamic>(),
              ]
            : <Map<String, dynamic>>[];
        _endedTotal = ended is Map
            ? (ended['total'] as num?)?.toInt() ?? 0
            : 0;
        final firstPageIds = <String>{
          for (final e in firstPage)
            if (_itemId(e).isNotEmpty) _itemId(e),
        };
        final oldIds = <String>{
          for (final e in _ended)
            if (_itemId(e).isNotEmpty) _itemId(e),
        };
        // 首页与已加载列表有交集=中间没有漏条：首页（含新结束条目）在前，
        // 旧列表里不在首页的条目按原顺序续后，翻页游标保持不变。无交集
        // （新结束条目多到挤满一页/列表整体换了一批）无法证明连续，整体
        // 换成首页并采用首页游标，由用户按需再翻页。
        final merge = isRefresh &&
            firstPageIds.isNotEmpty &&
            firstPageIds.any(oldIds.contains);
        if (merge) {
          _ended = [
            ...firstPage,
            for (final e in _ended)
              if (!firstPageIds.contains(_itemId(e))) e,
          ];
        } else {
          _ended = firstPage;
          _nextCursor = ended is Map
              ? ended['nextCursor'] as String?
              : null;
          _listGen++;
        }
        _error = null;
        _moreError = null;
        _refreshFailed = false;
      });
    } catch (e) {
      if (!mounted) return;
      // 后台刷新失败：已加载列表原样保留，只出紧凑提示。
      if (isRefresh) {
        setState(() => _refreshFailed = true);
      } else {
        setState(() => _error = '$e');
      }
    } finally {
      _reloading = false;
      if (_reloadQueued && mounted) {
        _reloadQueued = false;
        unawaited(_load());
      }
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _nextCursor == null) return;
    final gen = _listGen;
    setState(() {
      _loadingMore = true;
      _moreError = null;
    });
    try {
      final res = await AppStateScope.of(context).sessionSubagents(
            widget.sessionId,
            endedCursor: _nextCursor,
          ) ??
          (throw StateError('未连接电脑'));
      // 拉取期间列表整体换过代：这一页属于换下来的列表，丢弃。
      if (!mounted || gen != _listGen) return;
      setState(() {
        final ended = res['ended'];
        if (ended is Map) {
          // 分页追加按 childSessionId 去重：游标翻页期间服务端新条目
          // 插入会把同一条目挤到下一页（重复行会渲染成同 key 双卡）。
          final seen = <String>{
            for (final e in _ended) '${e['childSessionId'] ?? ''}',
          };
          for (final e in (ended['items'] as List?) ?? const []) {
            if (e is! Map) continue;
            final item = e.cast<String, dynamic>();
            final id = '${item['childSessionId'] ?? ''}';
            if (id.isNotEmpty && !seen.add(id)) continue;
            _ended.add(item);
          }
          _nextCursor = ended['nextCursor'] as String?;
        }
        _moreError = null;
      });
    } catch (e) {
      // 分页失败不得整页替换：已加载列表保留，页脚行内错误+重试。
      if (mounted) setState(() => _moreError = '$e');
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _open(Map<String, dynamic> item) {
    final child = '${item['childSessionId'] ?? ''}'.trim();
    if (child.isEmpty) return;
    // 2026-11-05 反馈①：下钻页标题优先用类型（官方 sidePaneTabPresentation
    // L127-128 同款——类型即子代理身份；无类型回退任务 title）。
    final type = '${item['subagentType'] ?? ''}'.trim();
    unawaited(
      widget.openSession(
        context,
        sessionId: child,
        title: type.isNotEmpty ? type : '${item['title'] ?? '子智能体'}',
        readOnly: true,
      ),
    );
  }

  /// 按 childSessionId 联接快照 `subagents.running` 投影——官方 4.1.2 中
  /// `stopControl` 与 `parked` 均只存在于会话快照投影，legacy `session/subagents`
  /// RPC 的 running 行是 strict schema 不下发这两个字段。
  Map<String, dynamic>? _projectionRunningOf(Map<String, dynamic> item) {
    final running =
        AppStateScope.of(context)
            .conversationStates[widget.sessionId]
            ?.subagentsRunningList ??
        const <Map<String, dynamic>>[];
    final child = '${item['childSessionId'] ?? ''}';
    if (child.isEmpty) return null;
    for (final r in running) {
      if ('${r['childSessionId'] ?? ''}' == child) {
        return r;
      }
    }
    return null;
  }

  /// ② 逐条停止子代理（官方 stopSubagent 命令）。stopControl 唯一来源=
  /// 快照 subagents.running 投影（legacy RPC 的 running 行不带此
  /// 字段），按 childSessionId 联接；live runtime 才写入（冷恢复/已结束
  /// 行不带=不可停，UI 不出钮）。业务失败（not_running/not_found）按官方
  /// 词表人话提示+本地移除该行（列表陈旧的自愈），不当成功。
  Map<String, dynamic>? _stopControlOf(Map<String, dynamic> item) {
    final c = _projectionRunningOf(item)?['stopControl'];
    return c is Map ? c.cast<String, dynamic>() : null;
  }

  Future<void> _stopRunning(
    Map<String, dynamic> item,
    Map<String, dynamic> control,
  ) async {
    final taskId = '${control['taskId'] ?? ''}';
    final executionId = '${control['executionId'] ?? ''}';
    if (taskId.isEmpty || executionId.isEmpty) return;
    final key = '$taskId/$executionId';
    if (_stopping.contains(key)) return;
    setState(() => _stopping.add(key));
    final childToRemove = '${item['childSessionId'] ?? ''}';
    try {
      final res = await AppStateScope.of(context)
          .stopSubagent(widget.sessionId, taskId, executionId);
      if (!mounted) return;
      final status = res is Map ? '${res['status'] ?? ''}' : '';
      final reason = res is Map
          ? '${res['reasonCode'] ?? res['message'] ?? status}'
          : '$res';
      final alreadyEnded =
          status != 'accepted' && status != 'duplicate' && reason.contains('not_running') ||
              reason.contains('not_found');
      if (status == 'accepted' ||
          status == 'duplicate' ||
          // not_running/not_found=该子代理已终态：本地陈旧行一并移除自愈。
          alreadyEnded) {
        setState(() {
          _stopping.remove(key);
          if (childToRemove.isNotEmpty) {
            _running?.removeWhere(
              (r) => '${r['childSessionId'] ?? ''}' == childToRemove,
            );
          }
        });
        unawaited(_load());
        if (alreadyEnded) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                reason.contains('not_found')
                    ? tr('没有找到这个子代理任务')
                    : tr('该子代理已不在运行（可能刚好结束）'),
              ),
              duration: const Duration(seconds: 2),
            ),
          );
        }
        return;
      }
      setState(() => _stopping.remove(key));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${tr('停止失败：')}$reason'),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _stopping.remove(key));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${tr('停止失败：')}$e'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final convState =
        AppStateScope.of(context).conversationStates[widget.sessionId];
    if (convState != null) {
      return ListenableBuilder(
        listenable: convState,
        builder: (ctx, _) {
          _syncSubagentsRevision(convState.snapshot);
          return _buildSheet(ctx);
        },
      );
    }
    return _buildSheet(context);
  }

  Widget _buildSheet(BuildContext context) {
    final running = _running;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.65,
      ),
      // （对抗审查·渲染低）：Flexible 只放松了列表，外层 Column 仍
      // max 尺寸撑满 0.65 屏——mainAxisSize.min 让短内容自然收高。
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Text(
              '子智能体',
              style: TextStyle(
                fontSize: AppType.uiBase,
                fontWeight: FontWeight.w600,
                color: context.colors.foreground,
              ),
            ),
          ),
          // 后台刷新失败提示放在列表分支之外：空列表态同样要能看到（否则
          // 用户以为真的没有子智能体），并给手动重试入口——不必等下一次
          // 变更或关窗重开。
          if (_refreshFailed)
            Padding(
              key: const ValueKey('subagent-list-refresh-failed'),
              padding: const EdgeInsets.fromLTRB(16, 2, 8, 0),
              child: Row(
                children: [
                  Icon(
                    Icons.sync_problem_outlined,
                    size: 14,
                    color: context.colors.foregroundSubtle,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '刷新失败，显示的是之前加载的结果',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppType.uiXs,
                        color: context.colors.foregroundSubtle,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('subagent-list-refresh-retry'),
                    onPressed: _reloading
                        ? null
                        : () {
                            unawaited(_load());
                            setState(() {});
                          },
                    child: const Text(
                      '重试',
                      style: TextStyle(fontSize: AppType.uiCaption),
                    ),
                  ),
                ],
              ),
            ),
          if (_error != null)
            SizedBox(
              height: 220,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.cloud_off_outlined,
                      size: 32,
                      color: context.colors.foregroundSubtlest,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '子智能体加载失败',
                      style: TextStyle(fontSize: AppType.uiCaption),
                    ),
                    const SizedBox(height: 4),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                        '$_error',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: AppType.uiXs,
                          color: context.colors.foregroundSubtle,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      key: const ValueKey('subagents-retry'),
                      onPressed: () {
                        setState(() {
                          _error = null;
                          _running = null;
                        });
                        _load();
                      },
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text('重试'),
                    ),
                  ],
                ),
              ),
            )
          else if (running == null)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if (running.isEmpty && _ended.isEmpty)
            SizedBox(
              key: const ValueKey('subagents-empty'),
              height: 220,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.smart_toy_outlined,
                      size: 36,
                      color: context.colors.foregroundSubtlest,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      '本会话还没有子智能体',
                      style: TextStyle(
                        fontSize: AppType.uiCaption,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      child: Text(
                        '主智能体创建子智能体后，可在这里查看运行状态和结果',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: AppType.uiXs,
                          color: context.colors.foregroundSubtle,
                          height: 1.5,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('知道了'),
                    ),
                  ],
                ),
              ),
            )
          else
            // 晚到一路复核建议3：Expanded 强制撑满 0.65 屏
            // （3 行内容下方 290dp 空白=弹层 51%）——Flexible 允许
            // 内容自适应，超限仍内滚。
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 12),
                children: [
                  if (running.isNotEmpty) ...[
                    _sectionLabel(context, '运行中'),
                    for (final r in running) _tile(context, r, running: true),
                  ],
                  if (_ended.isNotEmpty) ...[
                    _sectionLabel(context, '已结束 $_endedTotal'),
                    for (final e in _ended) _tile(context, e),
                  ],
                  if (_nextCursor != null)
                    if (_moreError != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
                        child: Row(
                          children: [
                            Icon(
                              Icons.cloud_off_outlined,
                              size: 14,
                              color: context.colors.destructive,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '加载更多失败：$_moreError',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: AppType.uiXs,
                                  color: context.colors.destructive,
                                ),
                              ),
                            ),
                            TextButton(
                              key: const ValueKey('subagents-load-more-retry'),
                              onPressed: _loadingMore ? null : _loadMore,
                              child: const Text(
                                '重试',
                                style: TextStyle(fontSize: AppType.uiCaption),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: TextButton(
                          key: const ValueKey('subagents-load-more'),
                          onPressed: _loadingMore ? null : _loadMore,
                          child: Text(
                            _loadingMore
                                ? '加载中…'
                                : '加载更多（${_ended.length}/$_endedTotal）',
                            style:
                                const TextStyle(fontSize: AppType.uiCaption),
                          ),
                        ),
                      ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _sectionLabel(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: Text(
          text,
          style: TextStyle(
            fontSize: AppType.uiXs,
            fontWeight: FontWeight.w600,
            // 独立视觉复核必修2（2026-11-07）：subtlest 档在此底上
            // 2.65:1（实测）——功能性分组标签（运行中/已结束）升
            // subtle 档（≈5.2:1）。
            color: context.colors.foregroundSubtle,
          ),
        ),
      );

  Widget _tile(
    BuildContext context,
    Map<String, dynamic> item, {
    bool running = false,
  }) {
    // ② 逐条停止：stopControl 来自快照投影联接（_stopControlOf——
    // 早前批次），只有 live runtime 写入的运行行可停（官方
    // ConversationStatusPanel.tsx:1589-1611 同款门控——冷恢复/已结束行
    // 不显示 Stop）。
    final control = running ? _stopControlOf(item) : null;
    final stoppable = control != null &&
        '${control['taskId'] ?? ''}'.isNotEmpty &&
        '${control['executionId'] ?? ''}'.isNotEmpty;
    final stoppingKey = stoppable
        ? '${control['taskId']}/${control['executionId']}'
        : null;
    final stopping = stoppingKey != null && _stopping.contains(stoppingKey);
    final status = '${item['status'] ?? ''}';
    // （4.1.2 subagentRunningSchema.parked）：官方仅快照 subagents.running
    // 投影携带 parked（session/subagents RPC 不下发）；按 childSessionId 联接
    // 投影优先取最新 status 与 parked，并仅在 running && effectiveStatus == 'running'
    // && parked == true 时展示官方停驻态，停止按钮门控不受影响（与 ConversationRegistry 退后台无关）。
    final proj = running ? _projectionRunningOf(item) : null;
    final projStatus = proj != null ? '${proj['status'] ?? ''}'.trim() : '';
    final effectiveStatus = projStatus.isNotEmpty ? projStatus : status;
    final failed = effectiveStatus == 'failed' || effectiveStatus == 'lost';
    final parked =
        running &&
        effectiveStatus == 'running' &&
        (proj != null ? proj['parked'] == true : item['parked'] == true);
    final titleColor = failed
        ? context.colors.destructive
        : parked
        ? context.colors.foregroundSubtle
        : running
        ? context.colors.running
        : context.colors.foreground;
    // 2026-11-05 反馈①：类型徽标（协议 subagentType 字段本就随行返回，
    // 此前 UI 未消费）——标题旁小 chip 给出 general-purpose / Explore
    // 等类型身份。
    final type = '${item['subagentType'] ?? ''}'.trim();
    // 英文界面防泄漏：状态后缀先 tr 再拼（整串动态串不吃词典）。
    final statusSuffix = failed
        ? ' · ${tr('失败')}'
        : effectiveStatus == 'cancelled'
            ? ' · ${tr('已取消')}'
            : '';
    final summary = '${item['summary'] ?? ''}'.trim();
    final hasMeta = parked || type.isNotEmpty || summary.isNotEmpty;
    return ListTile(
      key: ValueKey('subagent-${item['childSessionId'] ?? ''}'),
      dense: true,
      contentPadding: const EdgeInsets.only(left: 16, right: 8),
      leading: Icon(
        Icons.smart_toy_outlined,
        size: 18,
        color: failed ? context.colors.destructive : titleColor,
      ),
      // 标题独占首行，状态/类型徽标移至次行 Wrap，避免窄屏/大字号下标题被双徽标挤空。
      title: Text(
        '${item['title'] ?? tr('子智能体')}$statusSuffix',
        translate: false,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: AppType.uiBase, color: titleColor),
      ),
      subtitle: !hasMeta
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (parked || type.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (parked)
                          Container(
                            key: ValueKey(
                              'subagent-parked-${item['childSessionId'] ?? ''}',
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: context.colors.card,
                              borderRadius: BorderRadius.circular(
                                AppRadius.pill,
                              ),
                              border: Border.all(
                                color: context.colors.foregroundSubtle
                                    .withValues(alpha: 0.45),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 5,
                                  height: 5,
                                  decoration: BoxDecoration(
                                    color: context.colors.foregroundSubtle,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '停驻',
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: AppType.uiXs,
                                    fontWeight: FontWeight.w500,
                                    color: context.colors.foregroundSubtle,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (type.isNotEmpty)
                          Container(
                            key: ValueKey(
                              'subagent-type-${item['childSessionId'] ?? ''}',
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: context.colors.foregroundSubtlest
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(
                                AppRadius.pill,
                              ),
                            ),
                            child: Text(
                              type,
                              translate: false,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: AppType.uiXs,
                                color: context.colors.foregroundSubtle,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                if (summary.isNotEmpty)
                  Padding(
                    padding: EdgeInsets.only(
                      top: (parked || type.isNotEmpty) ? 3 : 2,
                    ),
                    child: Text(
                      summary,
                      translate: false,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppType.uiXs,
                        color: context.colors.foregroundSubtle,
                      ),
                    ),
                  ),
              ],
            ),
      trailing: stoppable
          ? // M3 下 IconButton constraints 不生效——styleFrom 最小尺寸
            // + shrinkWrap（此前不加会被拉宽到 60dp）。
            IconButton(
              key: ValueKey('subagent-stop-${item['childSessionId'] ?? ''}'),
              onPressed: stopping
                  ? null
                  : () => _stopRunning(item, control),
              iconSize: 18,
              style: IconButton.styleFrom(
                minimumSize: const Size(40, 40),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: stopping
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: context.colors.foregroundSubtle,
                      ),
                    )
                  : Icon(
                      Icons.stop_circle_outlined,
                      size: 18,
                      color: context.colors.destructive,
                    ),
            )
          : const SizedBox(
              width: 40,
              height: 40,
              child: Center(child: Icon(Icons.chevron_right, size: 16)),
            ),
      onTap: () => _open(item),
    );
  }
}
