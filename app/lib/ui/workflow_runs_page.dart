import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart' show FilteringTextInputFormatter;

import '../core/artifact_share.dart' show kArtifactShareBlockBytes;
import '../core/l10n.dart' show l10nParens;
import '../core/pdf_bytes.dart' as pdf_bytes;
import '../core/localized_text.dart';
import '../core/payload_guard.dart';
import '../core/theme.dart';
import '../platform/capabilities.dart';
import '../transport/conversation.dart' show ConfigOption, ConfigOptionValue;
import 'artifact_pdf_page.dart' show ArtifactPdfPage;
import 'composer_panels.dart'
    show
        groupDisambigSuffix,
        isPlanProvider,
        modelValueShowsVision,
        planBadgeOf,
        providerGroupKey,
        providerShortLabel;
import 'model_vision_badge.dart' show ModelVisionBadge;
import 'turn_model.dart' show toolInputArgs;
import 'workflow_dashboards.dart';
import '../state/app_state.dart';
import '../state/app_state_scope.dart';
import 'app_widgets.dart' show AppLoading;
import 'file_preview.dart' show HtmlPreviewPage;
import 'share_flow.dart'
    show formatArtifactBytes, shareArtifactRemotely, shareBytesAsFile;

/// 工作流 run 目录与详情（workflow-runs-1，2026-10-30 用户拍板「更新
/// 工作流及闲时执行部分」）：官方 v4 只读查询族——workflowRuns（run 摘
/// 要，五态）/workflowRunEvents（journal 事件分页）/workflowRunArtifacts
/// （产物清单）/workflowRunArtifactRead（内容产物字节 ≤512KiB 分块，形
/// 状照 attachmentRead）。全部只读、无状态、超时重发安全（transport.ts
/// 注释），手机端为纯消费页。

/// 图片产物预览：artifactRead
/// 是纯数据读取（零 token、不进模型上下文）——与 base64 塞上下文的方案
/// 本质不同。纯函数判定 + 首块字节嗅探双保险；上限 16MiB；解码降采样
/// 2048px。SVG 不在 Flutter 原生支持集，走"不支持的格式"提示。
const artifactImagePreviewMaxBytes = 16 * 1024 * 1024;

/// 「收集产物」预设提示词（早前批次 定稿，2026-11-13 用户逐句
/// 拍板）：工作流搬运配方——把会话生成的文件（含二进制）发布为产物，
/// 手机端经产物分享链路带走（协议边界内唯一二进制可达路径）。
/// 铁律来源：①cd 对齐工作流工作区+相对路径发布（真机实证：工作区
/// 漂移=artifact.file 全部被拒）②无子代理/无校验/脚本免注释（token
/// 大头：子代理=整轮模型调用×N、校验=多余的 world.run、注释=自然
/// 语言全价计费）③只发布文件本身（防 agent 默认产报告——实证其脚本
/// 自带 Finding 汇报结构）。中文撰写：GLM 分词器中文优先于英文，
/// agent 侧指令不随界面语言切换。
///
/// `/workflow ` 前缀（1.0.9 真机验收③）：官方 3.19 onDemand 模式下会话
/// 首次 /workflow 前四个工作流工具不在工具列表（workflow-skill-gate）；
/// 远程 sendText 与 TUI 同走 input facade 的 customCommandPromptResolver
/// （create-app.ts:895-912），命令展开处即 onDemand 激活点，且原文作为
/// displayInput 展示。灰度关闭的桌面原文照发——末句兜底让 agent 明确报
/// 「未启用」而不是乱试。前缀是激活语义的一部分，禁止去掉。
const kCollectArtifactsPrompt =
    '/workflow '
    '把本回合生成的文件发布为工作流产物：cd 到文件所在目录（分散先 cp 集中）'
    '→ 建极简工作流：无子代理、无校验、脚本免注释，用相对路径逐个 '
    'artifact.file 发布这些文件本身；id 与 title 都用带后缀的完整文件名'
    '（如 report.pdf），并显式传 contentType——手机下载的文件名取自 '
    'title，无后缀的 xlsx/pptx/pdf 会打不开。不要附加报告或摘要类产物。'
    '文件内容不动。'
    '如果你没有名为 CreateWorkflow 的工具（当前环境未启用工作流），'
    '不要尝试其他收集方式，直接一句话回复「当前环境未启用工作流，'
    '无法收集产物」。';

/// 分块读取一个内容产物（512KiB/块）。返回拼接字节与截断/超限标志。
///
/// 图片类（扩展名或首块魔数命中）放宽到 32 块/16MiB；上限随魔数嗅探
/// 放宽（公开同步终审抓出：上限预定死，无扩展名图片 >4MiB 被静默
/// 截断）；超限判定结合「还有下一块」——恰好 16MiB 的完整图片不误报。
/// 纯逻辑抽离供单测直灌 read 回调（终审覆盖缺口）。
typedef ArtifactBlockRead = Future<dynamic> Function({
  required int offset,
  required int blockLimit,
});

class ArtifactBlocks {
  ArtifactBlocks({
    required this.bytes,
    required this.truncated,
    required this.oversized,
    required this.isImage,
    this.isPdf = false,
  });
  final List<int> bytes;
  final bool truncated;
  final bool oversized;
  final bool isImage;
  final bool isPdf;
}

Future<ArtifactBlocks> readArtifactBlocks({
  required String name,
  required ArtifactBlockRead read,
}) async {
  var isImage = artifactLooksImageByExtension(name);
  var isPdf = !isImage && artifactLooksPdfByExtension(name);
  var isRichPreview = isImage || isPdf;
  var blockLimit = isRichPreview ? 32 : 8;
  const maxRichIterations = 256;
  final bytes = <int>[];
  var offset = 0;
  var truncated = false;
  for (var i = 0; ; i++) {
    final maxLoops = isRichPreview ? maxRichIterations : blockLimit;
    if (i >= maxLoops) break;
    final res = await read(offset: offset, blockLimit: blockLimit);
    final b64 = '${(res is Map ? res['dataBase64'] : '') ?? ''}';
    if (b64.isEmpty) break;
    bytes.addAll(base64.decode(b64));
    if (i == 0 && !isRichPreview) {
      if (sniffImageMagic(bytes)) {
        isImage = true;
        isRichPreview = true;
        blockLimit = 32;
      } else if (sniffPdfMagic(bytes)) {
        isPdf = true;
        isRichPreview = true;
        blockLimit = 32;
      }
    }
    final next =
        (res is Map ? (res['nextOffset'] as num?)?.toInt() : null) ?? -1;
    if (next <= offset || next <= 0) break;
    if (isRichPreview &&
        (bytes.length >= artifactImagePreviewMaxBytes ||
            i == maxRichIterations - 1) &&
        next > offset) {
      return ArtifactBlocks(
        bytes: bytes,
        truncated: false,
        oversized: true,
        isImage: isImage,
        isPdf: isPdf,
      );
    }
    offset = next;
    if (!isRichPreview && i == blockLimit - 1) truncated = true;
  }
  return ArtifactBlocks(
    bytes: bytes,
    truncated: truncated,
    oversized: false,
    isImage: isImage,
    isPdf: isPdf,
  );
}

const _imageArtifactExts = {'.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp'};

/// 按标题/id 的扩展名判定（大小写不敏感；无扩展名=非图片，等嗅探兜底）。
bool artifactLooksImageByExtension(String titleOrId) {
  final dot = titleOrId.lastIndexOf('.');
  if (dot < 0 || dot + 1 >= titleOrId.length) return false;
  return _imageArtifactExts.contains(titleOrId.substring(dot).toLowerCase());
}

/// 按标题/id 判定 PDF 扩展名（大小写不敏感）。
bool artifactLooksPdfByExtension(String titleOrId) =>
    titleOrId.toLowerCase().endsWith('.pdf');

/// 首块字节嗅探 PDF 魔数（跳过可选 UTF-8 BOM 与前导 ASCII 空白后锚定 `%PDF-`，
/// 避免正文引用 `%PDF-` 的纯文本/代码文件被误判为 PDF）。
bool sniffPdfMagic(List<int> b) => pdf_bytes.sniffPdfMagic(b);

/// 首块字节嗅探（PNG/JPEG/GIF/WEBP/BMP 魔数；扩展名缺失或被骗时兜底）。
bool sniffImageMagic(List<int> b) {
  if (b.length < 4) return false;
  bool eq(int start, List<int> magic) {
    if (b.length < start + magic.length) return false;
    for (var i = 0; i < magic.length; i++) {
      if (b[start + i] != magic[i]) return false;
    }
    return true;
  }

  return eq(0, [0x89, 0x50, 0x4E, 0x47]) || // PNG
      eq(0, [0xFF, 0xD8, 0xFF]) || // JPEG
      eq(0, [0x47, 0x49, 0x46, 0x38]) || // GIF8
      (eq(0, [0x52, 0x49, 0x46, 0x46]) && // RIFF….WEBP
          b.length >= 12 &&
          eq(8, [0x57, 0x45, 0x42, 0x50])) ||
      eq(0, [0x42, 0x4D]); // BM
}

/// run 状态五态的人话与配色（官方词表 runs 投影同一套）。
({String label, Color color}) workflowRunStatusOf(
  BuildContext context,
  String status,
) => switch (status) {
  'running' => (label: '运行中', color: context.colors.warning),
  'pending' => (label: '排队中', color: context.colors.foregroundSubtle),
  'completed' => (label: '已完成', color: context.colors.success),
  'errored' => (label: '出错', color: context.colors.destructive),
  'stopped' => (label: '已停止', color: context.colors.foregroundSubtle),
  _ => (label: status, color: context.colors.foregroundSubtle),
};

/// 修订链（supersededBy，官方 AmendWorkflow 语义）：run 被「调整」停止
/// 并由后继接管——stopped + stopReason=superseded 时携带 supersededBy=
/// 后继 runId（WorkflowRunState schema：仅此组合才出现）；后继端反向
/// 携带 resumedFrom=前驱 runId。官方词表（zh-CN.ts:6885/6890-6891）：
/// 被替代=「已被替代」、后继血缘行=「调整自 run」。
bool workflowRunSuperseded(Map<String, dynamic>? run) =>
    run != null &&
    '${run['status'] ?? ''}' == 'stopped' &&
    '${run['stopReason'] ?? ''}' == 'superseded';

/// 工作流命令拒绝人话（批C workflow-control-1）：resume/amend 的 ACK
/// status=failed 时按 reasonCode 映射（词表=官方 workflow-command-
/// rejections.ts + workflow-run-settings-command.ts + capabilityUnsupported）；
/// compile_failed 附 message 有界诊断。纯函数供单测。
String workflowCommandFaultText(String reasonCode, String message) {
  final msg = message.trim();
  final suffix = msg.isEmpty ? '' : '：$msg';
  if (reasonCode.contains('capabilityUnsupported')) {
    return '当前会话运行时不支持此操作（旧版 CLI 或动态工作流未开启）';
  }
  if (reasonCode.contains('workflowRunResumeRejected')) {
    final reason = reasonCode.split('.').last;
    return switch (reason) {
      'not_found' => '找不到该运行（可能已被清理）',
      'not_resumable' => '该运行不可恢复（仅已取消或被中断的失败可恢复）',
      'superseded' => '该运行已被新运行替代',
      'already_running' => '该运行已在运行中',
      'script_missing' => '工作流脚本缺失（文件已被移动或删除）',
      'script_mismatch' => '脚本内容与原运行不匹配，拒绝恢复',
      'compile_failed' => '脚本编译失败$suffix',
      _ => '恢复失败：$reasonCode$suffix',
    };
  }
  if (reasonCode.contains('workflowRunSettingsRejected')) {
    final reason = reasonCode.split('.').last;
    return switch (reason) {
      'not_found' => '找不到该运行（可能已被清理）',
      'not_configurable' => '该运行不支持调整配置',
      'unchanged' => '设置没有变化',
      'script_missing' => '工作流脚本缺失（文件已被移动或删除）',
      'model_unavailable' => '所选模型不可用',
      'compile_failed' => '脚本编译失败$suffix',
      'missing_boundaries' => '动态工作流端口缺席（旧版 CLI 或灰度未开）',
      'start_failed' => '新运行启动失败$suffix',
      _ => '调整失败：$reasonCode$suffix',
    };
  }
  return msg.isEmpty ? '操作失败：$reasonCode' : msg;
}

