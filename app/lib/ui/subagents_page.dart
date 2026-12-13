import 'dart:async';

import 'package:flutter/material.dart' hide Text;

import '../core/l10n.dart' show L10n;
import '../core/localized_text.dart';
import '../core/subagent_name_rules.dart';

import '../core/theme.dart';
import '../state/app_state_scope.dart';
import '../transport/channel_client.dart';
import '../transport/conversation.dart' show ConfigOptionValue;
import 'app_widgets.dart';
import 'composer_panels.dart'
    show
        groupDisambigSuffix,
        isPlanProvider,
        modelDedupKey,
        modelValueShowsVision,
        planBadgeOf,
        providerGroupKey,
        providerShortLabel;
import 'model_vision_badge.dart' show ModelVisionBadge;
import 'turn_model.dart' show submitConfigValueEn, submitConfigValueZh;

// 优化批 #3：异常→人话映射（原始异常仍在调用方 debugPrint 留痕）。
String friendlyError(Object e) {
  final msg = '$e';
  if (msg.contains('TimeoutException') || msg.contains('timeout')) {
    return '网络不佳，请稍后再试';
  }
  if (msg.contains('401') || msg.contains('auth')) {
    return '账号凭据失效，请重新登录';
  }
  return '加载失败，请重试';
}

/// 思考档枚举值的展示词：按界面语言查与输入面板同源的映射表（composer
/// _ModelSheetState._valueZh 展开的 turn_model 单源表），未知档保留原值。
String _thoughtLevelLabel(String raw) {
  final table = L10n.resolvedLocale == 'en-US'
      ? submitConfigValueEn
      : submitConfigValueZh;
  return table[raw] ?? raw;
}

/// 子智能体管理（2.5 / 裁决：含定义 CRUD 编辑，复刻桌面设置-子智能体）。
/// Channels.subagents：list（agents+userAgents+pluginAgents）/ setEnabled /
/// createAgent / updateAgent / deleteAgent。
///
/// 编辑范围：name / description / systemPrompt / tools / disallowedTools /
/// maxTurns（SubAgentConfig 核心字段；color/modelSelection 等进阶项）。
class SubagentsPage extends StatefulWidget {
  const SubagentsPage({super.key});

  @override
  State<SubagentsPage> createState() => _SubagentsPageState();
}

class _SubagentsPageState extends State<SubagentsPage> {
  Map<String, dynamic>? _data;
  bool _loading = true;
  String? _error;
  final Set<String> _savingOverrideIds = <String>{};

  // 列表代际号：并发保存允许对不同代理重叠发起 _load，只有最新一次发起
  // 的回包允许写回状态，慢的旧回包不得覆写新状态。
  int _loadGen = 0;

  @override
  void initState() {
    super.initState();
    // AppStateScope.of 不能在 initState 同步调用（阶段 1 根因陷阱）
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _load();
        _loadCatalog();
      }
    });
  }

  Future<Map<String, dynamic>?> _channel(
    String method,
    Map<String, dynamic> args,
  ) async {
    final app = AppStateScope.of(context);
    final bridge = app.bridge;
    if (bridge == null) throw StateError('未连接电脑');
    final res = await bridge.channels.call(Channels.subagents, method, [
      args,
    ], timeout: const Duration(seconds: 15));
    return res is Map ? res.cast<String, dynamic>() : null;
  }

  /// 拉取列表；返回本次回包（被更新的拉取取代、失败或页面已卸载时为
  /// null）——调用方据此做保存后的回读，不受搜索过滤与并发拉取影响。
  Future<Map<String, dynamic>?> _load() async {
    final gen = ++_loadGen;
    final app = AppStateScope.of(context);
    final ws = app.activeWorkspace;
    if (ws == null) {
      if (!mounted) return null;
      setState(() {
        _error = '未打开工作区';
        _loading = false;
      });
      return null;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await _channel('list', {
        'workspacePath': ws['workspacePath'],
        if (ws['workspaceIdentity'] != null)
          'workspaceIdentity': ws['workspaceIdentity'],
      });
      if (mounted && gen == _loadGen) {
        setState(() {
          _data = res;
          _loading = false;
        });
        return res;
      }
    } catch (e) {
      // 原始异常只进日志，用户可见文案走人话映射。
      debugPrint('[subagents] 列表加载失败: $e');
      if (mounted && gen == _loadGen) {
        setState(() {
          _error = friendlyError(e);
          _loading = false;
        });
      }
    }
    return null;
  }

  List<Map<String, dynamic>> _section(String key) =>
      _filterSection(
        (_data?[key] as List?)
                ?.whereType<Map>()
                .map((e) => e.cast<String, dynamic>())
                .toList() ??
            const [],
      );

  // 在回包（未经搜索过滤）里按 id 找代理（找不到=null）。
  Map<String, dynamic>? _agentIn(Map<String, dynamic>? data, String id) {
    for (final key in const ['agents', 'userAgents', 'pluginAgents']) {
      for (final a in (data?[key] as List?) ?? const []) {
        if (a is Map && '${a['id'] ?? a['name'] ?? ''}' == id) {
          return a.cast<String, dynamic>();
        }
      }
    }
    return null;
  }

  void _snack(String text) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(text), duration: const Duration(seconds: 3)),
  );

  final Map<String, bool> _optimisticEnabled = {};

  /// 列表搜索（官方 SubagentsSection 搜索框对位，
  /// 按名称/描述过滤三段全量）。
  String _searchQuery = '';
  bool _searchOpen = false;

  List<Map<String, dynamic>> _filterSection(List<Map<String, dynamic>> list) {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return list;
    return list
        .where(
          (a) =>
              '${a['name'] ?? ''}'.toLowerCase().contains(q) ||
              '${a['description'] ?? ''}'.toLowerCase().contains(q),
        )
        .toList();
  }

  Future<void> _toggle(Map<String, dynamic> agent, bool enabled) async {
    // 乐观更新（ #6：15s 往返期间受控开关回弹像"点击失败"）
    setState(() => _optimisticEnabled['${agent['id']}'] = enabled);
    try {
      await _channel('setEnabled', {
        'agentId': agent['id'],
        'enabled': enabled,
      });
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _optimisticEnabled['${agent['id']}'] = !enabled);
      _snack('操作失败：$e');
    }
  }

  Future<void> _delete(Map<String, dynamic> agent) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除「${agent['name']}」？'),
        content: const Text('子智能体定义文件将被删除，不可恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: context.colors.destructive,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await _channel('deleteAgent', {
        // （审计）：官方 AgentDeleteParams {agentId, filePath} 必填——
        // 实现第一行就 rm(filePath)，缺失必 TypeError。
        'agentId': agent['id'],
        'filePath': agent['path'] ?? '',
      });
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (!mounted) return;
      _snack('删除失败：$e');
    }
  }

  /// 内置/插件行的行内「模型/思考档覆盖」（验收④：官方桌面
  /// SubagentModelOverrideControl 对位——两只 32dp 行内下拉即改即存，
  /// 不再走底部弹层）。官方语义：这些档案只读，覆盖写用户级
  /// agents-state；modelSelection 传 null=清除覆盖恢复默认。
  List<Map<String, dynamic>> _modelCatalog = const [];
  List<String> _thoughtLevels = const [];

  Future<void> _loadCatalog() async {
    try {
      final app = AppStateScope.of(context);
      final options = await app.modelSelectionOptions();
      if (!mounted) return;
      final models = <Map<String, dynamic>>[];
      final thought = <String>{};
      for (final o in options) {
        final dyn = o as dynamic;
        if (!'${dyn.id}'.toLowerCase().contains('model')) continue;
        for (final v in dyn.options) {
          // 目录条目整体携带（value/名称/provider 分组与套餐元数据/视觉
          // 事实全出自 ConfigOptionValue.toRaw 单源）——此前逐字段手抄
          // 漏过 provider 元数据致模型选择只能平铺，不再各处补字段。
          models.add({
            ...v.toRaw(),
            'thoughtLevels': v.modelThoughtLevels,
          });
          for (final level in v.modelThoughtLevels) {
            thought.add('$level');
          }
        }
      }
      setState(() {
        _modelCatalog = models;
        _thoughtLevels = thought.toList();
      });
    } catch (_) {
      // 目录不可用：清除已有覆盖仍可用；新选模型暂不可用。
    }
  }

  String? _selectionToValue(Map? ms) {
    if (ms == null) return null;
    final provider = '${ms['providerId'] ?? ''}';
    final model = '${ms['modelId'] ?? ''}';
    if (model.isEmpty) return null;
    return provider.isEmpty ? model : '$provider/$model';
  }

  /// 行内覆盖控制器（_AgentTile 消费）：null=非覆盖目标（不显示 chips）。
  _InlineOverride? _inlineOverrideFor(Map<String, dynamic> agent) {
    if (!_isOverrideTarget(agent)) return null;
    final agentKey = '${agent['id'] ?? agent['name'] ?? ''}';
    final mode = resolveSubagentModelMode(agent);
    final supportsFollowMain = isBuiltInModelOverrideTarget(agent);
    final override = agent['modelSelectionOverride'];
    final modelValue = mode == SubagentModelMode.explicit
        ? _selectionToValue(override is Map ? override : null)
        : null;
    // 对齐官方桌面 4.1.2 的思考档开关语义：仅显式覆盖模型态允许调整思考档；
    // 自动匹配与跟随主模型态（modelSelectionOverride == null）严格禁用思考档，
    // 防止误触把桌面设定的 inheritParentModel 覆写成 explicit。
    final baseModel = modelValue;
    final opts = override is Map ? override['options'] : null;
    final thought =
        mode == SubagentModelMode.explicit &&
            opts is Map &&
            opts['reasoningLevel'] != null
        ? '${opts['reasoningLevel']}'
        : null;
    return _InlineOverride(
      mode: mode,
      supportsFollowMain: supportsFollowMain,
      saving: _savingOverrideIds.contains(agentKey),
      modelValue: modelValue,
      thought: thought,
      baseModelValue: baseModel,
      models: _modelCatalog,
      thoughtLevels: _thoughtFor(modelValue),
      onPickModel: (v) => _applyOverride(agent, modelValue: v, pickModel: true),
      onPickThought: (v) =>
          _applyOverride(agent, thought: v, pickThought: true),
    );
  }

  List<String> _thoughtFor(String? modelValue) {
    if (modelValue == null) return _thoughtLevels;
    final entry = _modelCatalog
        .where((m) => '${m['value']}' == modelValue)
        .toList();
    if (entry.isEmpty) return _thoughtLevels;
    return [for (final l in entry.first['thoughtLevels'] as List) '$l'];
  }

  /// 即改即存（官方同款）：内置项支持「默认（自动匹配）／跟随主模型／指定模型」
  /// 三态（4.1.2 `inheritParentModel`），插件项维持两态；在途按 agent 加锁防
  /// 连点乱序互盖，仅显式模型覆盖态允许改思考档，绝不把跟随态隐式升为指定模型。
  Future<void> _applyOverride(
    Map<String, dynamic> agent, {
    String? modelValue,
    bool pickModel = false,
    String? thought,
    bool pickThought = false,
  }) async {
    final agentKey = '${agent['id'] ?? agent['name'] ?? ''}';
    if (_savingOverrideIds.contains(agentKey)) return;
    final isPlugin = '${agent['source'] ?? ''}' == 'plugin';
    final curMode = resolveSubagentModelMode(agent);
    final override = agent['modelSelectionOverride'];
    final curModel = curMode == SubagentModelMode.explicit
        ? _selectionToValue(override is Map ? override : null)
        : null;
    final curOpts = override is Map ? override['options'] : null;
    final curThought =
        curMode == SubagentModelMode.explicit &&
            curOpts is Map &&
            curOpts['reasoningLevel'] != null
        ? '${curOpts['reasoningLevel']}'
        : null;

    var nextMode = curMode;
    String? nextModel = curModel;
    String? nextThought = curThought;
    if (pickModel) {
      if (!isPlugin && modelValue == kSubagentFollowMainValue) {
        nextMode = SubagentModelMode.followMain;
        nextModel = null;
        nextThought = null;
      } else if (modelValue == null || modelValue.isEmpty) {
        nextMode = SubagentModelMode.autoDefault;
        nextModel = null;
        nextThought = null;
      } else {
        nextMode = SubagentModelMode.explicit;
        nextModel = modelValue;
        // 换模型重置思考档；重新点选当前同一显式模型保留原思考档，命中下方 no-op 守卫。
        nextThought =
            (curMode == SubagentModelMode.explicit && modelValue == curModel)
            ? curThought
            : null;
      }
    } else if (pickThought) {
      if (curMode != SubagentModelMode.explicit ||
          curModel == null ||
          curModel.isEmpty) {
        return;
      }
      nextMode = SubagentModelMode.explicit;
      nextModel = curModel;
      nextThought = thought;
    }
    if (nextMode == curMode &&
        nextModel == curModel &&
        nextThought == curThought) {
      return;
    }
    Map<String, dynamic>? selection;
    if (nextMode == SubagentModelMode.explicit &&
        nextModel != null &&
        nextModel.isNotEmpty) {
      final slash = nextModel.indexOf('/');
      selection = {
        if (slash > 0) 'providerId': nextModel.substring(0, slash),
        'modelId': slash > 0 ? nextModel.substring(slash + 1) : nextModel,
        if (nextThought != null)
          'options': {'reasoningLevel': nextThought},
      };
    }
    final payload = buildSubagentModelOverridePayload(
      agent,
      mode: nextMode,
      modelSelection: selection,
    );
    setState(() => _savingOverrideIds.add(agentKey));
    try {
      await _channel(
        isPlugin ? 'setPluginAgentModelOverride' : 'setBuiltInModelOverride',
        payload,
      );
      if (!mounted) return;
      final freshList = await _load();
      // 旧桌面忽略 inheritParentModel 并清掉旧显式覆盖，回读缺该字段时
      // 三态静默弹回默认——补一条人话提示，不让选择看起来没生效。只在
      // 回读确实拿到该代理且不是跟随态时提示：回读失败/被并发拉取取代/
      // 代理已不在列表都属无法核对，不误报成版本不支持。
      if (nextMode == SubagentModelMode.followMain && mounted) {
        final fresh = _agentIn(freshList, agentKey);
        if (fresh != null &&
            resolveSubagentModelMode(fresh) != SubagentModelMode.followMain) {
          _snack(tr('当前桌面端版本不支持「跟随主模型」（需 ZCode 4.1.2 及以上）'));
        }
      }
    } catch (e) {
      if (!mounted) return;
      _snack('保存失败：$e');
      await _load();
    } finally {
      if (mounted) {
        setState(() => _savingOverrideIds.remove(agentKey));
      } else {
        _savingOverrideIds.remove(agentKey);
      }
    }
  }

  /// 编辑时透传编辑器不管的既有字段（官方全字段覆写语义）。
  /// name 由 saved 决定（改名合法），skills/disallowedTools/
  /// permissionMode/background/mcpServers/injectAgentsMd 原样保留。
  Map<String, dynamic> _preserveEditorForeignFields(
    Map<String, dynamic> agent,
  ) => {
    for (final k in const [
      'disallowedTools',
      'skills',
      'permissionMode',
      'background',
      'mcpServers',
      'injectAgentsMd',
    ])
      if (agent[k] != null) k: agent[k],
  };

  Future<void> _edit({Map<String, dynamic>? agent}) async {
    final saved = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (dialogContext) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(dialogContext).viewInsets.bottom,
        ),
        child: _AgentEditorSheet(agent: agent),
      ),
    );
    if (!mounted || saved == null) return;
    try {
      final app = AppStateScope.of(context);
      final ws = app.activeWorkspace;
      // 官方 AgentCreateParams/AgentUpdateParams.scope（user|workspace）：
      // 编辑工作区作用域档案必须按原 scope 与 projectPath 回写——此前
      // 硬编码 'user' 会把工作区子代理搬到用户目录（编辑=搬家）。
      final agentScope =
          agent != null && '${agent['scope'] ?? ''}' == 'workspace'
              ? 'workspace'
              : 'user';
      final projectPath = '${agent?['projectPath'] ?? ''}'.trim();
      final useProjectPath = agentScope == 'workspace' && projectPath.isNotEmpty;
      final base = {
        'provider': 'glm',
        'scope': agentScope,
        'workspacePath':
            useProjectPath ? projectPath : ws?['workspacePath'],
        // 身份只在回写当前活跃工作区时随行（工作区档案的 projectPath 可能
        // 属于其它目录，配当前 identity 会指错工作区）。
        if (!useProjectPath && ws?['workspaceIdentity'] != null)
          'workspaceIdentity': ws!['workspaceIdentity'],
      };
      if (agent == null) {
        await _channel('createAgent', {...base, 'config': saved});
      } else {
        await _channel('updateAgent', {
          ...base,
          'agentId': agent['id'],
          // M3（审计）：官方 AgentUpdateParams 带 oldFilePath——改名/移动
          // 时缺失会写新文件不删旧文件，留下重复 agent。
          'oldFilePath': agent['path'] ?? '',
          // （2026-10-29 审查实证）：官方 updateAgent=
          // serialize(config)+整体覆写文件（subagentsService.ts:778-781）。
          // 编辑器只产出 7 字段——不透传既有字段的话，disallowedTools/
          // skills/permissionMode/background/mcpServers 会被抹掉。
          // 桌面同款（SubagentsSection.tsx:1011-1032 全字段透传）。
          'config': {
            ..._preserveEditorForeignFields(agent),
            ...saved,
          },
        });
      }
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (!mounted) return;
      // 服务端的名称校验错误（英文原文）换成人话，见 subagentSaveFailureText。
      _snack(subagentSaveFailureText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: _searchOpen
            ? TextField(
                key: const ValueKey('subagent-search'),
                autofocus: true,
                decoration: InputDecoration(
                  hintText: tr('搜索名称或描述'),
                  border: InputBorder.none,
                  isDense: true,
                ),
                onChanged: (v) => setState(() => _searchQuery = v),
              )
            : const Text('子智能体', style: TextStyle(fontSize: AppType.uiLg)),
        actions: [
          // 列表搜索（官方 SubagentsSection 搜索框
          // 对位，名称/描述过滤三段）。
          IconButton(
            key: const ValueKey('subagent-search-toggle'),
            icon: Icon(_searchOpen ? Icons.close : Icons.search),
            onPressed: () => setState(() {
              _searchOpen = !_searchOpen;
              if (!_searchOpen) _searchQuery = '';
            }),
          ),
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: context.colors.border),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('subagent-new'),
        onPressed: _edit,
        icon: const Icon(Icons.add),
        label: const Text('新建'),
      ),
      // 已有列表时的后台重拉（保存模型/思考档、拨开关后的回读）不整页
      // 换转圈：否则一个往返时延内整页闪一下，且行随列表卸载、展开态丢失。
      body: _loading && _data == null
          // 优化批 #2：裸转圈换带说明的 AppLoading。
          ? const Center(child: AppLoading('正在加载子代理…'))
          : _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 优化批 #3：错误文案为人话映射结果（原始异常进日志）。
                  Text(
                    _error!,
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
          : _buildBody(),
    );
  }

  /// 按 id 去重兜底：宿主 runtimeAgents 可能带裸名别名（canonical 与
  /// 裸名同名互撞时只报 diagnostic），同 id 保留首条。
  List<Map<String, dynamic>> _dedupeById(
    Iterable<Map<String, dynamic>> list,
  ) {
    final seen = <String>{};
    final out = <Map<String, dynamic>>[];
    for (final a in list) {
      final id = '${a['id'] ?? ''}';
      if (id.isNotEmpty && !seen.add(id)) continue;
      out.add(a);
    }
    return out;
  }

  Widget _buildBody() {
    // 官方 projectSettingsSubagents 投影 + groupAgentsByScope
    //（SubagentsSection.tsx:392-404）：agents 是运行时投影、canonical
    // 插件条目与 user/workspace 可编辑档案都在其中——内置组必须滤掉
    // source=plugin（插件组另出）与非内置作用域（自定义组另出），否则
    // 同一条目在两组各渲染一张卡（真机 8 卡重复事故同源）。
    final runtimeAgents = _section('agents');
    final sections = {
      '自定义': _dedupeById([
        ..._section('userAgents'),
        ...runtimeAgents.where(_isEditableUserAgent),
      ]),
      '内置': _dedupeById(
        runtimeAgents.where(
          (a) =>
              '${a['source'] ?? ''}' != 'plugin' && !_isEditableUserAgent(a),
        ),
      ),
      '插件': _dedupeById(_section('pluginAgents')),
    };
    final total = sections.values.map((l) => l.length).fold(0, (a, b) => a + b);
    if (total == 0) {
      return Center(
        child: Text(
          '没有子智能体\n点右下角「新建」创建',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: AppType.uiCaption,
            color: context.colors.foregroundSubtle,
          ),
        ),
      );
    }
    return ListView(
      key: const ValueKey('subagent-list'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
      children: [
        for (final entry in sections.entries)
          if (entry.value.isNotEmpty) ...[
            Padding(
              // （2026-11-07 用户批）：左 4→0——分组标签与卡片同一左
              // 基准线（复核实测 16 vs 12 差 4dp）。
              padding: const EdgeInsets.fromLTRB(0, 10, 4, 6),
              child: Text(
                // 分组键保留中文参与逻辑比较（editable 判定），仅展示翻译。
                '${tr(entry.key)} (${entry.value.length})',
                style: TextStyle(
                  fontSize: AppType.uiSm,
                  fontWeight: FontWeight.w600,
                  color: context.colors.foregroundSubtle,
                ),
              ),
            ),
            for (final agent in entry.value)
              _AgentTile(
                agent: agent,
                editable: entry.key == '自定义',
                enabled:
                    _optimisticEnabled['${agent['id']}'] ??
                    agent['enabled'] != false,
                onToggle: (v) => _toggle(agent, v),
                onEdit: () => _edit(agent: agent),
                onDelete: () => _delete(agent),
                inlineOverride: _inlineOverrideFor(agent),
              ),
          ],
      ],
    );
  }
}