String _shortRunId(String runId) =>
    runId.length <= 10 ? runId : runId.substring(0, 10);

String _relTime(int? epochMs) {
  if (epochMs == null || epochMs <= 0) return '';
  final diff = DateTime.now().millisecondsSinceEpoch - epochMs;
  if (diff < 60_000) return '刚刚';
  if (diff < 3_600_000) return '${diff ~/ 60_000} 分钟前';
  if (diff < 86_400_000) return '${diff ~/ 3_600_000} 小时前';
  return '${diff ~/ 86_400_000} 天前';
}

/// （4.1.2 并行工作流阶段计数与失败汇总）：单阶段计数桶。
class WorkflowPhaseCount {
  final String? phaseName;
  final int actors;
  final int settled;
  final int failed;
  final int nodesSettled;

  const WorkflowPhaseCount({
    this.phaseName,
    required this.actors,
    required this.settled,
    required this.failed,
    this.nodesSettled = 0,
  });
}

/// 从快照 `workflowRuns` 投影提取的并行阶段/执行体/失败与未列出节点汇总。
class WorkflowRunParallelSummary {
  final String? currentPhase;
  final int actorsTotal;
  final int actorsSettled;
  final int actorsFailed;
  final bool hasActorCounts;
  final int nodesUnlisted;
  final int nodesUnlistedSettled;
  final List<WorkflowPhaseCount> phases;

  const WorkflowRunParallelSummary({
    this.currentPhase,
    required this.actorsTotal,
    required this.actorsSettled,
    required this.actorsFailed,
    required this.hasActorCounts,
    required this.nodesUnlisted,
    required this.nodesUnlistedSettled,
    this.phases = const [],
  });
}

int? _nonNegWorkflowInt(Object? raw) {
  final n = intOf(raw);
  if (n == null) return null;
  return n < 0 ? 0 : n;
}

int? _nonNegWorkflowOrdinal(Object? raw) {
  final n = intOf(raw);
  return (n == null || n < 0) ? null : n;
}

String? _nonEmptyWorkflowText(Object? raw) {
  if (raw == null) return null;
  final s = '$raw'.trim();
  return s.isEmpty ? null : s;
}

/// 宽容解析官方 4.1.2 `WorkflowRunState`（兼容嵌套 `actors`/`nodes`/
/// `unlistedByPhase`/`usage.nodesUnlisted*` 及平铺数值载荷）：
/// - 全部数值经 [intOf] 宽容解析，null/非法字符串绝不崩帧；
/// - 缺字段或旧桌面零信号时返回 null（保持详情页零变化）；
/// - 失败数仅作状态呈现，绝不推断可恢复或新增自动重试。
WorkflowRunParallelSummary? extractWorkflowRunParallelSummary(
  Map<String, dynamic>? run,
) {
  if (run == null) return null;
  var currentPhase =
      _nonEmptyWorkflowText(run['currentPhase']) ??
      _nonEmptyWorkflowText(run['phaseName']);

  // 1) 按官方并行概览的聚合口径，从 nodes 汇总每个已列出执行体的终态与失败状态。
  final nodeByActor =
      <String, ({bool any, bool live, bool failed})>{};
  final rawNodes = run['nodes'];
  if (rawNodes is List) {
    for (final item in rawNodes) {
      if (item is! Map) continue;
      final siteId = _nonEmptyWorkflowText(item['actorSiteId']);
      final ordinal = _nonNegWorkflowOrdinal(item['actorOrdinal']);
      if (siteId == null || ordinal == null) continue;
      final key = '$siteId\x00$ordinal';
      final prev = nodeByActor[key] ?? (any: false, live: false, failed: false);
      final phase = '${item['phase'] ?? ''}';
      final outcome = '${item['outcome'] ?? ''}';
      final isLive = phase.isNotEmpty && phase != 'settled';
      final isFailed = outcome == 'failed' || outcome == 'cancelled';
      nodeByActor[key] = (
        any: true,
        live: prev.live || isLive,
        failed: prev.failed || isFailed,
      );
    }
  }

  final bucketOrder = <String?>[];
  final buckets =
      <String?, ({int actors, int settled, int failed, int nodesSettled})>{};
  void addBucket(
    String? phaseName, {
    int actors = 0,
    int settled = 0,
    int failed = 0,
    int nodesSettled = 0,
  }) {
    if (!buckets.containsKey(phaseName)) {
      bucketOrder.add(phaseName);
      buckets[phaseName] = (actors: 0, settled: 0, failed: 0, nodesSettled: 0);
    }
    final cur = buckets[phaseName]!;
    buckets[phaseName] = (
      actors: cur.actors + actors,
      settled: cur.settled + settled,
      failed: cur.failed + failed,
      nodesSettled: cur.nodesSettled + nodesSettled,
    );
  }

  var actorsTotal = 0;
  var actorsSettled = 0;
  var actorsFailed = 0;
  var hasActorCounts = false;

  // 2) 已列出执行体（官方 List<Actor>）或平铺数值字段。
  final rawActors = run['actors'];
  if (rawActors is List) {
    for (final item in rawActors) {
      if (item is! Map) continue;
      final aPhase = _nonEmptyWorkflowText(item['phaseName']);
      final status = '${item['status'] ?? ''}';
      final outcome = '${item['outcome'] ?? ''}';
      final siteId = _nonEmptyWorkflowText(item['siteId']);
      final ordinal = _nonNegWorkflowOrdinal(item['ordinal']);
      final ns = (siteId != null && ordinal != null)
          ? nodeByActor['$siteId\x00$ordinal']
          : null;
      final failed =
          outcome == 'failed' ||
          outcome == 'cancelled' ||
          status == 'failed' ||
          status == 'errored' ||
          (ns?.failed == true);
      // 对齐官方概览口径：仍在跑后续/重试节点（ns.live==true）的 actor
      // 即使早先节点失败也不得计为已结束（settled）。
      final settled =
          status == 'completed' ||
          status == 'failed' ||
          status == 'errored' ||
          status == 'cancelled' ||
          (ns != null && ns.any && !ns.live);
      actorsTotal += 1;
      if (settled) actorsSettled += 1;
      if (failed) actorsFailed += 1;
      hasActorCounts = true;
      addBucket(
        aPhase,
        actors: 1,
        settled: settled ? 1 : 0,
        failed: failed ? 1 : 0,
      );
    }
  } else {
    final flatActors = _nonNegWorkflowInt(rawActors);
    final flatSettled = _nonNegWorkflowInt(run['actorsSettled']);
    final flatFailed = _nonNegWorkflowInt(run['actorsFailed']);
    if (flatActors != null || flatSettled != null || flatFailed != null) {
      final a = flatActors ?? 0;
      final s = flatSettled ?? 0;
      final f = flatFailed ?? 0;
      if (a > 0 || s > 0 || f > 0) {
        actorsTotal += a;
        actorsSettled += s;
        actorsFailed += f;
        hasActorCounts = true;
        if (currentPhase != null) {
          addBucket(currentPhase, actors: a, settled: s, failed: f);
        }
      }
    }
  }

  // 3) 未列出阶段汇总（官方 4.1.2 `unlistedByPhase`）。
  final rawUnlisted = run['unlistedByPhase'];
  if (rawUnlisted is List) {
    for (final item in rawUnlisted) {
      if (item is! Map) continue;
      final bPhase = _nonEmptyWorkflowText(item['phaseName']);
      final a = _nonNegWorkflowInt(item['actors']) ?? 0;
      final s = _nonNegWorkflowInt(item['actorsSettled']) ?? 0;
      final f = _nonNegWorkflowInt(item['actorsFailed']) ?? 0;
      final ns = _nonNegWorkflowInt(item['settled']) ?? 0;
      if (a == 0 && s == 0 && f == 0 && ns == 0 && bPhase == null) continue;
      actorsTotal += a;
      actorsSettled += s;
      actorsFailed += f;
      if (a > 0 || s > 0 || f > 0) hasActorCounts = true;
      addBucket(
        bPhase,
        actors: a,
        settled: s,
        failed: f,
        nodesSettled: ns,
      );
    }
  }

  // 4) 未列出节点（官方 `usage.nodesUnlisted*` 优先，兼顾顶层平铺兜底）。
  final usage = mapOf(run['usage']);
  final nodesUnlisted =
      _nonNegWorkflowInt(usage?['nodesUnlisted']) ??
      _nonNegWorkflowInt(run['nodesUnlisted']) ??
      0;
  final nodesUnlistedSettled =
      _nonNegWorkflowInt(usage?['nodesUnlistedSettled']) ??
      _nonNegWorkflowInt(run['nodesUnlistedSettled']) ??
      0;

  final phaseList = <WorkflowPhaseCount>[
    for (final key in bucketOrder)
      if (buckets[key] != null &&
          (buckets[key]!.actors > 0 ||
              buckets[key]!.settled > 0 ||
              buckets[key]!.failed > 0 ||
              buckets[key]!.nodesSettled > 0))
        WorkflowPhaseCount(
          phaseName: key,
          actors: buckets[key]!.actors,
          settled: buckets[key]!.settled,
          failed: buckets[key]!.failed,
          nodesSettled: buckets[key]!.nodesSettled,
        ),
  ];

  if (currentPhase == null &&
      !hasActorCounts &&
      nodesUnlisted == 0 &&
      nodesUnlistedSettled == 0 &&
      phaseList.isEmpty) {
    return null;
  }

  return WorkflowRunParallelSummary(
    currentPhase: currentPhase,
    actorsTotal: actorsTotal,
    actorsSettled: actorsSettled,
    actorsFailed: actorsFailed,
    hasActorCounts: hasActorCounts,
    nodesUnlisted: nodesUnlisted,
    nodesUnlistedSettled: nodesUnlistedSettled,
    phases: phaseList,
  );
}

/// run 摘要联接（目录/详情两入口唯一实现）：优先 runId、回退 toolCallId
///（老 run 没有 toolCallId）。官方 run 目录 schema（transport.ts
/// v4ConversationWorkflowRunSummarySchema，.strict()）**没有**
/// lastEventSequence——最后事件序号只在快照 workflowRuns 投影里
///（workflow-runs.ts:581），run 详情「最新一页」反推必须走投影。
Map<String, dynamic>? joinWorkflowRunProjection(
  List<Map<String, dynamic>> runs, {
  String? runId,
  String? toolCallId,
}) {
  for (final r in runs) {
    if (runId != null && runId.isNotEmpty && '${r['runId'] ?? ''}' == runId) {
      return r;
    }
    if (toolCallId != null &&
        toolCallId.isNotEmpty &&
        '${r['toolCallId'] ?? ''}' == toolCallId) {
      return r;
    }
  }
  return null;
}

/// 会话的 run 目录页。
class WorkflowRunsPage extends StatefulWidget {
  final String sessionId;

  /// 产物下载枢纽（早前批次，用户拍板：顶栏工作流入口换成下载
  /// 图标直达本页——指引+收集产物入口+运行列表同页，想下载的人自然
  /// 到达并得到提示）。false=原「工作流运行」目录形态。
  final bool downloadsHub;