/// 官方 isEditableUserAgent（SubagentsSection.tsx:140-147）对位：
/// 用户/工作区作用域、source=user 且非只读的档案归「自定义」组。
/// 宿主若直接投影 `editable` 布尔也认（同一语义的显式标记）。
bool _isEditableUserAgent(Map<String, dynamic> agent) {
  final source = '${agent['source'] ?? ''}';
  if (source == 'plugin') return false;
  if (agent['editable'] == true) return true;
  final scope = '${agent['scope'] ?? ''}';
  return (scope == 'user' || scope == 'workspace') &&
      source == 'user' &&
      agent['readOnly'] != true;
}

/// 内置子智能体模型选择弹层的「跟随主模型」哨兵返回值（与具体 modelId
/// 隔离；空串仍代表默认/清除覆盖，null 代表关闭未修改）。
const kSubagentFollowMainValue = '__follow_main__';

/// 4.1.2 内置子智能体模型三态（单源解析与回写）：
/// - [autoDefault]：`modelSelectionOverride == null && inheritParentModel != true`
/// - [followMain]：`modelSelectionOverride == null && inheritParentModel == true`
/// - [explicit]：`modelSelectionOverride != null`（优先于 inheritParentModel）
enum SubagentModelMode { autoDefault, followMain, explicit }

/// 是否为支持「跟随主模型」三态的内置覆盖目标（仅 general-purpose / Explore；
/// 插件子代理维持两态，不开放跟随主模型）。
bool isBuiltInModelOverrideTarget(Map<String, dynamic> agent) {
  final source = '${agent['source'] ?? ''}';
  if (source == 'plugin') return false;
  final scope = '${agent['scope'] ?? ''}';
  final name = '${agent['name'] ?? ''}';
  return (scope == 'built-in' || source == 'built-in') &&
      (name == 'general-purpose' || name == 'Explore');
}

/// 单源解析子智能体当前模型策略三态（旧桌面缺 `inheritParentModel` 安全回落默认）。
SubagentModelMode resolveSubagentModelMode(Map<String, dynamic> agent) {
  final override = agent['modelSelectionOverride'];
  if (override is Map && '${override['modelId'] ?? ''}'.trim().isNotEmpty) {
    return SubagentModelMode.explicit;
  }
  if (isBuiltInModelOverrideTarget(agent) &&
      agent['inheritParentModel'] == true) {
    return SubagentModelMode.followMain;
  }
  return SubagentModelMode.autoDefault;
}

/// 单源构造 `setBuiltInModelOverride` / `setPluginAgentModelOverride` RPC 载荷：
/// - 跟随主模型：`{agentName, modelSelection: null, inheritParentModel: true}`
/// - 默认（自动匹配）：`{agentName, modelSelection: null}`（4.1.2 清除跟随，旧桌面零新键）
/// - 指定模型：`{agentName, modelSelection: {...}}`（4.1.2 自动清跟随）
/// - 插件代理：`{agentId, modelSelection: ...}`（不发 `inheritParentModel`）
Map<String, dynamic> buildSubagentModelOverridePayload(
  Map<String, dynamic> agent, {
  required SubagentModelMode mode,
  Map<String, dynamic>? modelSelection,
}) {
  final isPlugin = '${agent['source'] ?? ''}' == 'plugin';
  if (isPlugin) {
    return {
      'agentId': agent['id'],
      'modelSelection': mode == SubagentModelMode.explicit
          ? modelSelection
          : null,
    };
  }
  return switch (mode) {
    SubagentModelMode.explicit => {
      'agentName': agent['name'],
      'modelSelection': modelSelection,
    },
    SubagentModelMode.followMain => {
      'agentName': agent['name'],
      'modelSelection': null,
      'inheritParentModel': true,
    },
    SubagentModelMode.autoDefault => {
      'agentName': agent['name'],
      'modelSelection': null,
    },
  };
}

/// 官方 supportsModelOverride（SubagentsSection.ts:159）对位：内置仅
/// general-purpose / Explore、插件全量开放行内「模型/思考档覆盖」——
/// 它们是只读档案（插件 md 升级会被覆写），官方不开放全字段编辑，
/// 覆盖写用户级 agents-state 不动档案本体。
bool _isOverrideTarget(Map<String, dynamic> agent) {
  final source = '${agent['source'] ?? ''}';
  if (source == 'plugin') return true;
  return isBuiltInModelOverrideTarget(agent);
}

/// 行内覆盖控制器（验收④重排）：官方桌面 SubagentModelOverrideControl
/// 对位——两只 32dp 行内下拉即改即存，按钮文字即覆盖状态（「默认（自动匹配）」/
/// 「跟随主模型」/「继承默认」/模型名），无额外角标。
class _InlineOverride {
  const _InlineOverride({
    required this.mode,
    required this.supportsFollowMain,
    required this.saving,
    required this.modelValue,
    required this.thought,
    required this.baseModelValue,
    required this.models,
    required this.thoughtLevels,
    required this.onPickModel,
    required this.onPickThought,
  });

  final SubagentModelMode mode;
  final bool supportsFollowMain;
  final bool saving;

  /// 当前覆盖模型值（'provider/model'；null=默认或跟随主模型）。
  final String? modelValue;
  final String? thought;

  /// 覆盖??继承 的模型（思考档可用性判据；null=思考档禁用）。
  final String? baseModelValue;

  /// 完整目录行（含 provider 元数据——1.0.9 验收：供分组弹层）。
  final List<Map<String, dynamic>> models;

  final List<String> thoughtLevels;
  final void Function(String? value) onPickModel;
  final void Function(String? level) onPickThought;
}

/// 验收#17（优化意见 P，视觉子代理七项分析）重排：主行=图标+
/// 「名称单行省略+副行模型摘要」双列+开关；模型/思考档下拉移入点按
/// 展开区（原行内图标+名称+插件 chip+两只下拉+开关四件套把名称挤到
/// 2 字符宽逐字断行+元素叠压的根除）；删与小节标题语义重复的插件
/// chip；8dp 栅格；展开区规范 48dp 触控行。
class _AgentTile extends StatefulWidget {
  final Map<String, dynamic> agent;
  final ValueChanged<bool> onToggle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final bool editable;
  final bool enabled;

  /// 非空=内置/插件覆盖目标（点行展开配置区）；null=不显示。
  final _InlineOverride? inlineOverride;

  const _AgentTile({
    required this.agent,
    required this.onToggle,
    required this.onEdit,
    required this.onDelete,
    this.editable = true,
    required this.enabled,
    this.inlineOverride,
  });

  @override
  State<_AgentTile> createState() => _AgentTileState();
}

class _AgentTileState extends State<_AgentTile> {
  bool _expanded = false;