  /// 收集指令回发（把弹层文本作为消息发进会话；conversation 侧接线
  /// _sendText 管线，离线自动入队）。仅 hub 模式使用。
  final Future<bool> Function(String prompt)? onCollectPrompt;

  const WorkflowRunsPage({
    super.key,
    required this.sessionId,
    this.downloadsHub = false,
    this.onCollectPrompt,
  });

  @override
  State<WorkflowRunsPage> createState() => _WorkflowRunsPageState();
}

class _WorkflowRunsPageState extends State<WorkflowRunsPage> {
  List<Map<String, dynamic>> _runs = const [];
  bool _loading = true;

  /// 收集指令发出后的延时重拉（B-/C-M3）——dispose 取消防泄漏。
  final _collectReloadTimers = <Timer>[];

  @override
  void dispose() {
    for (final t in _collectReloadTimers) {
      t.cancel();
    }
    super.dispose();
  }

  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final app = AppStateScope.of(context);
      final res = await app.workflowRuns(widget.sessionId);
      final runs = (res is Map ? res['runs'] as List? : null) ?? const [];
      if (!mounted) return;
      // lastEventSequence 只在快照投影里（官方目录 schema 无此字段）——
      // 按 runId（回退 toolCallId）联接补进目录行，详情页才有「最新页」
      // 反推依据。
      final projection =
          app.conversationStates[widget.sessionId]?.workflowRunsList ??
          const <Map<String, dynamic>>[];
      setState(() {
        _runs = [
          for (final r in runs.whereType<Map>())
            _withProjectedLastEvent(r.cast<String, dynamic>(), projection),
        ];
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _loading = false;
        });
      }
    }
  }

  /// 目录行联接投影（投影优先；投影缺席时保留原值）。对抗审查
  /// B-/C-（2026-11-14）：演示模式批 原实现读 RPC 行的
  /// artifacts——RPC schema（transport.ts v4ConversationWorkflowRun
  /// SummarySchema.strict）根本没有该字段，artifacts 只在快照投影里，
  /// 生产环境计数恒 0、测试夹具自造字段掩盖。
  /// 修=与 lastEventSequence 同源联接投影 artifacts。
  Map<String, dynamic> _withProjectedLastEvent(
    Map<String, dynamic> run,
    List<Map<String, dynamic>> projection,
  ) {
    final joined = joinWorkflowRunProjection(
      projection,
      runId: '${run['runId'] ?? ''}',
      toolCallId: '${run['toolCallId'] ?? ''}',
    );
    if (joined == null) return run;
    final seq = (joined['lastEventSequence'] as num?)?.toInt();
    final arts = joined['artifacts'];
    return {
      ...run,
      if (seq != null) 'lastEventSequence': seq,
      // 投影 artifacts（List<Map>）；payload_guard：build 期禁裸强转。
      if (arts is List)
        'artifacts': [
          for (final a in arts)
            if (a is Map) a.cast<String, dynamic>(),
        ],
    };
  }

  @override
  Widget build(BuildContext context) {
    final hub = widget.downloadsHub;
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.background,
        surfaceTintColor: Colors.transparent,
        title: Text(hub ? tr('产物下载') : '工作流运行'),
      ),
      body: Column(
        children: [
          if (hub) _hubHeader(context),
          Expanded(
            child: _loading
                ? const Center(child: AppLoading('正在加载…'))
                : _error != null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          tr('加载失败：$_error'),
                          style: TextStyle(
                            fontSize: AppType.uiCaption,
                            color: context.colors.destructive,
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: _load,
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  )
                : _runs.isEmpty
                // 对抗审查 B-/C-M3：空态也要能下拉刷新（收集产物的首次
                // 使用主路径就是空列表）。
                ? RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      children: [
                        const SizedBox(height: 120),
                        Center(
                          child: Text(
                            '本会话没有工作流运行',
                            style: TextStyle(
                              fontSize: AppType.uiCaption,
                              color: context.colors.foregroundSubtle,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.separated(
                      key: const ValueKey('workflow-runs-list'),
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                      itemCount: _runs.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (context, i) {
                        final run = _runs[i];
                        final status = workflowRunStatusOf(
                          context,
                          '${run['status'] ?? ''}',
                        );
                        // 产物计数（演示模式批，2026-11-14 用户拍板：
                        // 清单应显示是否有产物及数量）：官方 workflowRuns 投影
                        // 自带 artifacts 元数据（热态准；CLI 冷恢复后为空——
                        // artifact-projection.ts:28 官方注释），故 N>0 才显示、
                        // 0/缺席不显示（缺席=无产物或重启后未知，宁缺勿谎，
                        // 详情页 workflowRunArtifacts 为权威）。
                        // payload_guard：build 期禁裸强转（形态漂移不崩）。
                        final artsList = run['artifacts'];
                        final artifactCount = artsList is List
                            ? artsList.length
                            : 0;
                        final label = '${run['label'] ?? ''}'.trim().isNotEmpty
                            ? '${run['label']}'
                            : _shortRunId('${run['runId'] ?? ''}');
                        return Material(
                          color: context.colors.card,
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                          child: InkWell(
                            key: ValueKey('workflow-run-${run['runId']}'),
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                            // 批C：详情页内恢复/配置会改变 run 集——返回目录
                            // 时重拉一次（否则目录停留在旧快照）。
                            onTap: () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => WorkflowRunDetailPage(
                                    sessionId: widget.sessionId,
                                    runId: '${run['runId']}',
                                    title: label,
                                    // 官方 afterSequence 缺省=从头取（最旧一页）
                                    // ——目录行已按投影联接补上 lastEventSequence，
                                    // 详情页据此反推最新页。
                                    lastEventSequence:
                                        (run['lastEventSequence'] as num?)
                                            ?.toInt(),
                                  ),
                                ),
                              );
                              if (mounted) unawaited(_load());
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              child: LayoutBuilder(
                                builder: (context, constraints) => Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            label,
                                            translate: false,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: AppType.uiBase,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                          if ('${run['failureMessage'] ?? ''}'
                                              .isNotEmpty)
                                            Text(
                                              '${run['failureMessage']}',
                                              translate: false,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: AppType.uiXs,
                                                color:
                                                    context.colors.destructive,
                                              ),
                                            )
                                          else
                                            Text.rich(
                                              TextSpan(
                                                children: [
                                                  if (artifactCount > 0) ...[
                                                    WidgetSpan(
                                                      alignment:
                                                          PlaceholderAlignment
                                                              .middle,
                                                      child: Row(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          Icon(
                                                            Icons
                                                                .folder_zip_outlined,
                                                            size: 10,
                                                            color: context
                                                                .colors
                                                                .foregroundSubtle,
                                                          ),
                                                          const SizedBox(
                                                            width: 2,
                                                          ),
                                                          Text(
                                                            // 复用既有 ^产物（N）$
                                                            // 模式（EN 界面正确翻译）。
                                                            tr(
                                                              '产物（$artifactCount）',
                                                            ),
                                                            style: TextStyle(
                                                              fontSize:
                                                                  AppType.uiXs,
                                                              color: context
                                                                  .colors
                                                                  .foregroundSubtle,
                                                            ),
                                                          ),
                                                          const SizedBox(
                                                            width: 6,
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ],
                                                  TextSpan(
                                                    text: _shortRunId(
                                                      '${run['runId'] ?? ''}',
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              style: TextStyle(
                                                fontSize: AppType.uiXs,
                                                fontFamily: 'monospace',
                                                color: context
                                                    .colors
                                                    .foregroundSubtlest,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    // 视觉补跑必修（Visual B
                                    // 像素实测）：原先 Flexible(状态) 与 Expanded(标题)
                                    // 双分把行宽对半分——状态只画约 55dp、剩余约
                                    // 87dp 全落行尾=右缘死区（时间不靠右、不同状态
                                    // 起始 x 参差、长标题提前约 10 字省略）。改=标题
                                    // 独占弹性，状态/时间为非弹性尾簇（窄屏长状态
                                    // 72dp 封顶省略，行尾贴卡片右缘）。
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 72,
                                      ),
                                      child: Text(
                                        // 修订链（官方目录=「已停止 · 已被替代」，
                                        // 72dp 放不下全串）：被替代是比「已停止」
                                        // 更关键的事实，直接以停止原因词替换状态词。
                                        workflowRunSuperseded(run)
                                            ? tr('已被替代')
                                            : status.label,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: AppType.uiCaption,
                                          color: status.color,
                                        ),
                                      ),
                                    ),
                                    // 320+1.3 英文档实测右侧
                                    // 溢出 100px——窄屏隐藏相对时间（次要信息，
                                    // 官方桌面窄侧栏也只留状态）。
                                    if (constraints.maxWidth >= 300) ...[
                                      const SizedBox(width: 6),
                                      Text(
                                        _relTime(
                                          (run['updatedAt'] as num?)?.toInt(),
                                        ),
                                        style: TextStyle(
                                          fontSize: AppType.uiXs,
                                          color:
                                              context.colors.foregroundSubtlest,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  /// 产物下载页头（早前批次）：指引 + 收集产物入口。
  Widget _hubHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: context.colors.card,
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.file_download_outlined,
                  size: 16,
                  color: context.colors.foregroundSubtle,
                ),
                const SizedBox(width: 6),
                // 对抗审查 B-/：EN 长标题 320dp 溢出——Expanded
                // 弹性+单行省略。
                Expanded(
                  child: Text(
                    tr('如何下载会话中的文件'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppType.uiSm,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              tr(
                '会话生成的文件（含图片 / PDF / 表格）需先发布为工作流产物才能下载：点「收集产物」让智能体整理本回合文件；已发布的产物在下方运行里点开，行尾即可分享保存。',
              ),
              style: TextStyle(
                fontSize: AppType.uiCaption,
                height: 1.5,
                color: context.colors.foregroundSubtle,
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey('hub-collect-button'),
                icon: const Icon(Icons.download, size: 18),
                label: Text(tr('收集产物')),
                // 对抗审查 B-/C-：readOnly 子代理下钻会话不可发送
                //（onCollectPrompt=null→禁用；此前 null 只是 no-op 可点）。
                onPressed: widget.onCollectPrompt == null
                    ? null
                    : () async {
                        final onSend = widget.onCollectPrompt!;
                        final ok = await showCollectArtifactsPrompt(
                          context,
                          onSend: onSend,
                        );
                        if (!mounted || !context.mounted) return;
                        if (!ok) {
                          // 对抗审查 B-/C-M2：_sending 在飞/发送失败
                          // 此前静默丢——给出明确反馈。
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(tr('未能发送（会话正忙或发送失败），请稍后再试')),
                            ),
                          );
                          return;
                        }
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(tr('已发送收集指令，产物就绪后会出现在下方'))),
                        );
                        // 对抗审查 B-/C-M3：发送后页面从不刷新——延时
                        // 两次自动重拉覆盖 agent 编排-提交窗口。可取消
                        // Timer（页面退出即弃——widget 测试 pending timer
                        // 断言同样要求）。
                        for (final t in _collectReloadTimers) {
                          t.cancel();
                        }
                        _collectReloadTimers
                          ..clear()
                          ..addAll([
                            Timer(const Duration(seconds: 3), () {
                              if (mounted) _load();
                            }),
                            Timer(const Duration(seconds: 10), () {
                              if (mounted) _load();
                            }),
                          ]);
                      },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// run 详情页：摘要 + 事件时间线 + 产物清单（内容产物点开分块读取文本
/// 预览；html 走 HtmlPreviewPage 本地渲染）。
class WorkflowRunDetailPage extends StatefulWidget {
  final String sessionId;
  final String runId;
  final String title;

  /// 投影的最后事件序号（用于反推事件「最新一页」；目录/run 卡入口
  /// 从快照 workflowRuns 投影联接传入）。
  final int? lastEventSequence;
  const WorkflowRunDetailPage({
    super.key,
    required this.sessionId,
    required this.runId,
    required this.title,
    this.lastEventSequence,
  });

  @override
  State<WorkflowRunDetailPage> createState() => _WorkflowRunDetailPageState();
}

class _WorkflowRunDetailPageState extends State<WorkflowRunDetailPage> {
  /// 官方事件页上界（条数）：CLI 侧钳 ≤500，字节上界更小。
  static const _eventsPageSize = 500;

  /// 首载自动追平的最大页数（防异常 hasMore 无限翻页）。
  static const _eventsMaxPages = 10;

  List<Map<String, dynamic>> _events = const [];
  List<Map<String, dynamic>> _artifacts = const [];

  /// 审查轮2 ：加载代际——恢复/配置成功触发的 _load 与在途
  /// 「加载更多」并发时，旧代结果不得覆盖/混入新窗口（事件重复渲染）。
  int _loadEpoch = 0;
  bool _loading = true;
  bool _eventsBusy = false;
  bool _eventsHasMore = false;
  String? _eventsMoreError;
  String? _error;

  /// 批C：恢复/配置动作在途（防双发）。
  bool _actionBusy = false;

  /// 投影的最后事件序号（快照 workflowRuns 投影；目录/run 卡入口会传，
  /// 没传时首载再从投影按 runId 回捞——官方目录 schema 无此字段）。
  int? _lastEventSequence;

  @override
  void initState() {
    super.initState();
    _lastEventSequence = widget.lastEventSequence;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  /// 反推「最新一页」的依据（投影联接优先——审查轮2 ：resume 后同
  /// runId journal 延续，构造时传入的旧序号恒短路会让追平目标陈旧；
  /// 投影不可解析（纯冷查询）才回退显式传入值）。
  int? _resolveLastEventSequence(AppState app) {
    final runs =
        app.conversationStates[widget.sessionId]?.workflowRunsList ??
        const <Map<String, dynamic>>[];
    final joined = joinWorkflowRunProjection(runs, runId: widget.runId);
    final projected = (joined?['lastEventSequence'] as num?)?.toInt();
    if (projected != null) return projected;
    return widget.lastEventSequence;
  }

  Future<({List<Map<String, dynamic>> events, bool hasMore})> _fetchEventsPage(
    AppState app,
    int? afterSequence,
  ) async {
    final res = await app.workflowRunEvents(
      widget.sessionId,
      widget.runId,
      afterSequence: afterSequence,
    );
    final map = res is Map ? res : const {};
    return (
      events: [
        for (final e in (map['events'] as List? ?? const []))
          if (e is Map) e.cast<String, dynamic>(),
      ],
      hasMore: map['hasMore'] == true,
    );
  }

  /// 事件升序归一（官方 journal 升序；展示层 reversed=最新在前）；
  /// 同 sequence 去重（双保险：旧代 loadMore 迟到结果可能携带与新
  /// 窗口重叠的区间）。
  List<Map<String, dynamic>> _sorted(List<Map<String, dynamic>> events) {
    final bySeq = <int, Map<String, dynamic>>{};
    for (final e in events) {
      final seq = (e['sequence'] as num?)?.toInt() ?? 0;
      bySeq[seq] = e;
    }
    final out = bySeq.values.toList();
    out.sort(
      (a, b) => ((a['sequence'] as num?)?.toInt() ?? 0).compareTo(
        (b['sequence'] as num?)?.toInt() ?? 0,
      ),
    );
    return out;
  }

  /// 首载追平：有投影序号时从「最后序号-页大小」反推窗口，逐页翻到
  /// events.last.sequence >= lastEventSequence 或 hasMore=false 为止
  ///（容纳字节上界导致的短页）；无投影序号=官方语义从头取最早一页。
  /// 页数上限只影响本次自动翻页，余量交「加载更多」。
  Future<({List<Map<String, dynamic>> events, bool hasMore})>
  _fetchEventsCatchingUp(AppState app, int? lastSequence) async {
    final events = <Map<String, dynamic>>[];
    var afterSequence = lastSequence == null
        ? null
        : lastSequence > _eventsPageSize
        ? lastSequence - _eventsPageSize
        : 0;
    var hasMore = false;
    for (var page = 0; page < _eventsMaxPages; page++) {
      final fetched = await _fetchEventsPage(app, afterSequence);
      events.addAll(fetched.events);
      hasMore = fetched.hasMore;
      if (!hasMore) break;
      // 无投影序号：只取最早一页，更晚事件交按钮（不静默扫全量）。
      if (lastSequence == null) break;
      // 游标=本页最大序号（官方 journal 升序；取 max 防乱序页回退死循环）。
      var tailSequence = 0;
      for (final e in fetched.events) {
        final s = (e['sequence'] as num?)?.toInt() ?? 0;
        if (s > tailSequence) tailSequence = s;
      }
      if (tailSequence == 0 || tailSequence >= lastSequence) break;
      afterSequence = tailSequence;
    }
    return (events: _sorted(events), hasMore: hasMore);
  }

  Future<void> _load() async {
    final app = AppStateScope.of(context);
    final epoch = ++_loadEpoch;
    setState(() {
      _loading = true;
      _error = null;
      _eventsMoreError = null;
    });
    final lastSequence = _resolveLastEventSequence(app);
    _lastEventSequence = lastSequence;
    try {
      // 两路只读查询并行（事件追平与产物清单无依赖）。
      final results = await Future.wait<dynamic>([
        _fetchEventsCatchingUp(app, lastSequence),
        app.workflowRunArtifacts(widget.sessionId, widget.runId),
      ]);
      if (!mounted || epoch != _loadEpoch) return;
      final page =
          results[0] as ({List<Map<String, dynamic>> events, bool hasMore});
      setState(() {
        _events = page.events;
        _eventsHasMore = page.hasMore;
        _artifacts =
            ((results[1] is Map ? results[1]['artifacts'] as List? : null) ??
                    const [])
                .whereType<Map>()
                .map((e) => e.cast<String, dynamic>())
                .toList();
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _loading = false;
        });
      }
    }
  }

  /// 「加载更多」：从已加载末条继续向后翻（每次一页）；失败保留现有
  /// 时间线，错误内联在页脚。
  Future<void> _loadMoreEvents() async {
    if (_eventsBusy) return;
    final app = AppStateScope.of(context);
    final epoch = _loadEpoch;
    final after = _events.isEmpty
        ? 0
        : ((_events.last['sequence'] as num?)?.toInt() ?? 0);
    setState(() {
      _eventsBusy = true;
      _eventsMoreError = null;
    });
    try {
      final fetched = await _fetchEventsPage(app, after);
      if (!mounted || epoch != _loadEpoch) {
        // 旧代 loadMore：不覆盖新窗口（_eventsHasMore 尤其）。
        if (mounted) setState(() => _eventsBusy = false);
        return;
      }
      setState(() {
        _events = _sorted([..._events, ...fetched.events]);
        _eventsHasMore = fetched.hasMore;
        _eventsBusy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _eventsBusy = false;
        _eventsMoreError = '$e';
      });
    }
  }

  /// 事件标题的诚实口径：追平（到顶）才敢说「最新」；有投影序号但没有
  /// 更晚事件=最新；无投影序号=官方从头取，只能称「最早」。
  /// 追平档复用既有可翻译标题形态（custom_l10n 的
  /// `^事件（最新 (\d+) 条）$` 模式），英文界面不裸露中文。
  /// 修订链血缘头（supersededBy/resumedFrom；官方详情页对位=
  /// WorkflowRunSidePaneSections.tsx:137-140「已被替代，后继 run」/
  /// 「调整自 run」）：投影联接权威 run，联接不上（纯冷查询、CLI 重启
  /// 后投影为空）不硬凑。目标 run 在投影里可解析时整行可点，直达其
  /// 详情页（官方 E2E 同款可达性）。
  List<Widget> _lineageHeader(BuildContext context) {
    final runs =
        AppStateScope.of(context)
            .conversationStates[widget.sessionId]
            ?.workflowRunsList ??
        const <Map<String, dynamic>>[];
    final run = joinWorkflowRunProjection(runs, runId: widget.runId);
    final supersededBy = '${run?['supersededBy'] ?? ''}';
    final resumedFrom = '${run?['resumedFrom'] ?? ''}';
    if (supersededBy.isEmpty && resumedFrom.isEmpty) return const [];

    Widget lineageRow({
      required String role,
      required String text,
      required String targetRunId,
    }) {
      // 自引用（畸形投影）不给可点跳转——防无限叠同 runId 详情页。
      final target = targetRunId == widget.runId
          ? null
          : joinWorkflowRunProjection(runs, runId: targetRunId);
      final resolvable = target != null;
      final targetLabel = resolvable ? '${target['label'] ?? ''}' : '';
      final title = targetLabel.trim().isNotEmpty
          ? targetLabel
          : _shortRunId(targetRunId);
      return Padding(
        // 键含角色+目标 runId（含角色防两行指向同一目标时重复
        // ValueKey 断言——早前批次）。
        key: ValueKey('workflow-lineage-$role-$targetRunId'),
        padding: const EdgeInsets.only(top: 4),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          onTap: resolvable
              ? () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => WorkflowRunDetailPage(
                      sessionId: widget.sessionId,
                      runId: targetRunId,
                      title: title,
                      // 守卫读取（早前批次 ：裸 as num? 遇 String 数字
                      // 形态点击抛 TypeError）。
                      lastEventSequence: intOf(target['lastEventSequence']),
                    ),
                  ),
                )
              : null,
          child: Row(
            children: [
              Icon(
                Icons.subdirectory_arrow_right,
                size: 14,
                color: context.colors.foregroundSubtle,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  // 不加 translate:false——中文前缀+runId 由
                  // `^已被替代，后继 run (.+)$` / `^调整自 run (.+)$`
                  // 模式整体转英文。
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.uiCaption,
                    fontFamily: 'monospace',
                    color: resolvable
                        ? context.colors.foregroundSubtle
                        : context.colors.foregroundSubtlest,
                  ),
                ),
              ),
              if (resolvable)
                Icon(
                  Icons.chevron_right,
                  size: 14,
                  color: context.colors.foregroundSubtlest,
                ),
            ],
          ),
        ),
      );
    }

    return [
      Padding(
        key: const ValueKey('workflow-lineage-card'),
        padding: const EdgeInsets.only(bottom: 10),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: BoxDecoration(
            color: context.colors.card,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            border: Border.all(color: context.colors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (supersededBy.isNotEmpty)
                lineageRow(
                  role: 'supersededBy',
                  text: '已被替代，后继 run $supersededBy',
                  targetRunId: supersededBy,
                ),
              if (resumedFrom.isNotEmpty)
                lineageRow(
                  role: 'resumedFrom',
                  text: '调整自 run $resumedFrom',
                  targetRunId: resumedFrom,
                ),
            ],
          ),
        ),
      ),
    ];
  }

  /// 事件标题的诚实口径：追平（到顶）才敢说「最新」；有投影序号但没有
  /// 更晚事件=最新；无投影序号=官方从头取，只能称「最早」。
  /// 追平档复用既有可翻译标题形态（custom_l10n 的
  /// `^事件（最新 (\d+) 条）$` 模式），英文界面不裸露中文。
  String get _eventsTitle {
    final count = _events.length;
    if (_lastEventSequence == null) {
      return _eventsHasMore ? '最早 $count 条 · 仍有更晚事件未加载' : '最早 $count 条';
    }
    if (!_eventsHasMore) return '事件（最新 $count 条）';
    final newest = _events.isEmpty
        ? null
        : (_events.last['sequence'] as num?)?.toInt();
    return '已加载至 #${newest ?? 0} · 更晚事件未加载';
  }

  /// 看板四类无内容字节（官方注释明示），不可 ArtifactRead。
  bool _artifactReadable(Map<String, dynamic> a) {
    const dashboards = {'chart', 'table', 'metrics', 'board'};
    final kind = '${a['kind'] ?? ''}';
    return kind.isEmpty || !dashboards.contains(kind);
  }

  /// 内容产物分块读取（≤512KiB/块；文本类拼到 8 块止，防超长拖垮 UI）。
  /// ：①行内 busy 防重入（此前可双击叠推两个
  /// 预览页）；②块间字节缓冲——512KiB 边界可能切在多字节字符中间，逐
  /// 块独立 decode 会各出一个替换符；③8 块截断不再静默（预览页顶部
  /// 明示"内容过长已截断"）。
  bool _artifactBusy = false;
  Future<void> _openArtifact(Map<String, dynamic> artifact) async {
    if (_artifactBusy) return;
    final app = AppStateScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _artifactBusy = true);
    try {
      final r = await readArtifactBlocks(
        name: '${artifact['title'] ?? artifact['id']}',
        read: ({required int offset, required int blockLimit}) =>
            app.workflowRunArtifactRead(
              widget.sessionId,
              widget.runId,
              '${artifact['id']}',
              version: (artifact['version'] as num?)?.toInt() ?? 1,
              offset: offset,
              limit: 512 * 1024,
            ),
      );
      if (r.oversized) {
        if (!mounted) return;
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              r.isPdf
                  ? tr('PDF 过大（超过 16MB），请点右侧分享按钮保存到手机打开')
                  : tr('图片过大（超过 16MB），暂不支持预览'),
            ),
          ),
        );
        return;
      }
      final bytes = r.bytes;
      final truncated = r.truncated;
      final isImage = r.isImage;
      final isPdf = r.isPdf;
      if (!mounted) return;
      final name = '${artifact['title'] ?? artifact['id']}';
      if (isImage) {
        if (bytes.isEmpty) {
          messenger.showSnackBar(const SnackBar(content: Text('该产物没有可读的内容')));
          return;
        }
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ArtifactImagePage(
              title: name,
              bytes: Uint8List.fromList(bytes),
            ),
          ),
        );
        return;
      }
      if (isPdf) {
        if (bytes.isEmpty) {
          messenger.showSnackBar(const SnackBar(content: Text('该产物没有可读的内容')));
          return;
        }
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ZpCapabilities.supportsInAppPdfPreview
                ? ArtifactPdfPage(
                    title: name,
                    bytes: Uint8List.fromList(bytes),
                  )
                : BinaryArtifactPage(
                    title: name,
                    bytes: Uint8List.fromList(bytes),
                    truncated: truncated,
                  ),
          ),
        );
        return;
      }
      // 二进制产物（xlsx/pptx/pdf/zip 等，2026-11-14 验收：此前被当
      // 文本渲染成满屏乱码、用户以为报错）→ 体面的不支持预览页（带
      // 分享出口，bytes 完整在手）。
      if (looksBinaryContent(bytes)) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => BinaryArtifactPage(
              title: name,
              bytes: Uint8List.fromList(bytes),
              truncated: truncated,
            ),
          ),
        );
        return;
      }
      final text = utf8.decode(bytes, allowMalformed: true);
      if (text.isEmpty) {
        messenger.showSnackBar(const SnackBar(content: Text('该产物没有可读的文本内容')));
        return;
      }
      final displayName = truncated
          ? '$name${l10nParens(tr('内容过长已截断'))}'
          : name;
      // 截断标记透传 html 预览页（A-M3/B-：半份 html 不给分享）；
      // 落盘文件名与显示标题解耦（截断标记不进文件名）。
      // 早前批次：截断的预览不是完整文件——文本页分享入口仅在
      // 未截断时给出（完整内容走产物行分享入口回源拉全量）。
      // html 嗅探正则锚定文首（此前 `|` 优先
      // 级让正文任意位置的 <html 字样也会误进 WebView）。
      if (RegExp(
        r'^\s*(<!doctype html|<html)',
        caseSensitive: false,
      ).hasMatch(text)) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => HtmlPreviewPage(
              title: displayName,
              htmlContent: text,
              truncated: truncated,
              fileName: name,
            ),
          ),
        );
      } else {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => _ArtifactTextPage(
              title: displayName,
              fileName: name,
              content: text,
              truncated: truncated,
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(SnackBar(content: Text('读取产物失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _artifactBusy = false);
    }
  }

  /// 产物行「分享」（早前批次）：回源全量拉取（进度弹窗可取消）
  /// → 系统分享面板（方案 A：私有目录+分享，零存储权限）。独立 busy
  /// 防弹窗弹出前双击叠弹。
  bool _shareBusy = false;
  Future<void> _shareArtifact(Map<String, dynamic> artifact) async {
    if (_shareBusy) return;
    _shareBusy = true;
    try {
      final app = AppStateScope.of(context);
      await shareArtifactRemotely(
        context,
        displayName: '${artifact['title'] ?? artifact['id']}',
        read: (offset) => app.workflowRunArtifactRead(
          widget.sessionId,
          widget.runId,
          '${artifact['id']}',
          version: (artifact['version'] as num?)?.toInt() ?? 1,
          offset: offset,
          limit: kArtifactShareBlockBytes,
        ),
      );
    } finally {
      _shareBusy = false;
    }
  }

  /// 投影可解析的当前 run（批C动作区数据源；纯冷查询/CLI 重启后投影为
  /// 空时不硬凑——血缘行同口径）。
  Map<String, dynamic>? _projectionRun(AppState app) =>
      joinWorkflowRunProjection(
        app.conversationStates[widget.sessionId]?.workflowRunsList ??
            const <Map<String, dynamic>>[],
        runId: widget.runId,
      );

  /// 批C：run 动作区——resumable（run 摘要官方位）出「恢复」；运行中出
  /// 「配置」（amend 修订=新 run 停旧 run）。投影缺席=零占位。
  Widget? _runActionHeader(BuildContext context) {
    final run = _projectionRun(AppStateScope.of(context));
    if (run == null) return null;
    final resumable = run['resumable'] == true;
    final running = '${run['status'] ?? ''}' == 'running';
    if (!resumable && !running) return null;
    return Padding(
      key: const ValueKey('workflow-run-actions'),
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          if (resumable) ...[
            OutlinedButton.icon(
              key: const ValueKey('workflow-run-resume'),
              onPressed: _actionBusy ? null : () => unawaited(_resumeRun(run)),
              icon: const Icon(Icons.play_arrow_outlined, size: 16),
              label: Text(tr('恢复')),
            ),
            if (running) const SizedBox(width: 8),
          ],
          if (running)
            OutlinedButton.icon(
              key: const ValueKey('workflow-run-config'),
              onPressed: _actionBusy
                  ? null
                  : () => unawaited(_openAmendSheet()),
              icon: const Icon(Icons.tune_outlined, size: 16),
              label: Text(tr('配置')),
            ),
        ],
      ),
    );
  }

  /// 恢复（批C）：name 传 run label 喂恢复后完成通知主题（官方语义——
  /// 桌面重启后原 CreateWorkflow input 不可得）；accepted/duplicate 即
  /// 成功；failed 按词表人话（capabilityUnsupported/7 词表）。
  Future<void> _resumeRun(Map<String, dynamic> run) async {
    setState(() => _actionBusy = true);
    try {
      final app = AppStateScope.of(context);
      // name 喂恢复后完成通知主题：目录行传入的 title 即 run label（空
      // label 时为短 id 兜底——传 id 作通知主题无害）。
      final name = widget.title.trim().isEmpty ? null : widget.title.trim();
      final res = await app.resumeWorkflowRun(
        widget.sessionId,
        widget.runId,
        name: name,
      );
      if (!mounted) return;
      final status = res is Map ? '${res['status'] ?? ''}' : '';
      if (status == 'accepted' || status == 'duplicate') {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 3),
            content: Text(tr('已发起恢复，新事件稍后出现在时间线')),
          ),
        );
        unawaited(_load());
      } else {
        final reason = res is Map ? '${res['reasonCode'] ?? ''}' : '';
        final message = res is Map ? '${res['message'] ?? ''}' : '';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 4),
            content: Text(workflowCommandFaultText(reason, message)),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 4),
            content: Text('恢复失败：$e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  /// 配置弹层（批C）：保存成功后重拉时间线拿新代事件（amend=新 run）。
  Future<void> _openAmendSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _AmendRunSettingsSheet(
        sessionId: widget.sessionId,
        workId: widget.runId,
      ),
    );
    if (mounted) unawaited(_load());
  }

  /// 并行工作流阶段/执行体/失败与未列出节点紧凑概览卡（缺字段或旧桌面
  /// 零占位；失败仅作状态呈现，不新增重试也不改 resumable 门控）。
  Widget? _parallelSummaryCard(BuildContext context) {
    final run = _projectionRun(AppStateScope.of(context));
    final summary = extractWorkflowRunParallelSummary(run);
    if (summary == null) return null;
    final c = context.colors;

    Widget pill({
      required Key key,
      required String label,
      required Color fg,
      required Color bg,
    }) => Container(
      key: key,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Text(
        label,
        translate: false,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: AppType.uiXs,
          fontWeight: FontWeight.w500,
          color: fg,
        ),
      ),
    );

    final showPhaseRows =
        summary.phases.length > 1 ||
        (summary.phases.length == 1 &&
            summary.phases.first.phaseName != null &&
            summary.phases.first.phaseName != summary.currentPhase);

    return Padding(
      key: const ValueKey('workflow-parallel-summary'),
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: Border.all(color: c.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.hub_outlined,
                    size: 15,
                    color: c.foregroundSubtle,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    summary.currentPhase != null
                        ? '${tr('当前阶段：')}${summary.currentPhase}'
                        : tr('并行阶段概览'),
                    translate: false,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppType.uiCaption,
                      fontWeight: FontWeight.w600,
                      color: c.foreground,
                    ),
                  ),
                ),
              ],
            ),
            if (summary.hasActorCounts ||
                summary.actorsFailed > 0 ||
                summary.nodesUnlisted > 0 ||
                summary.nodesUnlistedSettled > 0) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (summary.hasActorCounts)
                    pill(
                      key: const ValueKey('workflow-summary-actors'),
                      label:
                          '${tr('执行体')} ${summary.actorsSettled}/${summary.actorsTotal}',
                      fg: c.foregroundSubtle,
                      bg: c.foregroundSubtlest.withValues(alpha: 0.12),
                    ),
                  if (summary.actorsFailed > 0)
                    pill(
                      key: const ValueKey('workflow-summary-failed'),
                      label: '${tr('失败')} ${summary.actorsFailed}',
                      fg: c.destructive,
                      bg: c.destructive.withValues(alpha: 0.12),
                    ),
                  if (summary.nodesUnlisted > 0 ||
                      summary.nodesUnlistedSettled > 0)
                    pill(
                      key: const ValueKey('workflow-summary-unlisted-nodes'),
                      label:
                          (summary.nodesUnlisted > 0 &&
                              summary.nodesUnlistedSettled > 0)
                          ? '${tr('未列出节点')} ${summary.nodesUnlistedSettled}/${summary.nodesUnlisted}'
                          : '${tr('未列出节点')} ${summary.nodesUnlisted > 0 ? summary.nodesUnlisted : summary.nodesUnlistedSettled}',
                      fg: c.foregroundSubtle,
                      bg: c.foregroundSubtlest.withValues(alpha: 0.12),
                    ),
                ],
              ),
            ],
            if (showPhaseRows) ...[
              const SizedBox(height: 8),
              Divider(height: 1, color: c.border),
              const SizedBox(height: 6),
              for (final p in summary.phases) ...[
                Builder(
                  builder: (_) {
                    final isCurrent =
                        summary.currentPhase != null &&
                        p.phaseName == summary.currentPhase;
                    final countText = p.actors > 0
                        ? '${p.settled}/${p.actors}'
                        : '${tr('节点')} ${p.nodesSettled}';
                    return Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Row(
                        children: [
                          if (isCurrent) ...[
                            Container(
                              width: 5,
                              height: 5,
                              decoration: BoxDecoration(
                                color: c.brandAccent,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          Expanded(
                            child: Text(
                              p.phaseName ?? tr('未命名阶段'),
                              translate: false,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: AppType.uiXs,
                                fontWeight: isCurrent
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: isCurrent
                                    ? c.foreground
                                    : c.foregroundSubtle,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            countText,
                            translate: false,
                            style: TextStyle(
                              fontSize: AppType.uiXs,
                              fontFamily: 'monospace',
                              color: isCurrent
                                  ? c.foreground
                                  : c.foregroundSubtle,
                            ),
                          ),
                          if (p.failed > 0) ...[
                            const SizedBox(width: 6),
                            Text(
                              '${tr('失败')} ${p.failed}',
                              translate: false,
                              style: TextStyle(
                                fontSize: AppType.uiXs,
                                fontWeight: FontWeight.w500,
                                color: c.destructive,
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final convState =
        AppStateScope.of(context).conversationStates[widget.sessionId];
    Widget buildProjectionHeaders(BuildContext ctx) {
      final actionHeader = _runActionHeader(ctx);
      final lineage = _lineageHeader(ctx);
      final parallelSummary = _parallelSummaryCard(ctx);
      if (actionHeader == null && lineage.isEmpty && parallelSummary == null) {
        return const SizedBox.shrink();
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 批C：恢复/配置动作区（投影缺席零占位）。
          if (actionHeader != null) actionHeader,
          // 修订链血缘（supersededBy/resumedFrom；无血缘时零占位）。
          ...lineage,
          // 并行工作流阶段计数与失败汇总（缺字段零占位）。
          if (parallelSummary != null) parallelSummary,
        ],
      );
    }

    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.background,
        surfaceTintColor: Colors.transparent,
        title: Text(
          widget.title,
          translate: false,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: _loading
          ? const Center(child: AppLoading('正在加载…'))
          : _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    tr('加载失败：$_error'),
                    style: TextStyle(
                      fontSize: AppType.uiCaption,
                      color: context.colors.destructive,
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: _load, child: const Text('重试')),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
              children: [
                if (convState != null)
                  ListenableBuilder(
                    listenable: convState,
                    builder: (ctx, _) => buildProjectionHeaders(ctx),
                  )
                else
                  buildProjectionHeaders(context),
                if (_events.isNotEmpty) ...[
                  Text(
                    _eventsTitle,
                    style: TextStyle(
                      fontSize: AppType.uiSm,
                      fontWeight: FontWeight.w600,
                      color: context.colors.foregroundSubtle,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (final e in _events.reversed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '#${e['sequence']}',
                            style: TextStyle(
                              fontSize: AppType.uiXs,
                              fontFamily: 'monospace',
                              color: context.colors.foregroundSubtlest,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${e['type']}'
                              '${e['truncated'] == true ? tr('（已截断）') : ''}',
                              style: const TextStyle(
                                fontSize: AppType.uiCaption,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  // 未追平：手动续页（失败内联，不顶掉已在屏时间线）。
                  if (_eventsMoreError != null)
                    Padding(
                      key: const ValueKey('workflow-events-more-error'),
                      padding: const EdgeInsets.only(top: 2),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '加载更多失败：$_eventsMoreError',
                              style: TextStyle(
                                fontSize: AppType.uiXs,
                                color: context.colors.destructive,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: _eventsBusy ? null : _loadMoreEvents,
                            child: Text(tr('重试')),
                          ),
                        ],
                      ),
                    ),
                  if (_eventsHasMore)
                    Center(
                      child: TextButton(
                        key: const ValueKey('workflow-events-load-more'),
                        onPressed: _eventsBusy ? null : _loadMoreEvents,
                        child: Text(_eventsBusy ? '加载中…' : '加载更多'),
                      ),
                    ),
                ],
                if (_artifacts.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    '产物（${_artifacts.length}）',
                    style: TextStyle(
                      fontSize: AppType.uiSm,
                      fontWeight: FontWeight.w600,
                      color: context.colors.foregroundSubtle,
                    ),
                  ),
                  const SizedBox(height: 6),
                  // （视觉走查）：产物卡此前零间距叠放+行高
                  // 39.7（低于 44 触控/可读下限），两张卡像一整块。
                  // 修=相邻卡 6dp 间距 + 卡内容 minHeight 44（行高抬到
                  // ≥44，图标/字号不变）。
                  for (var ai = 0; ai < _artifacts.length; ai++)
                    Padding(
                      padding: EdgeInsets.only(top: ai == 0 ? 0 : 6),
                      child: Builder(
                        builder: (_) {
                          final a = _artifacts[ai];
                          return Material(
                            color: context.colors.card,
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                            child: InkWell(
                              key: ValueKey('workflow-artifact-${a['id']}'),
                              borderRadius: BorderRadius.circular(AppRadius.sm),
                              // （2026-11-08 拍板）：内容产物=分块字节读取；
                              // 看板四类（chart/table/metrics/board）=数据页渲染
                              //（workflowRunArtifactData + spec 宽松解析）。
                              onTap: _artifactReadable(a)
                                  ? () => _openArtifact(a)
                                  : () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => WorkflowDashboardPage(
                                          sessionId: widget.sessionId,
                                          runId: widget.runId,
                                          artifact: a,
                                        ),
                                      ),
                                    ),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: 44,
                                ),
                                child: Padding(
                                  // 行垂直 padding 归零（视觉走查 artifact-
                                  // share-1：分享按钮 44dp 盒若叠加 10dp
                                  // padding 会把卡撑到 60dp、同列表行高不一；
                                  // 文本行由 minHeight 44 兜底居中，观感不变）。
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.description_outlined,
                                        size: 16,
                                        color: context.colors.foregroundSubtle,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '${a['title'] ?? a['id']}',
                                          translate: false,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: AppType.uiCaption,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                      // 分享入口（早前批次）：仅内容
                                      // 产物——看板四类无内容字节可下。M3 默认
                                      // 盒 40×40 须显式收缩到 44dp 且 shrinkWrap
                                      // （constraints 参数在 M3 下不生效——
                                      // 视觉走查像素实证）。
                                      if (_artifactReadable(a))
                                        IconButton(
                                          key: ValueKey(
                                            'workflow-artifact-share-${a['id']}',
                                          ),
                                          icon: const Icon(
                                            Icons.ios_share,
                                            size: 18,
                                          ),
                                          tooltip: tr('分享'),
                                          style: IconButton.styleFrom(
                                            minimumSize: const Size(44, 44),
                                            padding: EdgeInsets.zero,
                                            tapTargetSize: MaterialTapTargetSize
                                                .shrinkWrap,
                                          ),
                                          onPressed: () => _shareArtifact(a),
                                        ),
                                      Text(
                                        '${a['kind']} · v${a['version'] ?? 1}',
                                        style: TextStyle(
                                          fontSize: AppType.uiXs,
                                          color:
                                              context.colors.foregroundSubtlest,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
                if (_events.isEmpty && _artifacts.isEmpty)
                  Center(
                    child: Text(
                      '该运行没有事件与产物记录',
                      style: TextStyle(
                        fontSize: AppType.uiCaption,
                        color: context.colors.foregroundSubtle,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// 简单文本产物页（等宽只读）。[truncated]=内容超出 8 块预览上限被
/// 截断——此时不给分享入口（半份内容不是完整文件，要分享走产物行
/// 回源全量；早前批次）。
class _ArtifactTextPage extends StatelessWidget {
  final String title;
  final String fileName;
  final String content;
  final bool truncated;
  const _ArtifactTextPage({
    required this.title,
    required this.fileName,
    required this.content,
    this.truncated = false,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.background,
        surfaceTintColor: Colors.transparent,
        title: Text(
          title,
          translate: false,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (!truncated)
            IconButton(
              key: const ValueKey('artifact-text-share'),
              icon: const Icon(Icons.ios_share, size: 20),
              tooltip: tr('分享'),
              onPressed: () =>
                  shareBytesAsFile(context, fileName, utf8.encode(content)),
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: SelectableText(
          content,
          style: const TextStyle(
            fontSize: AppType.uiCaption,
            fontFamily: 'monospace',
            height: 1.5,
          ),
        ),
      ),
    );
  }
}

/// 图片产物预览页：入口已限 16MiB；解码降采样 2048px
/// 防大图位图尖峰；双指缩放平移；解码期 spinner 占位（大图分块读+解码
/// 有可感窗口，不留空白画布）；图片套 1px borderFaint 防白底产物与画布
/// 零边界；解码失败人话降级（SVG 被扩展名拦在入口，此处兜底罕见格式与
/// 损坏数据）。AppBar 走全库标准（实体面+1px hairline）。
class ArtifactImagePage extends StatelessWidget {
  final String title;
  final Uint8List bytes;

  const ArtifactImagePage({
    super.key,
    required this.title,
    required this.bytes,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        title: Text(
          title,
          translate: false,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        // 入口已限 16MiB 且超限被拦——bytes 即完整文件，直分享。
        actions: [
          IconButton(
            key: const ValueKey('artifact-image-share'),
            icon: const Icon(Icons.ios_share, size: 20),
            tooltip: tr('分享'),
            onPressed: () => shareBytesAsFile(context, title, bytes),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: context.colors.border),
        ),
      ),
      body: InteractiveViewer(
        maxScale: 8,
        child: Center(
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.sm),
              border: Border.all(color: context.colors.borderFaint),
            ),
            padding: const EdgeInsets.all(2),
            child: Image.memory(
              bytes,
              cacheWidth: 2048,
              fit: BoxFit.contain,
              frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                if (wasSynchronouslyLoaded || frame != null) return child;
                return const SizedBox(
                  width: 56,
                  height: 56,
                  child: Center(
                    child: SizedBox(
                      width: 28,
                      height: 28,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                );
              },
              errorBuilder: (context, error, stackTrace) => Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  tr('图片解码失败：该格式不受支持'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AppType.uiCaption,
                    color: context.colors.foregroundSubtle,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ 闲时任务卡

/// OffPeakCreate 工具行输出摘要（官方 readOffPeakCreateTaskOutputSummary
/// 语义：output 可为 JSON 字符串；{task:{…}} 或平铺；缺 offPeakTaskId=
/// 无效回退普通工具行）。
class OffPeakCreateSummary {
  const OffPeakCreateSummary({
    required this.offPeakTaskId,
    this.title,
    this.status,
    this.queuePosition,
  });
  final String offPeakTaskId;
  final String? title;
  final String? status;
  final int? queuePosition;
}

OffPeakCreateSummary? offPeakCreateSummary(Map<String, dynamic> row) {
  dynamic candidate = row['output'];
  if (candidate is String) {
    try {
      candidate = jsonDecode(candidate);
    } catch (_) {
      return null;
    }
  }
  if (candidate is! Map) return null;
  final task = candidate['task'] is Map ? candidate['task']! as Map : candidate;
  final id = '${task['offPeakTaskId'] ?? ''}'.trim();
  if (id.isEmpty) return null;
  final title = '${task['title'] ?? ''}'.trim();
  final status = '${task['status'] ?? ''}'.trim();
  final pos = (task['queuePosition'] as num?)?.toInt();
  return OffPeakCreateSummary(
    offPeakTaskId: id,
    title: title.isEmpty ? null : title,
    status: status.isEmpty ? null : status,
    queuePosition: pos != null && pos > 0 ? pos : null,
  );
}

/// 闲时任务卡（官方 offpeak-create.tsx 对位：标题+「已加入闲时队列
/// （第 N 位）/已加入闲时队列 · 运行在当前会话」状态行）。
class OffPeakTaskCard extends StatelessWidget {
  final Map<String, dynamic> row;
  const OffPeakTaskCard({super.key, required this.row});

  @override
  Widget build(BuildContext context) {
    final s = offPeakCreateSummary(row);
    if (s == null) return const SizedBox.shrink();
    final queueLine = s.queuePosition != null
        ? '已加入闲时队列（第 ${s.queuePosition} 位）'
        : '已加入闲时队列';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: context.colors.card,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: Border.all(color: context.colors.border),
        ),
        child: Row(
          children: [
            Icon(
              Icons.schedule_outlined,
              size: 18,
              color: context.colors.brandAccent,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.title ?? tr('闲时任务'),
                    translate: s.title == null,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppType.uiBase,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    // 分段本地化；协议 status token 走
                    // 五态映射（原样透传=中英界面都露协议词）。
                    '$queueLine · ${tr('运行在当前会话')}'
                    '${s.status != null ? ' · ${workflowRunStatusOf(context, s.status!).label}' : ''}',
                    style: TextStyle(
                      fontSize: AppType.uiXs,
                      color: context.colors.foregroundSubtle,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// （拍板）+ 对抗审查返工（高③）：会话内工作流 run 卡。
/// runId/status 权威源=快照 workflowRuns 投影按 toolCallId 联接（官方
/// workflowRunCardJoin.ts:33-51——v4 工具行 output 只有散文，结构化
/// 字段不在行上）；联接不上=只显示名称不可点（官方同款：编不过的
/// CreateWorkflow 走反馈行，不出假卡）。
class WorkflowRunCard extends StatelessWidget {
  final Map<String, dynamic> row;

  /// 快照 workflowRuns 投影（页面传入；null=无投影不联接）。
  final List<Map<String, dynamic>>? runs;
  final String? sessionId;
  const WorkflowRunCard({
    super.key,
    required this.row,
    this.runs,
    this.sessionId,
  });

  static Map<String, dynamic>? _tryJson(String raw) {
    try {
      final v = jsonDecode(raw);
      return v is Map ? v.cast<String, dynamic>() : null;
    } catch (_) {
      return null;
    }
  }

  /// toolCallId 联接（官方 buildWorkflowRunByToolCallId 对位）。
  Map<String, dynamic>? _joinedRun() {
    final tcId = '${row['toolCallId'] ?? ''}';
    if (tcId.isEmpty || runs == null) return null;
    for (final r in runs!) {
      if ('${r['toolCallId'] ?? ''}' == tcId) return r;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    // 名称取值链与官方 toolCallRowAdapter 同序：结构化 input 优先（进入
    // running 即携带），inputText JSON 兜底——run 早期 inputText 未定稿
    // 时不再让名字退化成「工作流」。
    final input =
        toolInputArgs(row) ?? _tryJson('${row['inputText'] ?? ''}') ?? const {};
    var name = '${input['name'] ?? ''}'.trim();
    if (name.isEmpty) name = '${input['description'] ?? ''}'.trim();
    final run = _joinedRun();
    // status 只认投影（工具行 status 是 success/error 工具态，
    // 不是 run 态——混用会显示英文原词）。
    final status = '${run?['status'] ?? ''}';
    final runId = '${run?['runId'] ?? ''}';
    final live = status == 'running' || status == 'pending';
    final done = status == 'completed';
    final color = done
        ? context.colors.foregroundSubtle
        : status == 'errored'
        ? context.colors.destructive
        : live
        ? context.colors.running
        : context.colors.foregroundSubtlest;
    final statusLabel = workflowRunSuperseded(run)
        // 官方 v4 轮尾摘要卡种类词（WorkflowCardChrome.tsx:41-54）：
        // stopped+superseded 换「工作流已被替代」，不再是「工作流已停止」。
        ? tr('工作流已被替代')
        : status.isEmpty
        ? tr('工作流')
        : workflowRunStatusWord(status);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Container(
        key: ValueKey(
          'workflow-run-card-${row['rowId'] ?? row['toolCallId'] ?? ''}',
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: context.colors.card,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: Border.all(color: context.colors.border),
        ),
        child: InkWell(
          onTap: runId.isEmpty || sessionId == null
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => WorkflowRunDetailPage(
                      sessionId: sessionId!,
                      runId: runId,
                      title: name.isEmpty ? tr('工作流') : name,
                      // 入口必须传投影序号：官方 run 目录 schema 没有该
                      // 字段，详情页靠它反推「最新一页」。
                      lastEventSequence: (run?['lastEventSequence'] as num?)
                          ?.toInt(),
                    ),
                  ),
                ),
          child: Row(
            children: [
              Icon(
                Icons.account_tree_outlined,
                size: 18,
                color: live ? context.colors.running : color,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.isEmpty ? tr('工作流') : name,
                      translate: false,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppType.uiBase,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      statusLabel,
                      style: TextStyle(fontSize: AppType.uiXs, color: color),
                    ),
                  ],
                ),
              ),
              if (runId.isNotEmpty && sessionId != null)
                Icon(
                  Icons.chevron_right,
                  size: 16,
                  color: context.colors.foregroundSubtlest,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 「收集产物」弹层（早前批次 定稿；早前批次 迁至产物
/// 下载页）：预设 [kCollectArtifactsPrompt] 预填、可编辑（补文件名/
/// 删减指令）后交 [onSend] 发送（返回是否受理）。
Future<bool> showCollectArtifactsPrompt(
  BuildContext context, {
  required Future<bool> Function(String text) onSend,
}) async {
  final result = await showDialog<String>(
    context: context,
    builder: (dctx) => const _CollectArtifactsDialog(),
  );
  if (result == null || result.trim().isEmpty) return false;
  return onSend(result.trim());
}

/// controller 由 State 持有——外层 await 后 dispose 会撞弹窗退场动画
///（widget 测试实证 used-after-disposed）。
class _CollectArtifactsDialog extends StatefulWidget {
  const _CollectArtifactsDialog();

  @override
  State<_CollectArtifactsDialog> createState() =>
      _CollectArtifactsDialogState();
}

class _CollectArtifactsDialogState extends State<_CollectArtifactsDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: kCollectArtifactsPrompt,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('收集产物')),
      content: SizedBox(
        width: double.maxFinite,
        child: TextField(
          controller: _controller,
          key: const ValueKey('collect-artifacts-input'),
          maxLines: null,
          minLines: 5,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        FilledButton(
          key: const ValueKey('collect-artifacts-send'),
          onPressed: () => Navigator.pop(context, _controller.text),
          child: Text(tr('发送')),
        ),
      ],
    );
  }
}

/// 二进制内容判定（2026-11-14 验收：xlsx/pptx/pdf 等此前被 utf8
/// allowMalformed 解码成满屏乱码、用户以为报错）。判据从严：任一 NUL
/// 字节或严格 UTF-8 解码失败即二进制——文本误判为二进制的代价=提示
/// 页（还有分享出口），二进制误判为文本的代价=乱码页，后者更伤。
bool looksBinaryContent(List<int> bytes) {
  if (bytes.isEmpty) return false;
  if (bytes.contains(0)) return true;
  try {
    utf8.decode(bytes, allowMalformed: false);
    return false;
  } catch (_) {
    return true;
  }
}

/// 二进制产物页（不支持预览的体面形态）：文件图标+文件名+大小+人话
/// 提示+AppBar 分享（bytes 完整=可直分享；截断时不给——同文本页规则）。
class BinaryArtifactPage extends StatelessWidget {
  final String title;
  final Uint8List bytes;
  final bool truncated;

  const BinaryArtifactPage({
    super.key,
    required this.title,
    required this.bytes,
    this.truncated = false,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.background,
        surfaceTintColor: Colors.transparent,
        title: Text(
          truncated
              ? '$title${l10nParens(tr('内容过长已截断'))}'
              : title,
          translate: false,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (!truncated)
            IconButton(
              key: const ValueKey('artifact-binary-share'),
              icon: const Icon(Icons.ios_share, size: 20),
              tooltip: tr('分享'),
              onPressed: () => shareBytesAsFile(context, title, bytes),
            ),
        ],
      ),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.insert_drive_file_outlined,
              size: 48,
              color: context.colors.foregroundSubtle,
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                title,
                translate: false,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: AppType.uiBase,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              formatArtifactBytes(bytes.length),
              style: TextStyle(
                fontSize: AppType.uiCaption,
                color: context.colors.foregroundSubtle,
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                // 对抗审查 B-M3：截断态没有分享钮，提示不得指向它。
                truncated ? tr('内容过大，仅加载了部分') : tr('该格式暂不支持预览，可点右上角分享保存到手机'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppType.uiCaption,
                  color: context.colors.foregroundSubtle,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 配置弹层（批C workflow-control-1）：官方三态纪律的 GUI 侧——未触碰=
/// 键省略（沿用）；「回默认」=显式 null；选值=设定；只发用户改过的项
///（官方 workflow-run-settings-command.ts:11-13）。修订=生成新 run 停旧
/// run；所有拒绝发生在停下/新建任何东西之前（词表人话见
/// workflowCommandFaultText）。
class _AmendRunSettingsSheet extends StatefulWidget {
  final String sessionId;
  final String workId;
  const _AmendRunSettingsSheet({required this.sessionId, required this.workId});

  @override
  State<_AmendRunSettingsSheet> createState() => _AmendRunSettingsSheetState();
}

class _AmendRunSettingsSheetState extends State<_AmendRunSettingsSheet> {
  final _concurrency = TextEditingController();

  /// null=加载中；空表=目录不可用（仍可调并发/回默认）。
  List<ConfigOptionValue>? _models;

  // 三态：dirty=false=沿用；dirty 且 value=null=回默认；value 非空=设定。
  bool _modelDirty = false;
  String? _modelValue;
  bool _concurrencyDirty = false;
  int? _concurrencyValue;

  /// 审查轮2 ：0 或非法输入=禁存（官方 maxConcurrency zod min(1)，
  /// 发 0 只会换回非人话 proto.invalidPayload）。
  bool _concurrencyInvalid = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadModels();
    });
  }

  @override
  void dispose() {
    _concurrency.dispose();
    super.dispose();
  }

  Future<void> _loadModels() async {
    if (!mounted) return;
    try {
      final opts = await AppStateScope.of(context).modelSelectionOptions();
      if (!mounted) return;
      setState(() {
        _models = [
          for (final c in opts.whereType<ConfigOption>())
            ...c.options.where((v) => v.value.contains('/')),
        ];
      });
    } catch (_) {
      if (mounted) setState(() => _models = const []);
    }
  }

  String get _modelDisplay {
    if (!_modelDirty) return tr('未调整（沿用当前设置）');
    if (_modelValue == null) return tr('会话模型（回默认）');
    final m = _models?.where((v) => v.value == _modelValue).firstOrNull;
    if (m == null) return _modelValue ?? '';
    final provider = '${m.modelProviderName ?? ''}'.trim();
    return provider.isEmpty ? m.name : '$provider ${m.name}';
  }

  bool _modelSheetOpening = false;

  Future<void> _pickModel() async {
    if (_modelSheetOpening) return;
    _modelSheetOpening = true;
    try {
      await _pickModelInner();
    } finally {
      _modelSheetOpening = false;
    }
  }

  Future<void> _pickModelInner() async {
    final models = _models ?? const <ConfigOptionValue>[];
    // 工作流配置弹层按提供方/套餐分组（与会话/子代理弹层同源），
    // 消除同名 GLM-5.3 一行有「视觉」一行无时缺来源托底的误读。
    final groups = <String, List<ConfigOptionValue>>{};
    for (final m in models) {
      groups.putIfAbsent(providerGroupKey(m), () => []).add(m);
    }
    final groupMeta = <String, ({String label, String badge})>{};
    for (final e in groups.entries) {
      groupMeta[e.key] = (
        label: providerShortLabel(e.value.first),
        badge: planBadgeOf(e.value.first),
      );
    }
    final collisions = <String, int>{};
    for (final m in groupMeta.values) {
      final k = '${m.label}|${m.badge}';
      collisions[k] = (collisions[k] ?? 0) + 1;
    }
    if (collisions.values.any((n) => n > 1)) {
      final seenCk = <String, int>{};
      for (final k in groups.keys.toList()) {
        final meta = groupMeta[k]!;
        final ck = '${meta.label}|${meta.badge}';
        if ((collisions[ck] ?? 0) > 1) {
          final nth = (seenCk[ck] ?? 0) + 1;
          seenCk[ck] = nth;
          groupMeta[k] = (
            label: '${meta.label}·${groupDisambigSuffix(k, nth)}',
            badge: meta.badge,
          );
        }
      }
    }
    final planKeys = groups.keys
        .where((k) => isPlanProvider(groups[k]!.first))
        .toList()
      ..sort((a, b) => groupMeta[a]!.label.compareTo(groupMeta[b]!.label));
    final otherKeys = groups.keys
        .where((k) => !isPlanProvider(groups[k]!.first))
        .toList();
    final ordered = <MapEntry<String, List<ConfigOptionValue>>>[
      for (final k in [...planKeys, ...otherKeys]) MapEntry(k, groups[k]!),
    ];
    // 与输入框/子代理弹层对齐：默认仅展开当前选中模型所在组（无选中则展开首组），其余折叠。
    final selectedGroup = _modelValue == null
        ? null
        : ordered
              .where((g) => g.value.any((v) => v.value == _modelValue))
              .map((g) => g.key)
              .firstOrNull;
    final defaultOpen = ordered.isEmpty
        ? null
        : selectedGroup ?? ordered.first.key;
    final collapsedByGroup = <String, bool>{};
    bool isCollapsed(String key) =>
        collapsedByGroup[key] ?? (key != defaultOpen);

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final c = sheetContext.colors;
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(sheetContext).size.height * 0.7,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          tr('子代理模型'),
                          style: TextStyle(
                            fontSize: AppType.uiSm,
                            fontWeight: FontWeight.w600,
                            color: c.foregroundSubtle,
                          ),
                        ),
                      ),
                    ),
                    ListTile(
                      key: const ValueKey('amend-model-default'),
                      dense: true,
                      title: Text(tr('会话模型（回默认）')),
                      subtitle: Text(
                        tr('不再单独指定，跟随会话当前模型'),
                        style: TextStyle(
                          fontSize: AppType.uiXs,
                          color: c.foregroundSubtlest,
                        ),
                      ),
                      trailing: SizedBox(
                        width: 26,
                        child: _modelDirty && _modelValue == null
                            ? Icon(Icons.check, size: 18, color: c.brandAccent)
                            : null,
                      ),
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        setState(() {
                          _modelDirty = true;
                          _modelValue = null;
                        });
                      },
                    ),
                    for (final g in ordered) ...[
                      InkWell(
                        key: ValueKey('amend-model-group-${g.key}'),
                        onTap: () => setSheetState(() {
                          collapsedByGroup[g.key] = !isCollapsed(g.key);
                        }),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 16, 4),
                          child: Row(
                            children: [
                              Icon(
                                isCollapsed(g.key)
                                    ? Icons.expand_more
                                    : Icons.expand_less,
                                size: 18,
                                color: c.foregroundSubtle,
                              ),
                              const SizedBox(width: 2),
                              Flexible(
                                child: Text(
                                  groupMeta[g.key]!.label,
                                  translate: false,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: AppType.uiCaption,
                                    fontWeight: FontWeight.w600,
                                    color: c.foregroundSubtle,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: c.brandAccent.withValues(
                                    alpha: AppAlpha.faint,
                                  ),
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.sm,
                                  ),
                                ),
                                child: Text(
                                  groupMeta[g.key]!.badge,
                                  translate: false,
                                  style: TextStyle(
                                    fontSize: AppType.uiXs,
                                    color: c.brandAccentBright,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '${g.value.length}',
                                style: TextStyle(
                                  fontSize: AppType.uiXs,
                                  color: c.foregroundSubtle,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (!isCollapsed(g.key))
                        for (final m in g.value)
                          ListTile(
                            key: ValueKey('amend-model-${m.value}'),
                            dense: true,
                            contentPadding: const EdgeInsets.only(
                              left: 28,
                              right: 16,
                            ),
                            // 视觉标签紧跟模型名右侧（对齐桌面端）；✓ 独居行尾。
                            title: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    m.name,
                                    translate: false,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (modelValueShowsVision(m)) ...[
                                  const SizedBox(width: 6),
                                  const ModelVisionBadge(),
                                ],
                              ],
                            ),
                            trailing: SizedBox(
                              width: 26,
                              child: _modelValue == m.value
                                  ? Icon(
                                      Icons.check,
                                      size: 18,
                                      color: c.brandAccent,
                                    )
                                  : null,
                            ),
                            onTap: () {
                              Navigator.of(sheetContext).pop();
                              setState(() {
                                _modelDirty = true;
                                _modelValue = m.value;
                              });
                            },
                          ),
                    ],
                    if (models.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          tr('模型目录暂不可用，仍可直接回默认'),
                          style: TextStyle(
                            fontSize: AppType.uiCaption,
                            color: c.foregroundSubtle,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final res = await AppStateScope.of(context).amendWorkflowRunSettings(
        widget.sessionId,
        widget.workId,
        subagentModelValue: _modelDirty && _modelValue != null
            ? _modelValue
            : null,
        subagentModelReset: _modelDirty && _modelValue == null,
        maxConcurrencyValue: _concurrencyDirty && _concurrencyValue != null
            ? _concurrencyValue
            : null,
        maxConcurrencyReset: _concurrencyDirty && _concurrencyValue == null,
      );
      if (!mounted) return;
      final status = res is Map ? '${res['status'] ?? ''}' : '';
      if (status == 'accepted' || status == 'duplicate') {
        // 双保险：用户已手动关闭弹层（退出动画窗口）时不再二次 pop
        //（否则吃掉详情页）。
        if (ModalRoute.of(context)?.isCurrent ?? false) {
          Navigator.of(context).pop();
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 3),
            content: Text(tr('已提交调整')),
          ),
        );
      } else {
        final reason = res is Map ? '${res['reasonCode'] ?? ''}' : '';
        final message = res is Map ? '${res['message'] ?? ''}' : '';
        setState(() => _error = workflowCommandFaultText(reason, message));
      }
    } catch (e) {
      if (mounted) setState(() => _error = '调整失败：$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canSave =
        (_modelDirty || _concurrencyDirty) && !_concurrencyInvalid && !_saving;
    // 审查轮2 ：保存在途禁止拖拽/返回键关闭——否则退出动画窗口内
    // accepted 分支的二次 pop 会吃掉 run 详情页（探针实证）。
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return PopScope(
      canPop: !_saving,
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: (MediaQuery.sizeOf(context).height - bottomInset) * 0.75,
            ),
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      tr('配置运行'),
                      style: TextStyle(
                        fontSize: AppType.uiBase,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      tr('调整可能生成新运行并停止旧运行，历史保留可回看'),
                      style: TextStyle(
                        fontSize: AppType.uiXs,
                        color: context.colors.foregroundSubtlest,
                      ),
                    ),
                  ),
                  Material(
                    color: context.colors.card,
                    // 视觉复核 r2 必修④：深色 bottomSheet 底=card，无描边
                    // 卡面与弹层同色层级消失——1px border 双主题统一。
                    shape: RoundedRectangleBorder(
                      side: BorderSide(color: context.colors.border),
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: InkWell(
                      key: const ValueKey('amend-model-row'),
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      onTap: () => unawaited(_pickModel()),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tr('子代理模型'),
                                    style: TextStyle(
                                      fontSize: AppType.uiCaption,
                                      color: context.colors.foregroundSubtle,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _modelDisplay,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: AppType.uiBase,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.chevron_right,
                              size: 18,
                              color: context.colors.foregroundSubtlest,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Material(
                    color: context.colors.card,
                    shape: RoundedRectangleBorder(
                      side: BorderSide(color: context.colors.border),
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('并发上限'),
                            style: TextStyle(
                              fontSize: AppType.uiCaption,
                              color: context.colors.foregroundSubtle,
                            ),
                          ),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  key: const ValueKey('amend-concurrency'),
                                  controller: _concurrency,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                  decoration: InputDecoration(
                                    isDense: true,
                                    // 视觉复核 r2 必修③：isDense+无边框
                                    // 命中仅约 28dp——内距 12 提到 44+，
                                    // 下划线给「可输入」可见线索。
                                    contentPadding: const EdgeInsets.symmetric(
                                      vertical: 12,
                                    ),
                                    border: const UnderlineInputBorder(),
                                    enabledBorder: UnderlineInputBorder(
                                      borderSide: BorderSide(
                                        color: context.colors.border,
                                      ),
                                    ),
                                    focusedBorder: UnderlineInputBorder(
                                      borderSide: BorderSide(
                                        color: context.colors.accent,
                                      ),
                                    ),
                                    hintText: _concurrencyInvalid
                                        ? tr('至少为 1')
                                        : (_concurrencyDirty
                                              ? tr('已清空=恢复默认并发')
                                              : tr('不填=保持当前设置')),
                                  ),
                                  style: const TextStyle(
                                    fontSize: AppType.uiBase,
                                  ),
                                  // 删空=显式回默认（dirty+null），
                                  // 动态 hint 明示两态语义差异。
                                  onChanged: (text) {
                                    setState(() {
                                      _concurrencyDirty = true;
                                      final v = int.tryParse(text.trim());
                                      _concurrencyInvalid = v != null && v < 1;
                                      _concurrencyValue = v;
                                    });
                                  },
                                ),
                              ),
                              if (_concurrencyDirty)
                                IconButton(
                                  key: const ValueKey(
                                    'amend-concurrency-reset',
                                  ),
                                  iconSize: 16,
                                  tooltip: tr('清除改动'),
                                  onPressed: () {
                                    _concurrency.clear();
                                    setState(() {
                                      _concurrencyDirty = false;
                                      _concurrencyValue = null;
                                      _concurrencyInvalid = false;
                                    });
                                  },
                                  icon: Icon(
                                    Icons.close,
                                    size: 16,
                                    color: context.colors.foregroundSubtle,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _error ?? '',
                      style: TextStyle(
                        fontSize: AppType.uiCaption,
                        color: context.colors.destructive,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: _saving
                            ? null
                            : () => Navigator.of(context).pop(),
                        child: Text(tr('取消')),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        key: const ValueKey('amend-save'),
                        onPressed: canSave ? () => unawaited(_save()) : null,
                        child: _saving
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(tr('保存')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      ),
    );
  }
}