  /// agent.color（服务端调色板名）→ 色点；未知名/缺失返回 null（不画）。
  static Color? _agentDotColor(Object? raw) {
    switch ('${raw ?? ''}') {
      case 'blue':
        return const Color(0xFF3B82F6);
      case 'cyan':
        return const Color(0xFF06B6D4);
      case 'green':
        return const Color(0xFF22C55E);
      case 'red':
        return const Color(0xFFEF4444);
      case 'orange':
        return const Color(0xFFF97316);
      case 'purple':
        return const Color(0xFFA855F7);
      case 'pink':
        return const Color(0xFFEC4899);
      case 'yellow':
        return const Color(0xFFEAB308);
      default:
        return null;
    }
  }

  String _modelLabel(String value) {
    final hit = widget.inlineOverride?.models
        .where((m) => '${m['value']}' == value)
        .firstOrNull;
    if (hit != null) return '${hit['name']}';
    final slash = value.indexOf('/');
    return slash > 0 ? value.substring(slash + 1) : value;
  }

  String? get _summaryLine {
    // 2026-11-05 反馈①：副标题恒显 description（官方 SubagentsSection
    // L554-556 同款恒显+两行截断）——覆盖目标的「模型 · 继承默认」此前
    // 把它顶掉，恰好 general-purpose/Explore 与全部插件行全中（用户
    // 「看不出是什么类型的子代理」）；模型/思考覆盖状态由展开区行内
    // chips 承载（验收#17 形态），信息不丢。
    final d = '${widget.agent['description'] ?? ''}';
    return d.isEmpty ? null : d;
  }

  @override
  Widget build(BuildContext context) {
    final agent = widget.agent;
    final enabled = widget.enabled;
    final o = widget.inlineOverride;
    final summary = _summaryLine;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: context.colors.border),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('subagent-${agent['id']}'),
          // 自定义行整行点进编辑器；内置/插件行点按=展开/收起配置区
          //（的行内 chips 形态被 验收#17 重排推翻）。
          onTap: widget.editable
              ? widget.onEdit
              : (o == null
                    ? null
                    : () => setState(() => _expanded = !_expanded)),
          borderRadius: BorderRadius.circular(AppRadius.sm),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // 官方行首 36dp 圆角图标砖（底色比卡片暗一档反转对比）。
                    // 2026-11-05 反馈①：agent.color 存在时右下角画颜色点
                    //（官方 SubagentsSection L540-545 对位；内置
                    // general-purpose=blue / Explore=cyan 服务端定义）——
                    // 同一机器人轮廓下给出类型身份的可扫读差异。
                    Builder(
                      builder: (dotCtx) {
                        final agentColor = _agentDotColor(agent['color']);
                        final icon = Icon(
                          Icons.smart_toy_outlined,
                          size: 18,
                          color: context.colors.foregroundSubtle,
                        );
                        if (agentColor == null) {
                          return Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: context.colors.background,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: icon,
                          );
                        }
                        return Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: context.colors.background,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Center(child: icon),
                              Positioned(
                                right: -2,
                                bottom: -2,
                                child: Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: agentColor,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: context.colors.card,
                                      width: 2,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${agent['name']}',
                            translate: false,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: AppType.uiBase,
                              fontWeight: FontWeight.w500,
                              color: enabled
                                  ? context.colors.foreground
                                  : context.colors.foregroundSubtlest,
                            ),
                          ),
                          if (summary != null && summary.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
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
                    ),
                    const SizedBox(width: 8),
                    // 行尾启停开关只给用户作用域的可编辑档案（官方
                    // supportsEnabledToggle 同口径：disabledAgentIds 只作用
                    // 于用户作用域的自定义档案，内置/插件照常生效）——user
                    // 作用域安装的插件行不落本分支，与其它不可切行一样出
                    // 展开箭头。⋮ 菜单给全部可编辑行（工作区作用域的自定义
                    // 档案同样可编辑/删除）。开关与 ⋮ 菜单同 32dp 宽槽对齐。
                    if (widget.editable) ...[
                      if ('${agent['scope'] ?? 'user'}' == 'user')
                        SizedBox(
                          width: 32,
                          height: 22,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Switch(
                              value: enabled,
                              onChanged: widget.onToggle,
                            ),
                          ),
                        ),
                      SizedBox(
                        width: 32,
                        height: 40,
                        child: PopupMenuButton<String>(
                          padding: EdgeInsets.zero,
                          onSelected: (v) =>
                              v == 'edit' ? widget.onEdit() : widget.onDelete(),
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'edit', child: Text('编辑')),
                            PopupMenuItem(value: 'delete', child: Text('删除')),
                          ],
                        ),
                      ),
                    ] else if (o != null)
                      SizedBox(
                        width: 28,
                        height: 32,
                        child: Center(
                          child: Icon(
                            _expanded ? Icons.expand_less : Icons.expand_more,
                            size: 20,
                            color: context.colors.foregroundSubtle,
                          ),
                        ),
                      ),
                  ],
                ),
                // 展开配置区（内置/插件行）：「模型/思考档」两只规范行，
                // 44dp+ 触控目标；左列自适应宽度禁止英文断词。
                if (o != null && _expanded) ...[
                  Divider(height: 18, color: context.colors.border),
                  _ModelPickerRow(
                    rowKey: 'override-model-${widget.agent['id']}',
                    rowLabel: '模型',
                    label: o.modelValue != null
                        ? _modelLabel(o.modelValue!)
                        : o.supportsFollowMain
                        ? (o.mode == SubagentModelMode.followMain
                              ? tr('跟随主模型')
                              : tr('默认（自动匹配）'))
                        : tr('继承默认'),
                    catalog: o.models,
                    currentValue: o.modelValue,
                    supportsFollowMain: o.supportsFollowMain,
                    inheritParent: o.mode == SubagentModelMode.followMain,
                    enabled: !o.saving,
                    onSelected: o.onPickModel,
                  ),
                  _overrideRow(
                    context: context,
                    chipKey: 'override-thought',
                    rowLabel: '思考档',
                    label: o.thought == null
                        ? tr('继承')
                        : _thoughtLevelLabel(o.thought!),
                    enabled: !o.saving && o.baseModelValue != null,
                    items: [
                      ('', tr('继承')),
                      for (final l in o.thoughtLevels)
                        (l, _thoughtLevelLabel(l)),
                    ],
                    initialValue: o.thought,
                    onSelected: o.onPickThought,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 展开区规范下拉行（48dp 触控）：行首灰 label+当前值+箭头。
  Widget _overrideRow({
    required BuildContext context,
    required String chipKey,
    required String rowLabel,
    required String label,
    required List<(String, String)> items,
    required String? initialValue,
    required void Function(String? value) onSelected,
    bool enabled = true,
  }) {
    final dim = enabled ? 1.0 : 0.62;
    return Opacity(
      opacity: dim,
      child: PopupMenuButton<String>(
        key: ValueKey('$chipKey-${widget.agent['id']}'),
        initialValue: initialValue,
        enabled: enabled,
        constraints: const BoxConstraints(maxWidth: 280),
        onSelected: (v) => onSelected(v.isEmpty ? null : v),
        itemBuilder: (_) => [
          for (final (value, name) in items)
            PopupMenuItem(
              value: value,
              height: 40,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name,
                    translate: false,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: AppType.uiCaption),
                  ),
                  // 当前值打勾：菜单展开时会盖住行内的当前值，没有标记
                  // 看不出选的是哪档（英文文案更宽时整行都被盖住）。
                  // 「继承」项的值是空串，而当前值为 null：两者同义。
                  if (value == (initialValue ?? '')) ...[
                    const SizedBox(width: 8),
                    Icon(Icons.check, size: 16, color: context.colors.brandAccent),
                  ],
                ],
              ),
            ),
        ],
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.only(left: 4, top: 8, bottom: 8),
            child: Row(
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 56),
                  child: Text(
                    rowLabel,
                    softWrap: false,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: AppType.uiCaption,
                      color: context.colors.foregroundSubtle,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    translate: false,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppType.uiCaption,
                      fontWeight: FontWeight.w500,
                      color: context.colors.foreground,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                SizedBox(
                  width: 28,
                  child: Center(
                    child: Icon(
                      Icons.arrow_drop_down,
                      size: 18,
                      color: context.colors.foregroundSubtle,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 打开子代理模型分组选择弹层；返回所选 value（空串=默认/清除覆盖，
/// [kSubagentFollowMainValue]=跟随主模型，null=dismiss 未改）。
/// design_guard 守卫与 [_ModelPickerRow] 共用入口。
Future<String?> showSubagentModelSheet(
  BuildContext context, {
  required List<Map<String, dynamic>> catalog,
  String? currentValue,
  bool supportsFollowMain = false,
  bool inheritParent = false,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    // 对抗审查发现：SafeArea（滚到底不被手势条遮挡）+ 滚动体高度上限
    // ——两项均为 composer showModelSheet 对位保护（isScrollControlled
    // 下无界 SingleChildScrollView 会恒占满全屏高）。
    builder: (sheetContext) => SafeArea(
      child: _SubagentModelSheet(
        catalog: catalog,
        currentValue: currentValue,
        supportsFollowMain: supportsFollowMain,
        inheritParent: inheritParent,
      ),
    ),
  );
}

/// 1.0.9 验收：模型选择行（点按开 provider 分组弹层）。
/// 行形态与 [_overrideRow] 一致（48dp 触控、行首灰 label+当前值+箭头），
/// 选择面走 [_SubagentModelSheet]——与输入框模型弹层同范式（provider
/// 分组+套餐徽标+组头折叠），取代此前平铺下拉。
class _ModelPickerRow extends StatelessWidget {
  final String rowKey;
  final String rowLabel;
  final String label;
  final List<Map<String, dynamic>> catalog;
  final String? currentValue;
  final bool supportsFollowMain;
  final bool inheritParent;
  final bool enabled;
  final void Function(String? value) onSelected;

  const _ModelPickerRow({
    required this.rowKey,
    required this.rowLabel,
    required this.label,
    required this.catalog,
    required this.currentValue,
    this.supportsFollowMain = false,
    this.inheritParent = false,
    this.enabled = true,
    required this.onSelected,
  });

  Future<void> _open(BuildContext context) async {
    final picked = await showSubagentModelSheet(
      context,
      catalog: catalog,
      currentValue: currentValue,
      supportsFollowMain: supportsFollowMain,
      inheritParent: inheritParent,
    );
    if (picked == null) return; // dismiss=不改
    onSelected(picked.isEmpty ? null : picked);
  }

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1.0 : 0.62,
      child: InkWell(
        key: ValueKey(rowKey),
        borderRadius: BorderRadius.circular(AppRadius.sm),
        onTap: enabled ? () => _open(context) : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.only(left: 4, top: 8, bottom: 8),
            child: Row(
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 56),
                  child: Text(
                    rowLabel,
                    softWrap: false,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: AppType.uiCaption,
                      color: context.colors.foregroundSubtle,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    translate: false,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppType.uiCaption,
                      fontWeight: FontWeight.w500,
                      color: context.colors.foreground,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                SizedBox(
                  width: 28,
                  child: Center(
                    child: Icon(
                      Icons.arrow_drop_down,
                      size: 18,
                      color: context.colors.foregroundSubtle,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// provider 分组模型选择弹层（composer _ModelSheet 的子代理对位版）：
/// 复用其纯函数族（providerGroupKey/planBadgeOf/providerShortLabel/
/// groupDisambigSuffix/isPlanProvider），交互=组头折叠+选中组默认展开；
/// 首行恒为「继承默认」（空串值，由 [_ModelPickerRow] 映射 null）。
class _SubagentModelSheet extends StatefulWidget {
  final List<Map<String, dynamic>> catalog;
  final String? currentValue;
  final bool supportsFollowMain;
  final bool inheritParent;

  const _SubagentModelSheet({
    required this.catalog,
    required this.currentValue,
    this.supportsFollowMain = false,
    this.inheritParent = false,
  });

  @override
  State<_SubagentModelSheet> createState() => _SubagentModelSheetState();
}

class _SubagentModelSheetState extends State<_SubagentModelSheet> {
  final _collapsedByGroup = <String, bool>{};

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // 同 provider 内按 modelId 去重（composer modelDedupKey 语义）。
    final seen = <String>{};
    final values = <ConfigOptionValue>[];
    for (final m in widget.catalog) {
      final v = ConfigOptionValue.fromMap(m);
      if (!seen.add(modelDedupKey(v))) continue;
      values.add(v);
    }
    final groups = <String, List<ConfigOptionValue>>{};
    for (final v in values) {
      groups.putIfAbsent(providerGroupKey(v), () => []).add(v);
    }
    // 组头：短名+套餐徽标；label+badge 碰撞加消歧后缀（composer 同款）。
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
    // 排序：套餐组按 label 字母序在前，其余原序在后（composer 同款）。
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
    // 选中值所在组默认展开；无选中=首组。
    final selectedGroup = ordered
        .where((g) => g.value.any((v) => v.value == widget.currentValue))
        .map((g) => g.key)
        .firstOrNull;
    // 对抗审查发现：空目录（装载窗口期/装载失败）时 ordered.first
    // 抛 StateError——composer 原版由上游 options.isEmpty 早退保护，
    // 本弹层的「继承默认」恒首行语义=空目录只渲染该行，不崩。
    final defaultOpen = ordered.isEmpty ? null : selectedGroup ?? ordered.first.key;
    bool collapsed(String key) =>
        _collapsedByGroup[key] ?? (key != defaultOpen);

    Widget header(String key) {
      final meta = groupMeta[key]!;
      return InkWell(
        key: ValueKey('subagent-model-group-$key'),
        borderRadius: BorderRadius.circular(AppRadius.sm),
        onTap: () => setState(() => _collapsedByGroup[key] = !collapsed(key)),
        child: Padding(
          padding: const EdgeInsets.only(left: 4, top: 10, bottom: 4, right: 8),
          child: Row(
            children: [
              Icon(
                collapsed(key) ? Icons.expand_more : Icons.expand_less,
                size: 18,
                color: c.foregroundSubtle,
              ),
              const SizedBox(width: 2),
              Expanded(
                child: Row(
                  children: [
                    if (meta.label.isNotEmpty) ...[
                      Flexible(
                        child: Text(
                          meta.label,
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
                    ],
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: c.brandAccent.withValues(alpha: AppAlpha.faint),
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                      ),
                      child: Text(
                        meta.badge,
                        translate: false,
                        style: TextStyle(
                          fontSize: AppType.uiXs,
                          // 深色目检（对抗审查发现）：brandAccent 在 8% 淡底上
                          // 4.33:1 略低于小字 AA 线；亮蓝档 5.92:1（浅色=本尊）。
                          color: c.brandAccentBright,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 16),
                child: Text(
                  '${groups[key]!.length}',
                  translate: false,
                  softWrap: false,
                  maxLines: 1,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    fontSize: AppType.uiXs,
                    color: c.foregroundSubtle,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    Widget modelRow(ConfigOptionValue v) {
      final selected = v.value == widget.currentValue;
      return InkWell(
        key: ValueKey('subagent-model-option-${v.value}'),
        onTap: () => Navigator.of(context).pop(v.value),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Padding(
          padding: const EdgeInsets.only(left: 24, top: 9, bottom: 9, right: 8),
          child: Row(
            children: [
              // 视觉标签紧跟模型名右侧（对齐桌面端）；长名省略号让位，✓ 独居行尾。
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        v.name,
                        translate: false,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppType.uiBase,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: selected ? c.brandAccent : c.foreground,
                        ),
                      ),
                    ),
                    if (modelValueShowsVision(v)) ...[
                      const SizedBox(width: 6),
                      const ModelVisionBadge(),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              // 尾槽恒占位（选中/非选中同宽）。
              SizedBox(
                width: 16,
                child: selected
                    ? Icon(Icons.check, size: 16, color: c.brandAccent)
                    : null,
              ),
            ],
          ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 4, left: 4),
            child: Text(
              tr('选择模型'),
              style: TextStyle(
                fontSize: AppType.uiBase,
                fontWeight: FontWeight.w600,
                color: c.foreground,
              ),
            ),
          ),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 460),
              child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 首行：内置三态为「默认（自动匹配）」，插件两态为「继承默认」
                  // （空串值，由 [_ModelPickerRow] 映射 null=清除覆盖）。
                  Builder(
                    builder: (_) {
                      final isDefaultSelected =
                          widget.currentValue == null &&
                          !(widget.supportsFollowMain && widget.inheritParent);
                      return InkWell(
                        key: const ValueKey('subagent-model-inherit'),
                        onTap: () => Navigator.of(context).pop(''),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 44),
                          child: Padding(
                            padding: const EdgeInsets.only(
                              left: 4,
                              top: 9,
                              bottom: 9,
                              right: 8,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        widget.supportsFollowMain
                                            ? '默认（自动匹配）'
                                            : '继承默认',
                                        style: TextStyle(
                                          fontSize: AppType.uiBase,
                                          fontWeight: isDefaultSelected
                                              ? FontWeight.w600
                                              : FontWeight.w400,
                                          color: isDefaultSelected
                                              ? c.brandAccent
                                              : c.foreground,
                                        ),
                                      ),
                                      if (widget.supportsFollowMain)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 2,
                                          ),
                                          child: Text(
                                            '编程套餐的 GLM-5.4 / GLM-5.3 会话用 GLM-5.3-Flash，其余跟随主模型',
                                            style: TextStyle(
                                              fontSize: AppType.uiXs,
                                              color: c.foregroundSubtle,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                SizedBox(
                                  width: 16,
                                  child: isDefaultSelected
                                      ? Icon(
                                          Icons.check,
                                          size: 16,
                                          color: c.brandAccent,
                                        )
                                      : null,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  // 4.1.2 内置子智能体第二态「跟随主模型」（插件子代理不显示）。
                  if (widget.supportsFollowMain)
                    Builder(
                      builder: (_) {
                        final isFollowSelected =
                            widget.currentValue == null && widget.inheritParent;
                        return InkWell(
                          key: const ValueKey('subagent-model-follow-main'),
                          onTap: () => Navigator.of(
                            context,
                          ).pop(kSubagentFollowMainValue),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 44),
                            child: Padding(
                              padding: const EdgeInsets.only(
                                left: 4,
                                top: 9,
                                bottom: 9,
                                right: 8,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          '跟随主模型',
                                          style: TextStyle(
                                            fontSize: AppType.uiBase,
                                            fontWeight: isFollowSelected
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                            color: isFollowSelected
                                                ? c.brandAccent
                                                : c.foreground,
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 2,
                                          ),
                                          child: Text(
                                            '始终使用当前会话的主模型',
                                            style: TextStyle(
                                              fontSize: AppType.uiXs,
                                              color: c.foregroundSubtle,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  SizedBox(
                                    width: 16,
                                    child: isFollowSelected
                                        ? Icon(
                                            Icons.check,
                                            size: 16,
                                            color: c.brandAccent,
                                          )
                                        : null,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  if (ordered.isNotEmpty)
                    Divider(height: 12, color: c.border),
                  for (final g in ordered) ...[
                    header(g.key),
                    if (!collapsed(g.key))
                      for (final v in g.value) modelRow(v),
                  ],
                ],
              ),
            ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 子智能体编辑器（新建/更新共用）。SubAgentConfig 核心字段。
class _AgentEditorSheet extends StatefulWidget {
  final Map<String, dynamic>? agent;

  const _AgentEditorSheet({this.agent});

  @override
  State<_AgentEditorSheet> createState() => _AgentEditorSheetState();
}

class _AgentEditorSheetState extends State<_AgentEditorSheet> {
  late final _name = TextEditingController(
    text: '${widget.agent?['name'] ?? ''}',
  );
  late final _description = TextEditingController(
    text: '${widget.agent?['description'] ?? ''}',
  );
  late final _systemPrompt = TextEditingController(
    text: '${widget.agent?['systemPrompt'] ?? ''}',
  );
  late final _tools = TextEditingController(
    text: ((widget.agent?['tools'] as List?) ?? []).join(', '),
  );
  late final _maxTurns = TextEditingController(
    text: '${widget.agent?['maxTurns'] ?? ''}',
  );
  // 官方 4.2.0（SubagentsSection.tsx:959-981）：字符错误输入时实时显示；
  // 长度、保留名错误在点过一次保存后显示。
  bool _nameSubmitted = false;
  String? _descriptionError;
  String? _promptError;

  /// 名称输入框当前的错误（未翻译的中文源串，显示处过 tr）；null=无错误。
  String? get _nameError {
    final name = _name.text.trim();
    final problem =
        subagentNameLiveProblem(name) ??
        (_nameSubmitted ? subagentNameSubmitProblem(name) : null);
    return problem == null
        ? null
        : subagentNameProblemText(problem, name: name);
  }

  /// （WR 对齐）：模型/思考档（官方 SubAgentConfig.modelSelection；
  /// 目录源=当前活跃会话的 getTaskConfigOptions，与模型面板同源）。
  String? _selectedModel; // "providerId/modelId" 或 null=继承默认
  String? _selectedThought;
  List<Map<String, dynamic>> _modelCatalog = const [];
  List<String> _thoughtLevels = const [];

  /// 官方 AGENT_COLORS（SubagentsSection.tsx:1063-1094）。
  static const _agentColors = [
    '#6366f1',
    '#8b5cf6',
    '#ec4899',
    '#f43f5e',
    '#f97316',
    '#eab308',
    '#22c55e',
    '#06b6d4',
  ];
  String? _color;

  @override
  void initState() {
    super.initState();
    final ms = widget.agent?['modelSelection'];
    if (ms is Map) {
      final p = '${ms['providerId'] ?? ms['provider'] ?? ''}';
      final m = '${ms['modelId'] ?? ms['model'] ?? ''}';
      if (m.isNotEmpty) {
        _selectedModel = p.isEmpty ? m : '$p/$m';
      }
      final msOptions = ms['options'];
      _selectedThought = msOptions is Map && msOptions['reasoningLevel'] != null
          ? '${msOptions['reasoningLevel']}'
          : null;
    }
    _color = widget.agent?['color'] == null
        ? null
        : '${widget.agent!['color']}';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadCatalog();
    });
  }

  Future<void> _loadCatalog() async {
    try {
      final app = AppStateScope.of(context);
      // 宿主级 model-selection 目录（2026-10-27 真机验收）：不要求活跃
      // 会话——设置页直接新建/编辑子代理时也能设置默认模型与思考档；
      // 旧 getTaskConfigOptions 在无会话时目录为空，只剩"继承默认"。
      final options = await app.modelSelectionOptions();
      if (!mounted) return;
      final models = <Map<String, dynamic>>[];
      final thought = <String>{};
      for (final o in options) {
        final dyn = o as dynamic;
        final id = '${dyn.id}'.toLowerCase();
        if (!id.contains('model')) continue;
        for (final v in dyn.options) {
          // 目录条目整体携带（同页面 _loadCatalog：ConfigOptionValue.toRaw
          // 单源，分组/套餐/视觉事实不逐字段手抄）。
          models.add({
            ...v.toRaw(),
            'providerId': v.modelProviderId,
            'thoughtLevels': v.modelThoughtLevels,
          });
          for (final level in v.modelThoughtLevels) {
            thought.add('$level');
          }
        }
      }
      setState(() {
        _modelCatalog = models;
        _thoughtLevels = thought.toList();
      });
    } catch (_) {
      // 目录不可用：模型/思考档保持"继承默认"可用。
    }
  }

  List<String> _thoughtForModel(String? modelValue) {
    if (modelValue == null) return _thoughtLevels;
    final entry = _modelCatalog.where((m) => m['value'] == modelValue).toList();
    if (entry.isEmpty) return _thoughtLevels;
    final levels = entry.first['thoughtLevels'] as List;
    return [for (final l in levels) '$l'];
  }

  Map<String, dynamic> _buildModelSelection() {
    // 官方 modelSelectionSchema（strict）：{providerId, modelId,
    // options?: {reasoningLevel}}——思考档在 options.reasoningLevel，
    // 顶层多余字段（如 thoughtLevel）会被 strict 拒（复查抓出）。
    final v = _selectedModel!;
    final slash = v.indexOf('/');
    return {
      if (slash > 0) 'providerId': v.substring(0, slash),
      'modelId': slash > 0 ? v.substring(slash + 1) : v,
      if (_selectedThought != null)
        'options': {'reasoningLevel': _selectedThought},
    };
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _systemPrompt.dispose();
    _tools.dispose();
    _maxTurns.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.agent == null ? '新建子智能体' : '编辑子智能体',
            style: const TextStyle(fontSize: AppType.uiLg),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _name,
            // 字符错误实时显示：每次输入重算（官方 nameCharactersInvalid）。
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: tr('名称'),
              errorText: _nameError == null ? null : tr(_nameError!),
              // 没有错误时常驻规则提示；提示与错误在窄屏都会折行，给足
              // 行数，不用省略号截断。
              helperText: tr(kSubagentNameHint),
              helperMaxLines: 3,
              errorMaxLines: 3,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
          // 名称框下多了一行提示／错误文案，与下一个字段的标签之间要留够
          // 间距，否则两行小字会被连读成一段（两处复核均报同一问题）。
          const SizedBox(height: 12),
          TextField(
            controller: _description,
            decoration: InputDecoration(
              labelText: tr('描述（一句话）'),
              errorText: _descriptionError == null
                  ? null
                  : tr(_descriptionError!),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _systemPrompt,
            maxLines: 5,
            decoration: InputDecoration(
              labelText: tr('系统提示词'),
              errorText: _promptError == null ? null : tr(_promptError!),
              border: const OutlineInputBorder(),
              isDense: true,
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _tools,
            decoration: InputDecoration(
              labelText: tr('工具白名单（逗号分隔，留空=全部）'),
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _maxTurns,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: tr('最大轮数（可选）'),
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          // 颜色（官方 8 色对位）。
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in _agentColors)
                GestureDetector(
                  // 点击已选颜色=取消选择。
                  onTap: () => setState(() => _color = _color == c ? null : c),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: Color(int.parse('FF${c.substring(1)}', radix: 16)),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: _color == c
                            ? context.colors.foreground
                            : Colors.transparent,
                        width: 2.5,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          // →1.0.9 验收：模型选择改分组弹层（provider 分组+套餐
          // 徽标，与输入框模型弹层同范式）；空目录=只有「继承默认」。
          Align(
            alignment: Alignment.centerLeft,
            child: _ModelPickerRow(
              rowKey: 'editor-model-picker',
              rowLabel: '模型',
              label: _selectedModel == null
                  ? tr('继承默认')
                  : (_modelCatalog
                          .where((m) => '${m['value']}' == _selectedModel)
                          .firstOrNull?['name'] as String?) ??
                        _selectedModel!,
              catalog: _modelCatalog,
              currentValue: _selectedModel,
              onSelected: (v) => setState(() {
                _selectedModel = v;
                _selectedThought = null;
              }),
            ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String?>(
            initialValue:
                _thoughtForModel(_selectedModel).contains(_selectedThought)
                ? _selectedThought
                : null,
            decoration: InputDecoration(
              labelText: tr('思考强度（默认继承）'),
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              const DropdownMenuItem(value: null, child: Text('继承默认')),
              for (final lv in _thoughtForModel(_selectedModel))
                DropdownMenuItem(value: lv, child: Text(lv)),
            ],
            onChanged: (v) => setState(() => _selectedThought = v),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: context.colors.brand,
                  foregroundColor: context.colors.onBrand,
                ),
                onPressed: () {
                  // 官方校验（SubagentsSection.tsx:929-959；4.2.0 起保留名
                  // 两边转小写比较）：名称规则见 core/subagent_name_rules.dart。
                  // 点过保存后各字段错误由当前值派生，一次把不合规的都标出来。
                  final name = _name.text.trim();
                  final desc = _description.text.trim();
                  final prompt = _systemPrompt.text.trim();
                  setState(() {
                    _nameSubmitted = true;
                    _descriptionError = desc.isEmpty ? '描述不能为空' : null;
                    _promptError = prompt.isEmpty ? '系统提示词不能为空' : null;
                  });
                  if (_nameError != null ||
                      _descriptionError != null ||
                      _promptError != null) {
                    return;
                  }
                  final maxTurns = int.tryParse(_maxTurns.text.trim());
                  Navigator.pop(context, {
                    'name': name,
                    'description': desc,
                    'systemPrompt': prompt,
                    // 全角/半角逗号都认（中文输入法默认全角， #7）
                    'tools': _tools.text
                        .split(RegExp(r'[,，]'))
                        .map((t) => t.trim())
                        .where((t) => t.isNotEmpty)
                        .toList(),
                    if (maxTurns != null) 'maxTurns': maxTurns,
                    if (_color != null) 'color': _color,
                    if (_selectedModel != null && _selectedModel!.contains('/'))
                      'modelSelection': _buildModelSelection(),
                  });
                },
                child: const Text('保存'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}


/// 内置/插件子智能体的「模型/思考档覆盖」弹层（官方行内覆盖控件对位；
/// 官方不开放这些只读档案的全字段编辑——插件 md 升级会被覆写）。
