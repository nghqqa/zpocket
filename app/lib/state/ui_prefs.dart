import 'dart:async' show Completer, unawaited;
import 'dart:convert';

import 'package:flutter/foundation.dart';

// ignore: unused_import
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/external_quota.dart';
import '../core/official_account_quota.dart';
import '../core/oem_vendor.dart'
    show kQrPreviewAuto, normalizeQrPreviewMode;
import '../transport/id.dart' show generateUuid;

/// UI 偏好（阶段 2 波次 1）：工具调用显示开关（需求池 #1，设置页第一项）。
/// 默认显示（与桌面端工具组默认可见一致）；关闭后消息流隐藏 edit/bash/
/// read/write 等工具活动，仅保留思考条与正文。
class UiPrefs extends ChangeNotifier {
  UiPrefs({FlutterSecureStorage? storage})
    // iOS Keychain 定档（早前批次）：first_unlock_this_device=
    // 首次解锁后即可读（前台通知等场景不因锁屏读挂）+ 条目不随
    // iCloud/迁移备份恢复到其他设备——对齐 Android allowBackup=false
    // 隐私口径。aOptions 缺省=Android 行为零变化。
    : _storage = storage ??
        const FlutterSecureStorage(
          iOptions: IOSOptions(
            accessibility: KeychainAccessibility.first_unlock_this_device,
          ),
        );

  static const _keyShowToolCalls = 'ui.showToolCalls';
  static const _keyLastModel = 'ui.lastModel'; // "providerId/modelId"
  static const _keyLastThought = 'ui.lastThought';
  static const _keyAlertsEnabled = 'ui.alertsEnabled';
  static const _keyMuteApprovals = 'ui.muteApprovals';
  static const _keyMuteTasks = 'ui.muteTasks';
  static const _keyMuteGoals = 'ui.muteGoals';

  /// 任务完成横幅（orientation-unlock-1 批，用户 vivo 真机反馈「任务
  /// 完成只有震动+锁屏内容、无顶部横幅」——tasks 渠道 default 档为
  /// 2026-10-20 通知设计拍板「完成不打断」）：默认关保持原语义；开后
  /// 任务完成走高优渠道顶部横幅。
  static const _keyTaskHeadsUp = 'ui.taskHeadsUp';

  /// 扫码实时预览模式偏好（qr-preview-oem-1）：auto|preview|no_preview。
  static const _keyQrPreviewMode = 'ui.qrPreviewMode';

  /// 外部订阅额度配置（JSON {providerId: {apiKey, baseUrl?}}，存于
  /// FlutterSecureStorage 硬件加密区，默认空）。
  static const _keyExternalQuotas = 'ui.externalQuotas';

  static const _keyFollowupMode = 'ui.followupMode'; // queue|guide
  static const _keyVoiceApiKey = 'ui.voiceApiKey';
  static const _keyVoiceRefine = 'ui.voiceRefine';
  static const _keyVoiceApiProvider = 'ui.voiceApiProvider';

  /// 深色模式批 2（ 拍板③）：主题档位 system|light|dark，
  /// 默认跟随系统；设置页三档开关为唯一出口，重启保持、切换即时生效。
  static const _keyThemeMode = 'ui.themeMode';
  static const _keyLocalePreference = 'ui.localePreference';
  static const _keyCodeHighlight = 'ui.codeHighlight';

  /// multi-account-ux-1 批4（2026-11-04 拍板）：首页显示其他电脑任务
  /// （缓存快照）——默认关。实现纯读 LocalCacheStore，不建连接不订阅。
  static const _keyShowOtherComputers = 'ui.showOtherComputers';

  /// （2026-10-24 修复批）：Start Plan 低额提醒"展示即记录"持久化
  /// （官方 startPlanQuotaReminderStore 语义）——值=JSON {reminderKey:
  /// expiresAt}，到期判据用快照时间（毫秒），不信任设备时钟。
  static const _keyQuotaReminders = 'ui.quotaReminders';

  /// 项目排序（2026-10-26 拍板③，官方 preferences.reorder 同语义=本地
  /// 界面偏好不同步）：值=JSON {deviceSid: [projectId…]}——按电脑分开记。
  static const _keyProjectOrders = 'ui.projectOrders';

  /// 提问自动采纳（官方
  /// askUserQuestionAutoResolutionEnabled 同款默认开）——经
  /// zcode-agent.syncAppRuntimePreferences 下发 CLI。
  static const _keyAskAutoResolution = 'ui.askAutoResolution';

  /// 任务主页折叠组（官方 localStorage 每项目
  /// expanded 对位；JSON 数组，全局集合）。
  static const _keyHomeCollapsedGroups = 'ui.homeCollapsedGroups';

  /// 2026-11-05 反馈③：悬浮球长按菜单一次性引导已展示（展示即记，
  /// 不再打扰）。
  static const _keyFabMenuHintShown = 'ui.fabMenuHintShown';

  /// 早前批次：宽屏双栏左栏收起态（vivo X Fold 6 真机
  /// 反馈「左栏没有展开收起选项」）——收起后右栏全宽，顶栏同位钮切换。
  static const _keyDualPaneCollapsed = 'ui.dualPaneCollapsed';

  /// 应用锁（app-lock-1）：方式三态/自动锁定秒数（0=立即）/锁定期
  /// FLAG_SECURE 防缩略图泄露/PIN 盐+哈希（不存明文）。
  static const _keyAppLockMode = 'ui.appLockMode';
  static const _keyAppLockAutoLockSeconds = 'ui.appLockAutoLockSeconds';
  static const _keyAppLockSecureFlag = 'ui.appLockSecureFlag';
  static const _keyAppLockPinSalt = 'ui.appLockPinSalt';
  static const _keyAppLockPinHash = 'ui.appLockPinHash';

  /// （早前批次，对抗审查混搭形态根治）：PIN 材料单键 JSON 存储
  ///（{salt,hash} 一次写入≈原子）。旧两键分写存在「新盐+旧哈希」混搭
  /// 窗口——静态健康检查通过但新旧 PIN 验算全败，mode=pin 冷启动即
  /// 整 app 锁死。读取：单键在场且可解析则以它为准；仅当单键缺席才回
  /// 落旧两键（并即迁移：写单键+清旧键）。
  static const _keyAppLockPinMaterial = 'ui.appLockPinMaterial';

  /// 应用内更新（in-app-update-1）：开关（默认开）+上次自动检查时刻
  /// （epoch 毫秒；24h 节流静默检查）。
  static const _keyUpdateInAppEnabled = 'ui.updateInAppEnabled';
  static const _keyUpdateLastCheckAt = 'ui.updateLastCheckAt';

  /// 应用内更新源：auto=双通道测速择优 / selfhost=自有服务器（国内快）
  /// / github=GitHub Releases（海外快）。三处发布同一构建。
  static const _keyUpdateSource = 'ui.updateSource';

  /// 早前批次：本安装的设备标识（官方营销投放 X-Device-Mid，
  /// UUID）——懒生成懒读（营销拉取时才用），不进启动并行读清单。
  static const _keyDeviceMid = 'ui.deviceMid';
  static const _keyUsageQuickLayout = 'ui.usageQuickLayout';
  static const _keyOfficialQuotaCache = 'ui.officialQuotaCache';
  static const _keyLastSeenWhatsNewVersion = 'ui.lastSeenWhatsNewVersion';

  /// 官方福利未领提醒通知开关（默认开；）。
  static const _keyNotifyWelfare = 'ui.notifyWelfare';

  /// 官方福利功能总开关（默认关）：控制首页福利卡、福利活动拉取/领取、
  /// 福利中心与福利提醒通知，不波及基础订阅用量与已生效福利包余额查询。
  static const _keyWelfareEnabled = 'ui.welfareEnabled';

  final FlutterSecureStorage _storage;
  bool _showToolCalls = true;
  bool _fabMenuHintShown = false;
  bool _dualPaneCollapsed = false;
  String _appLockMode = 'none';
  int _appLockAutoLockSeconds = 60;
  bool _appLockSecureFlag = true;
  bool _updateInAppEnabled = true;
  bool _loadedFlag = false;
  int _updateLastCheckAt = 0;
  String _updateSource = 'auto';
  String? _appLockPinSalt;
  String? _appLockPinHash;
  String? _lastModel;
  String? _lastThought;
  String _themeMode = 'system';
  String _localePreference = 'system';
  bool _codeHighlightEnabled = true;
  bool _showOtherComputers = false;
  Map<String, int> _quotaReminders = {};
  Map<String, List<String>> _projectOrders = {};
  Map<String, ExternalQuotaProviderConfig> _externalQuotas = {};
  UsageQuickLayoutPrefs _usageQuickLayout = UsageQuickLayoutPrefs.defaults;
  Map<String, CachedOfficialQuota> _officialQuotaCache = {};
  String? _lastSeenWhatsNewVersion;

  /// "审批提醒"（阶段 3 第二段）：开=安卓前台服务保连接常驻（后台也
  /// 实时通知）；关（默认）=退后台约 90 秒断开连接，回前台秒连。
  bool _alertsEnabled = false;
  bool _muteApprovals = false;
  bool _muteTasks = false;
  bool _muteGoals = false;
  bool _notifyWelfare = true;
  bool _welfareEnabled = false;

  /// 任务完成横幅（默认关——「完成不打断」原语义不变）。
  bool _taskHeadsUp = false;

  /// 扫码实时预览模式偏好（默认 auto：按平台与厂商分流）。
  String _qrPreviewMode = kQrPreviewAuto;

  /// 运行中收到新消息的处置（官方 followupMode，queue|guide——设置页为
  /// 用户事实源，SessionPane.tsx:4173-4190 同款：改设置即推送到活跃会话）。
  String _followupMode = 'queue';

  /// 语音输入（ 决策 5；2026-10-19 扩展多提供商）：整理开关
  /// （默认开）+ 用户自己的 API key + 提供商（zhipu/deepseek/kimi，
  /// 默认 zhipu 兼容老配置；无 key/失败退回原文）。
  bool _voiceRefineEnabled = true;
  String? _voiceApiKey;
  String _voiceApiProvider = 'zhipu';

  /// 提问自动采纳（默认开，官方同款）。
  bool _askAutoResolutionEnabled = true;

  /// 任务主页折叠组键集合。
  Set<String> _homeCollapsedGroups = {};
  bool loaded = false;

  bool get showToolCalls => _showToolCalls;

  /// 主题档位（system|light|dark）。原始字符串存储，解析为 ThemeMode
  /// 由 app 层负责（保持 state 层不依赖 material）。
  String get themeMode => _themeMode;

  /// 语言档位（system|zh-CN|en-US），与官方 IntlProvider 三态一致。
  String get localePreference => _localePreference;

  /// 代码语法高亮总开关（批 2-5，默认开；用户 2026-10-23 要求可关）。
  bool get codeHighlightEnabled => _codeHighlightEnabled;
  bool get showOtherComputers => _showOtherComputers;
  bool get alertsEnabled => _alertsEnabled;
  bool get muteApprovals => _muteApprovals;
  bool get muteTasks => _muteTasks;
  bool get muteGoals => _muteGoals;
  bool get notifyWelfare => _notifyWelfare;
  bool get welfareEnabled => _welfareEnabled;
  bool get taskHeadsUp => _taskHeadsUp;
  String get qrPreviewMode => _qrPreviewMode;
  String get followupMode => _followupMode;
  bool get voiceRefineEnabled => _voiceRefineEnabled;
  String? get voiceApiKey => _voiceApiKey;
  String get voiceApiProvider => _voiceApiProvider;

  /// 本安装设备标识（早前批次）：首次读取时生成 UUID 并落盘，
  /// 之后恒返回同值；Future 记忆化+失败态会话内稳定值
  /// （早前批次：此前存储故障时每次调用新 UUID——
  /// X-Device-Mid 属服务端稳定风控维度，逐请求漂移失真；且并發首读
  /// 会生成两个 UUID）。
  Future<String>? _deviceMidFuture;
  Future<String> ensureDeviceMid() =>
      _deviceMidFuture ??= _ensureDeviceMidRaw();

  Future<String> _ensureDeviceMidRaw() async {
    try {
      final existing = await _storage.read(key: _keyDeviceMid);
      final trimmed = existing?.trim() ?? '';
      if (trimmed.isNotEmpty) return trimmed;
      final id = generateUuid();
      final ok = await _persist(_keyDeviceMid, id);
      if (!ok) return id; // 写失败：会话内稳定（不重掷）。
      return id;
    } catch (_) {
      return generateUuid(); // 读失败仅此一次——Future 已记忆化不会重掷。
    }
  }

  /// 上次显式选择的模型（providerId/modelId）与思考档——新建窗口
  /// 默认预选（用户 2026-10-18 需求：不用每次手选）。
  String? get lastModel => _lastModel;
  String? get lastThought => _lastThought;


  /// 按键串行化的写盘队列（防并发 set/clear 同键乱序覆盖磁盘）。
  final Map<String, Future<bool>> _persistQueues = {};

  /// （2026-10-24 修复批）：偏好写失败哨兵——统一 write/delete+catch+
  /// 留痕（此前 12 处 catch(_){} 静默回跳，偏好写失败零信号；内存值仍
  /// 生效，仅本次会话丢失持久化）。
  /// 返回 false=写/删失败（异常吞掉但上浮成败——发布预审：调用方须据
  /// 此决定是否删旧键，防「材料写失败+旧键删除成功」把唯一副本删光）。
  Future<bool> _persist(String key, String? value) {
    final prev = _persistQueues[key] ?? Future<bool>.value(true);
    final next = prev.then((_) async {
      try {
        if (value == null) {
          await _storage.delete(key: key);
        } else {
          await _storage.write(key: key, value: value);
        }
        return true;
      } catch (e) {
        debugPrint('[prefs] write-fail key=$key: $e');
        return false;
      }
    });
    _persistQueues[key] = next;
    return next;
  }

  Future<void>? _loadInFlight;

  Future<void> load() {
    // 幂等/防重入：并发调用共享同一次在飞结果（gate 兜底拉起与
    // main 启动链可能同时到达）。
    return _loadInFlight ??= _loadOnce();
  }

  Future<void> _loadOnce() async {
    try {
    try {
      // （历史注释：曾为 16 键串行 await；现 28 键并行读）（每键一次平台
      // 通道+Keystore 解密往返）阻塞启动链——Future.wait 并行读（键间
      // 无顺序依赖），解码与默认值语义不变。
      // 对抗审查发现：任一键读取异常不得让全部偏好回默认（应用锁静默
      // 关闭的 fail-open 面）——逐键捕获为 null（null=默认值语义不变）。
      final readFutures = <Future<String?>>[
        _storage.read(key: _keyShowToolCalls), // 0
        _storage.read(key: _keyLastModel), // 1
        _storage.read(key: _keyLastThought), // 2
        _storage.read(key: _keyAlertsEnabled), // 3
        _storage.read(key: _keyMuteApprovals), // 4
        _storage.read(key: _keyMuteTasks), // 5
        _storage.read(key: _keyMuteGoals), // 6
        _storage.read(key: _keyFollowupMode), // 7
        _storage.read(key: _keyVoiceApiKey), // 8
        _storage.read(key: _keyVoiceRefine), // 9
        _storage.read(key: _keyVoiceApiProvider), // 10
        _storage.read(key: _keyThemeMode), // 11
        _storage.read(key: _keyLocalePreference), // 12
        _storage.read(key: _keyCodeHighlight), // 13
        _storage.read(key: _keyQuotaReminders), // 14
        _storage.read(key: _keyAskAutoResolution), // 15
        _storage.read(key: _keyHomeCollapsedGroups), // 16
        _storage.read(key: _keyProjectOrders), // 17
        _storage.read(key: _keyShowOtherComputers), // 18
        _storage.read(key: _keyFabMenuHintShown), // 19
        _storage.read(key: _keyDualPaneCollapsed), // 20
        _storage.read(key: _keyAppLockMode), // 21
        _storage.read(key: _keyAppLockAutoLockSeconds), // 22
        _storage.read(key: _keyAppLockSecureFlag), // 23
        _storage.read(key: _keyAppLockPinSalt), // 24
        _storage.read(key: _keyAppLockPinHash), // 25
        _storage.read(key: _keyUpdateInAppEnabled), // 26
        _storage.read(key: _keyUpdateLastCheckAt), // 27
        _storage.read(key: _keyUpdateSource), // 28（ZPocket 双通道更新源，v1.3.0 起占用）
        // 单键材料：必须排在既有键之后（reads 按位置索引——插在
        // 中间会让 26/27 错位读到材料键，更新开关/时间戳被破坏）。
        _storage.read(key: _keyAppLockPinMaterial), // 29（上游 v1.0.7 应用锁材料原子化）
        _storage.read(key: _keyTaskHeadsUp), // 30（上游 v1.0.9 任务完成横幅）
        _storage.read(key: _keyQrPreviewMode), // 31（上游 v1.0.9 扫码预览模式）
        _storage.read(key: _keyExternalQuotas), // 32（上游 v1.0.10 外部订阅额度）
        _storage.read(key: _keyUsageQuickLayout), // 33（上游 v1.0.10 用量速览布局）
        _storage.read(key: _keyOfficialQuotaCache), // 34（上游 v1.0.10 官方额度缓存）
        _storage.read(key: _keyLastSeenWhatsNewVersion), // 35（上游 v1.0.10 更新说明版本）
        _storage.read(key: _keyNotifyWelfare), // 36（上游 v1.0.11 官方福利提醒）
        // 上游 v1.1.0 官方福利总开关在其仓库占 36；ZPocket 的 28 被
        // updateSource 占用、其后整体顺延一位，故落 37（上游 36 + 1）。
        _storage.read(key: _keyWelfareEnabled), // 37（上游 v1.1.0 官方福利功能总开关）
      ];
      final reads = await Future.wait(
        readFutures.map(
          (f) => f.catchError((_) => null as String?),
        ),
      );
      final raw = reads[0];
      if (raw != null) _showToolCalls = raw == 'true';
      _lastModel = reads[1];
      _lastThought = reads[2];
      final alerts = reads[3];
      if (alerts != null) _alertsEnabled = alerts == 'true';
      _muteApprovals = reads[4] == 'true';
      _muteTasks = reads[5] == 'true';
      _muteGoals = reads[6] == 'true';
      final fm = reads[7];
      if (fm == 'guide') _followupMode = 'guide';
      _voiceApiKey = reads[8];
      _voiceRefineEnabled = reads[9] != 'false';
      final vp = reads[10];
      if (vp != null && vp.isNotEmpty) _voiceApiProvider = vp;
      final tm = reads[11];
      if (tm == 'light' || tm == 'dark') _themeMode = tm!;
      final locale = reads[12];
      if (locale == 'zh-CN' || locale == 'en-US') {
        _localePreference = locale!;
      }
      _codeHighlightEnabled = reads[13] != 'false';
      _showOtherComputers = reads[18] == 'true';
      _fabMenuHintShown = reads[19] == 'true';
      _dualPaneCollapsed = reads[20] == 'true';
      final alm = reads[21];
      if (alm == 'system' || alm == 'pin') _appLockMode = alm!;
      final alsec = reads[22];
      if (alsec != null) {
        final v = int.tryParse(alsec);
        if (v != null && v >= 0 && v <= 3600) _appLockAutoLockSeconds = v;
      }
      // 缺省 true（防泄露默认开）；显式 'false' 才关。
      _appLockSecureFlag = reads[23] != 'false';
      {
        // 单键 JSON 优先；仅单键缺席才回落旧两键并异步迁移。
        var migrated = false;
        final material = reads[29]; // 28 已被 ZPocket updateSource 占用（v1.3.0）
        if (material != null && material.isNotEmpty) {
          try {
            final decoded = jsonDecode(material);
            if (decoded is Map) {
              final saltV = '${decoded['salt'] ?? ''}';
              final hashV = '${decoded['hash'] ?? ''}';
              if (saltV.isNotEmpty && hashV.isNotEmpty) {
                _appLockPinSalt = saltV;
                _appLockPinHash = hashV;
              }
            }
          } catch (_) {
            // 单键损坏：按缺失处理（回落旧两键）。
          }
        }
        if (_appLockPinSalt == null || _appLockPinHash == null) {
          final oldSalt = (reads[24] ?? '').isNotEmpty ? reads[24] : null;
          final oldHash = (reads[25] ?? '').isNotEmpty ? reads[25] : null;
          if (oldSalt != null && oldHash != null) {
            _appLockPinSalt = oldSalt;
            _appLockPinHash = oldHash;
            migrated = true; // 旧两键成对在场 → 迁移到单键
          }
        }
        if (migrated) {
          // 迁移半途失败=新旧并存，读路径永远单键优先，无害。
          unawaited(
            _migratePinMaterialToSingleKey(
              _appLockPinSalt!,
              _appLockPinHash!,
            ),
          );
        }
      }
      // 更新开关缺省 true；显式 'false' 才关。
      _updateInAppEnabled = reads[26] != 'false';
      _updateLastCheckAt = int.tryParse(reads[27] ?? '') ?? 0;
      final us = reads[28];
      _updateSource =
          (us == 'selfhost' || us == 'github') ? us! : 'auto';
      _taskHeadsUp = reads[30] == 'true';
      _qrPreviewMode = normalizeQrPreviewMode(reads[31]);
      try {
        final qr = reads[14];
        if (qr != null && qr.isNotEmpty) {
          final decoded = jsonDecode(qr);
          if (decoded is Map) {
            _quotaReminders = {
              for (final e in decoded.entries)
                if (e.value is num) '${e.key}': (e.value as num).toInt(),
            };
          }
        }
      } catch (e) {
        // 损坏按空记录走（官方同款：存储禁用不阻塞提醒逻辑）。
        debugPrint('[prefs] quota-reminders decode-fail: $e');
      }
      _askAutoResolutionEnabled = reads[15] != 'false';
      try {
        final cg = reads[16];
        if (cg != null && cg.isNotEmpty) {
          final decoded = jsonDecode(cg);
          if (decoded is List) {
            _homeCollapsedGroups = {
              for (final g in decoded)
                if (g is String) g,
            };
          }
        }
      } catch (e) {
        debugPrint('[prefs] home-collapsed decode-fail: $e');
      }
      try {
        final po = reads[17];
        if (po != null && po.isNotEmpty) {
          final decoded = jsonDecode(po);
          if (decoded is Map) {
            _projectOrders = {
              for (final e in decoded.entries)
                if (e.value is List)
                  '${e.key}': [
                    for (final id in e.value)
                      if (id is String) id,
                  ],
            };
          }
        }
      } catch (e) {
        debugPrint('[prefs] project-orders decode-fail: $e');
      }
      try {
        final eq = reads[32];
        if (eq != null && eq.isNotEmpty) {
          final decoded = jsonDecode(eq);
          final parsed = <String, ExternalQuotaProviderConfig>{};
          void addDeduped(ExternalQuotaProviderConfig? cfg, int idx) {
            if (cfg == null) return;
            if (parsed.length >= kMaxExternalQuotaEntries) return;
            final uid = _uniqueExternalQuotaId(parsed, cfg.id, cfg.providerId, idx);
            parsed[uid] = uid == cfg.id
                ? cfg
                : ExternalQuotaProviderConfig(
                    id: uid,
                    providerId: cfg.providerId,
                    apiKey: cfg.apiKey,
                    baseUrl: cfg.baseUrl,
                    label: cfg.label,
                  );
          }
          if (decoded is List) {
            // v2 多账号有序列表格式：[{id, providerId, label?, apiKey, baseUrl?}]
            for (var i = 0; i < decoded.length; i++) {
              addDeduped(
                ExternalQuotaProviderConfig.fromJson('ext-$i', decoded[i]),
                i,
              );
            }
          } else if (decoded is Map) {
            // v1 单槽位格式向后兼容：{providerId: {apiKey, baseUrl?}}
            var idx = 0;
            for (final e in decoded.entries) {
              final pid = '${e.key}'.trim();
              if (pid.isEmpty) continue;
              addDeduped(
                ExternalQuotaProviderConfig.fromJson(pid, e.value),
                idx++,
              );
            }
          }
          _externalQuotas = parsed;
        }
      } catch (e) {
        debugPrint('[prefs] external-quotas decode-fail: $e');
      }
      try {
        final uql = reads[33];
        if (uql != null && uql.isNotEmpty) {
          _usageQuickLayout = UsageQuickLayoutPrefs.fromJson(jsonDecode(uql));
        }
      } catch (e) {
        debugPrint('[prefs] usage-quick-layout decode-fail: $e');
      }
      try {
        final oqc = reads[34];
        if (oqc != null && oqc.isNotEmpty) {
          final decoded = jsonDecode(oqc);
          if (decoded is List) {
            final parsed = <String, CachedOfficialQuota>{};
            for (final item in decoded) {
              if (parsed.length >= kMaxCachedOfficialQuotaAccounts) break;
              final snap = CachedOfficialQuota.fromJson(item);
              if (snap != null) parsed[snap.accountId] = snap;
            }
            _officialQuotaCache = parsed;
          }
        }
      } catch (e) {
        debugPrint('[prefs] official-quota-cache decode-fail: $e');
      }
      final seenVer = reads[35]?.trim();
      if (seenVer != null && seenVer.isNotEmpty) {
        _lastSeenWhatsNewVersion = seenVer;
      }
      _notifyWelfare = reads[36] != 'false';
      _welfareEnabled = reads[37] == 'true';
    } catch (e) {
      // 读取失败按默认值走，不阻塞启动（留痕不再静默）。
      debugPrint('[prefs] load-fail: $e');
    }
    loaded = true;
    _loadedFlag = true;
    notifyListeners();
  } finally {
      _loadInFlight = null;
    }}

  /// 主题档位切换（system|light|dark）。即时生效由 app 根的
  /// ListenableBuilder(uiPrefs) 驱动 MaterialApp.themeMode 重建。
  Future<void> setThemeMode(String mode) async {
    final v = (mode == 'light' || mode == 'dark') ? mode : 'system';
    if (_themeMode == v) return;
    _themeMode = v;
    notifyListeners();
    await _persist(_keyThemeMode, v);
  }

  Future<void> setLocalePreference(String preference) async {
    final value = (preference == 'zh-CN' || preference == 'en-US')
        ? preference
        : 'system';
    if (_localePreference == value) return;
    _localePreference = value;
    notifyListeners();
    await _persist(_keyLocalePreference, value);
  }

  Future<void> setShowOtherComputers(bool value) async {
    if (_showOtherComputers == value) return;
    _showOtherComputers = value;
    notifyListeners();
    await _persist(_keyShowOtherComputers, value ? 'true' : 'false');
  }

  Future<void> setCodeHighlightEnabled(bool value) async {
    if (_codeHighlightEnabled == value) return;
    _codeHighlightEnabled = value;
    notifyListeners();
    await _persist(
        _keyCodeHighlight,
        value ? 'true' : 'false',
      );
  }

  /// 审批提醒总开关（前台服务）。切换副作用（启停服务）由调用方
  /// （AppState.setAlertsEnabled）处理，这里只管偏好落盘。
  Future<void> setAlertsEnabled(bool value) async {
    if (_alertsEnabled == value) return;
    _alertsEnabled = value;
    notifyListeners();
    await _persist(
        _keyAlertsEnabled,
        value ? 'true' : 'false',
      );
  }

  Future<void> setChannelMute(String channel, bool muted) async {
    // 双 switch 冗余（第一个只算 key，第二
    // 个 default: return 后 `if (key == null) return` 不可达）——合并
    // 单 switch：case 内同时落内存字段与持久化键。
    final String key;
    switch (channel) {
      case 'approvals':
        _muteApprovals = muted;
        key = _keyMuteApprovals;
      case 'tasks':
        _muteTasks = muted;
        key = _keyMuteTasks;
      case 'goals':
        _muteGoals = muted;
        key = _keyMuteGoals;
      default:
        return;
    }
    notifyListeners();
    await _persist(key, muted ? 'true' : 'false');
  }

  /// 任务完成横幅开关（orientation-unlock-1 批）。开关即生效（下一条
  /// 任务完成通知走对应渠道），无服务启停副作用。
  Future<void> setTaskHeadsUp(bool value) async {
    if (_taskHeadsUp == value) return;
    _taskHeadsUp = value;
    notifyListeners();
    await _persist(_keyTaskHeadsUp, value ? 'true' : 'false');
  }

  /// 官方福利提醒通知开关（默认值 true，关闭即时停止并清除待领通知；
  /// 受 [welfareEnabled] 总开关约束，不可反向启用福利功能）。
  Future<void> setNotifyWelfare(bool value) async {
    if (_notifyWelfare == value) return;
    _notifyWelfare = value;
    notifyListeners();
    await _persist(_keyNotifyWelfare, value ? 'true' : 'false');
  }

  /// 官方福利功能总开关（默认值 false）：由用户主动开启。
  Future<void> setWelfareEnabled(bool value) async {
    if (_welfareEnabled == value) return;
    _welfareEnabled = value;
    notifyListeners();
    await _persist(_keyWelfareEnabled, value ? 'true' : 'false');
  }

  /// 扫码实时预览模式偏好（qr-preview-oem-1）：auto|preview|no_preview。
  Future<void> setQrPreviewMode(String mode) async {
    final normalized = normalizeQrPreviewMode(mode);
    if (_qrPreviewMode == normalized) return;
    _qrPreviewMode = normalized;
    notifyListeners();
    await _persist(_keyQrPreviewMode, normalized);
  }

  /// followupMode 变更（queue|guide）。推送副作用由调用方（AppState/
  /// 设置页）处理——对活跃订阅补发 setFollowupMode（官方同款收敛）。
  Future<void> setFollowupMode(String mode) async {
    final v = mode == 'guide' ? 'guide' : 'queue';
    if (_followupMode == v) return;
    _followupMode = v;
    notifyListeners();
    await _persist(_keyFollowupMode, v);
  }

  bool get askAutoResolutionEnabled => _askAutoResolutionEnabled;

  /// 悬浮球长按菜单引导是否已展示过（反馈③）。
  bool get fabMenuHintShown => _fabMenuHintShown;
  Future<void> setFabMenuHintShown() async {
    if (_fabMenuHintShown) return;
    _fabMenuHintShown = true;
    try {
      await _storage.write(key: _keyFabMenuHintShown, value: 'true');
    } on Object {
      // 存储不可用（存储禁用/异常）容忍：仅本会话内不重复提示。
    }
  }
  Set<String> get homeCollapsedGroups =>
      Set.unmodifiable(_homeCollapsedGroups);

  /// 早前批次：双栏左栏收起态（本机界面偏好，跨会话记忆）。
  bool get dualPaneCollapsed => _dualPaneCollapsed;

  Future<void> setDualPaneCollapsed(bool value) async {
    if (_dualPaneCollapsed == value) return;
    _dualPaneCollapsed = value;
    notifyListeners();
    await _persist(_keyDualPaneCollapsed, value ? 'true' : 'false');
  }

  // ---- 应用锁（app-lock-1）----
  String get appLockModeRaw => _appLockMode;
  int get appLockAutoLockSeconds => _appLockAutoLockSeconds;
  bool get appLockSecureFlag => _appLockSecureFlag;
  String? get appLockPinSalt => _appLockPinSalt;
  String? get appLockPinHash => _appLockPinHash;

  Future<void> setAppLockMode(String value) async {
    if (_appLockMode == value) return;
    _appLockMode = value;
    notifyListeners();
    await _persist(_keyAppLockMode, value);
  }

  Future<void> setAppLockAutoLockSeconds(int value) async {
    if (_appLockAutoLockSeconds == value) return;
    _appLockAutoLockSeconds = value;
    notifyListeners();
    await _persist(_keyAppLockAutoLockSeconds, '$value');
  }

  Future<void> setAppLockSecureFlag(bool value) async {
    if (_appLockSecureFlag == value) return;
    _appLockSecureFlag = value;
    notifyListeners();
    await _persist(_keyAppLockSecureFlag, value ? 'true' : 'false');
  }

  /// PIN 盐+哈希成对写入（调用方：settings_security_page 设置流程）。
  /// 单键 JSON 一次写入（消除两键分写的混搭窗口）；旧键顺手清除
  ///（失败无害——读路径单键优先）。
  Future<void> setAppLockPin(String saltHex, String hashHex) async {
    _appLockPinSalt = saltHex;
    _appLockPinHash = hashHex;
    notifyListeners();
    // 材料写成功才清旧键——写失败时保留旧对兜底（读路径单键缺席回落
    // 旧键，冷启动用户至少能用旧 PIN，而非应用锁静默失效）。
    final ok = await _persist(
      _keyAppLockPinMaterial,
      jsonEncode({'salt': saltHex, 'hash': hashHex}),
    );
    if (ok) {
      await _persist(_keyAppLockPinSalt, null);
      await _persist(_keyAppLockPinHash, null);
    }
  }

  Future<void> _migratePinMaterialToSingleKey(String salt, String hash) async {
    final ok = await _persist(
      _keyAppLockPinMaterial,
      jsonEncode({'salt': salt, 'hash': hash}),
    );
    if (ok) {
      await _persist(_keyAppLockPinSalt, null);
      await _persist(_keyAppLockPinHash, null);
    }
  }

  // ---- 应用内更新（in-app-update-1）----
  bool get updateInAppEnabled => _updateInAppEnabled;

  /// 对抗审查发现：load 是否已完成（AppLockGate 装载门闩——未完成时
  /// 不得把内存默认值当配置消费）。
  bool get isLoaded => _loadedFlag;

  /// 测试缝：标记已就绪（secure storage 在测试环境 read 挂起时注入）。
  @visibleForTesting
  void debugMarkLoadedForTest() => _loadedFlag = true;

  /// 内存就绪（demo 模式，早前批次）：不触碰存储——默认值即
  /// 最终值，置就绪**并通知**（AppLockGate 冷启动门闩放行）。
  ///
  /// 背景：demo 注入路径跳过 load()，而 AppLockGate 在 asserts 环境
  /// （集成/widget 测试）判定测试环境不兜底拉起 load——曾致 demo 全树
  /// 永久停在加载占位（零文本）；生产 demo 此前靠 gate 兜底拉起真
  /// load() 反而触碰 secure storage（违背 demo 纯度约定）。本方法让
  /// demo 在全部环境统一「内存默认值就绪、零存储」。
  void markMemoryReady() {
    if (_loadedFlag) return;
    loaded = true;
    _loadedFlag = true;
    notifyListeners();
  }

  int get updateLastCheckAt => _updateLastCheckAt;

  Future<void> setUpdateInAppEnabled(bool value) async {
    if (_updateInAppEnabled == value) return;
    _updateInAppEnabled = value;
    notifyListeners();
    await _persist(_keyUpdateInAppEnabled, value ? 'true' : 'false');
  }

  /// 应用内更新源（auto/selfhost/github，见 update_check.dart）。
  String get updateSource => _updateSource;

  Future<void> setUpdateSource(String value) async {
    if (_updateSource == value) return;
    _updateSource = value;
    notifyListeners();
    await _persist(_keyUpdateSource, value);
  }

  Future<void> setUpdateLastCheckAt(int epochMs) async {
    if (_updateLastCheckAt == epochMs) return;
    _updateLastCheckAt = epochMs;
    notifyListeners();
    await _persist(_keyUpdateLastCheckAt, '$epochMs');
  }

  /// 关闭应用锁时清 PIN 材料（mode 由调用方另写 none）。
  Future<void> clearAppLockPin() async {
    _appLockPinSalt = null;
    _appLockPinHash = null;
    notifyListeners();
    await _persist(_keyAppLockPinMaterial, null);
    await _persist(_keyAppLockPinSalt, null);
    await _persist(_keyAppLockPinHash, null);
  }

  /// 自动采纳开关（下发副作用由调用方处理——设置页直发 CLI）。
  Future<void> setAskAutoResolutionEnabled(bool value) async {
    if (_askAutoResolutionEnabled == value) return;
    _askAutoResolutionEnabled = value;
    notifyListeners();
    await _persist(_keyAskAutoResolution, value ? 'true' : 'false');
  }

  /// 主页折叠组增删（整集合落盘 JSON）。
  Future<void> setHomeGroupCollapsed(String key, bool collapsed) async {
    final changed = collapsed
        ? _homeCollapsedGroups.add(key)
        : _homeCollapsedGroups.remove(key);
    if (!changed) return;
    notifyListeners();
    await _persist(_keyHomeCollapsedGroups, jsonEncode(
      _homeCollapsedGroups.toList(),
    ));
  }

  Future<void> setVoiceRefineEnabled(bool value) async {
    if (_voiceRefineEnabled == value) return;
    _voiceRefineEnabled = value;
    notifyListeners();
    await _persist(
        _keyVoiceRefine,
        value ? 'true' : 'false',
      );
  }

  Future<void> setVoiceApiKey(String? value) async {
    final v = (value ?? '').trim();
    if (v.isEmpty) {
      _voiceApiKey = null;
    } else {
      _voiceApiKey = v;
    }
    notifyListeners();
    await _persist(_keyVoiceApiKey, v.isEmpty ? null : v);
  }

  /// 语音整理提供商（zhipu/deepseek/kimi）。
  Future<void> setVoiceApiProvider(String id) async {
    if (_voiceApiProvider == id) return;
    _voiceApiProvider = id;
    notifyListeners();
    await _persist(_keyVoiceApiProvider, id);
  }

  Future<void> setLastModel(String providerId, String modelId) async {
    _lastModel = '$providerId/$modelId';
    await _persist(_keyLastModel, _lastModel!);
  }

  Future<void> setLastThought(String value) async {
    _lastThought = value;
    await _persist(_keyLastThought, value);
  }

  Future<void> setShowToolCalls(bool value) async {
    if (_showToolCalls == value) return;
    _showToolCalls = value;
    notifyListeners();
    await _persist(
        _keyShowToolCalls,
        value ? 'true' : 'false',
      );
  }

  /// 低额提醒是否已展示过（本周期内不再出现）。到期判据=快照时间
  /// （与桶有效性同源，设备时钟漂移不影响裁决——官方 read() 同款）。
  bool isQuotaReminderHidden(String key, int referenceTime) =>
      _quotaReminders[key] != null && _quotaReminders[key]! > referenceTime;

  /// 展示即记录（官方 markShown 语义）：横幅出现的瞬间就落"已展示"
  /// 事实，关闭与否都不改变周期内不再出现；写入时顺手清理过期项。
  Future<void> markQuotaReminderShown(
    String key,
    int expiresAt,
    int referenceTime,
  ) async {
    if (key.isEmpty || expiresAt <= referenceTime) return;
    // 只有**仍有效**的记录才挡新落账——陈旧条目（周期已滚动）
    // 视同不存在，走正常清理+记新（否则同 key 新周期的 expiresAt 永远
    // 落不进去，跨实例/重启横幅每周期反复弹）。
    final existing = _quotaReminders[key];
    if (existing != null && existing > referenceTime) return;
    final next = Map<String, int>.from(_quotaReminders)
      ..removeWhere((_, exp) => exp <= referenceTime)
      ..[key] = expiresAt;
    _quotaReminders = next;
    await _persist(
      _keyQuotaReminders,
      jsonEncode(next),
    );
  }

  /// 撤销一条「已展示 / 不再提示」记录（横幅关闭后点提示条上的「撤销」）。
  /// 记录不存在时静默返回，不触发无谓的落盘。
  Future<void> clearQuotaReminder(String key) async {
    if (key.isEmpty || !_quotaReminders.containsKey(key)) return;
    final next = Map<String, int>.from(_quotaReminders)..remove(key);
    _quotaReminders = next;
    await _persist(
      _keyQuotaReminders,
      jsonEncode(next),
    );
  }

  /// 项目排序（按电脑 sid 分桶；null=未自定义）。 ：
  /// 返回不可变视图（对齐同文件 homeCollapsedGroups 惯例，防内部列表
  /// 被调用方原地变更绕过持久化）。
  List<String>? projectOrder(String deviceSid) {
    final order = _projectOrders[deviceSid];
    return order == null ? null : List.unmodifiable(order);
  }

  /// 写入某电脑的项目顺序（ids 只含真实项目；「任务」伪项目恒排末尾，
  /// 由展示层保证，不进偏好）。写盘失败时回滚内存态并返回 false。
  Future<bool> setProjectOrder(String deviceSid, List<String> ids) async {
    final prev = _projectOrders;
    final next = {..._projectOrders, deviceSid: List.of(ids)};
    _projectOrders = next;
    notifyListeners();
    final ok = await _persist(_keyProjectOrders, jsonEncode(_projectOrders));
    if (!ok && identical(_projectOrders, next)) {
      _projectOrders = prev;
      notifyListeners();
    }
    return ok;
  }

  /// 清除某电脑的本地自定义项目顺序，恢复默认跟随桌面端 projectOrder。
  /// 写/删盘失败时回滚内存态并返回 false，避免重启复活旧覆盖。
  Future<bool> clearProjectOrder(String deviceSid) async {
    if (!_projectOrders.containsKey(deviceSid)) return true;
    final prev = _projectOrders;
    final next = Map<String, List<String>>.of(_projectOrders)..remove(deviceSid);
    _projectOrders = next;
    notifyListeners();
    final ok = await _persist(
      _keyProjectOrders,
      _projectOrders.isEmpty ? null : jsonEncode(_projectOrders),
    );
    if (!ok && identical(_projectOrders, next)) {
      _projectOrders = prev;
      notifyListeners();
    }
    return ok;
  }

  /// 外部订阅额度配置（不可变视图；按条目 id 为键，支持同平台多账号）。
  Map<String, ExternalQuotaProviderConfig> get externalQuotas =>
      Map.unmodifiable(_externalQuotas);

  /// 外部订阅账号有序列表（支持同平台多账号展示与编辑）。
  List<ExternalQuotaProviderConfig> get externalQuotaEntries =>
      List.unmodifiable(_externalQuotas.values);

  /// 按条目 id 查找配置；未命中时回退匹配首个同 providerId 条目（兼容单槽位读取）。
  ExternalQuotaProviderConfig? externalQuotaConfig(String idOrProviderId) {
    final direct = _externalQuotas[idOrProviderId];
    if (direct != null) return direct;
    for (final cfg in _externalQuotas.values) {
      if (cfg.providerId == idOrProviderId) return cfg;
    }
    return null;
  }

  bool get hasExternalQuotas => _externalQuotas.isNotEmpty;

  /// 「用量速览」卡片顺序、显隐与官方来源偏好。
  UsageQuickLayoutPrefs get usageQuickLayout => _usageQuickLayout;

  /// 最近一次已看过版本更新说明的 SemVer（如 '1.0.10'）。
  String? get lastSeenWhatsNewVersion => _lastSeenWhatsNewVersion;

  Future<void> setLastSeenWhatsNewVersion(String version) async {
    final v = version.trim();
    if (v.isEmpty || _lastSeenWhatsNewVersion == v) return;
    _lastSeenWhatsNewVersion = v;
    notifyListeners();
    await _persist(_keyLastSeenWhatsNewVersion, v);
  }

  /// 各 ZCode 账号最近一次实时拉取的 GLM Coding Plan 摘要缓存（离线账号只读展示）。
  Map<String, CachedOfficialQuota> get officialQuotaCache =>
      Map.unmodifiable(_officialQuotaCache);

  CachedOfficialQuota? officialQuotaFor(String accountId) =>
      _officialQuotaCache[accountId.trim()];

  /// 按账号递增的缓存移除纪元：在途拉取在发起前捕获该值，若落盘前账号被删除/401
  /// 清理（纪元推进），则拒绝写入以防复活已删账号缓存。
  final Map<String, int> _officialCacheEpoch = {};

  int officialQuotaCacheEpoch(String accountId) =>
      _officialCacheEpoch[accountId.trim()] ?? 0;

  Future<void> _officialQuotaCacheSerial = Future<void>.value();

  Future<void> _runOfficialCacheMutation(Future<void> Function() action) {
    final prev = _officialQuotaCacheSerial;
    final completer = Completer<void>();
    _officialQuotaCacheSerial = prev.then((_) async {
      try {
        await action();
        completer.complete();
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  /// 缓存指定账号最近一次实时拉取的 Coding Plan 摘要（不含敏感凭据；最多保留 10 个账号）。
  Future<void> saveOfficialQuotaCache(
    CachedOfficialQuota snapshot, {
    int? expectedEpoch,
  }) => _runOfficialCacheMutation(() async {
    final id = snapshot.accountId.trim();
    if (id.isEmpty || snapshot.windows.isEmpty) return;
    if (expectedEpoch != null && (_officialCacheEpoch[id] ?? 0) != expectedEpoch) {
      return;
    }
    final next = Map<String, CachedOfficialQuota>.from(_officialQuotaCache);
    next[id] = snapshot;
    if (next.length > kMaxCachedOfficialQuotaAccounts) {
      final sorted = next.values.toList()
        ..sort((a, b) => b.cachedAtMs.compareTo(a.cachedAtMs));
      next
        ..clear()
        ..addEntries(
          sorted
              .take(kMaxCachedOfficialQuotaAccounts)
              .map((s) => MapEntry(s.accountId, s)),
        );
    }
    _officialQuotaCache = next;
    final payload = jsonEncode([
      for (final s in _officialQuotaCache.values) s.toJson(),
    ]);
    await _persist(_keyOfficialQuotaCache, payload);
  });

  /// 删除指定账号的 Coding Plan 本地摘要缓存（账号移除或 401 清理时联动调用）。
  /// 无论当前是否命中缓存均递增纪元，阻断并发在途请求事后复活。
  Future<void> removeOfficialQuotaCache(String accountId) =>
      _runOfficialCacheMutation(() async {
        final id = accountId.trim();
        if (id.isEmpty) return;
        _officialCacheEpoch[id] = (_officialCacheEpoch[id] ?? 0) + 1;
        if (!_officialQuotaCache.containsKey(id)) return;
        final next = Map<String, CachedOfficialQuota>.from(_officialQuotaCache)
          ..remove(id);
        _officialQuotaCache = next;
        notifyListeners();
        final payload = _officialQuotaCache.isEmpty
            ? null
            : jsonEncode([
                for (final s in _officialQuotaCache.values) s.toJson(),
              ]);
        await _persist(_keyOfficialQuotaCache, payload);
      });

  /// 更新「用量速览」自定义偏好（恢复默认时删除存储键；失败回滚内存）。
  Future<bool> setUsageQuickLayout(UsageQuickLayoutPrefs layout) =>
      _runExternalQuotasMutation(() => _setUsageQuickLayoutLocked(layout));

  Future<bool> _setUsageQuickLayoutLocked(UsageQuickLayoutPrefs layout) async {
    final prev = _usageQuickLayout;
    _usageQuickLayout = layout;
    notifyListeners();
    final payload = layout.isDefault ? null : jsonEncode(layout.toJson());
    final ok = await _persist(_keyUsageQuickLayout, payload);
    if (!ok) {
      _usageQuickLayout = prev;
      notifyListeners();
    }
    return ok;
  }

  /// 原子串行保存外部订阅账号与速览展示偏好：任一步写盘失败则完整回滚内存与前一步写入。
  Future<bool> saveUsageQuickSettings({
    required List<ExternalQuotaProviderConfig> externalEntries,
    required UsageQuickLayoutPrefs layout,
  }) => _runExternalQuotasMutation(() async {
    final prevQuotas = _externalQuotas;
    final prevLayout = _usageQuickLayout;
    final okQuotas = await _replaceExternalQuotasLocked(externalEntries);
    if (!okQuotas) return false;
    final okLayout = await _setUsageQuickLayoutLocked(layout);
    if (!okLayout) {
      // 布局写盘失败：尝试将外部订阅也回滚到旧态，保持两端一致。
      _externalQuotas = prevQuotas;
      _usageQuickLayout = prevLayout;
      notifyListeners();
      final prevPayload = prevQuotas.isEmpty
          ? null
          : jsonEncode([for (final v in prevQuotas.values) v.toJson()]);
      await _persist(_keyExternalQuotas, prevPayload);
      return false;
    }
    return true;
  });

  Future<void> _externalQuotasSerial = Future<void>.value();

  Future<T> _runExternalQuotasMutation<T>(Future<T> Function() action) {
    final prev = _externalQuotasSerial;
    final completer = Completer<T>();
    _externalQuotasSerial = prev.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  static String _uniqueExternalQuotaId(
    Map<String, ExternalQuotaProviderConfig> existing,
    String candidate,
    String pid,
    int index,
  ) {
    var id = candidate.trim();
    if (id.isNotEmpty && !existing.containsKey(id)) return id;
    if (id.isEmpty) id = '${pid}_$index';
    if (!existing.containsKey(id)) return id;
    var suffix = 2;
    while (existing.containsKey('$id-$suffix')) {
      suffix++;
    }
    return '$id-$suffix';
  }

  /// 原子替换全部外部订阅账号配置（自动跳过空 Key；全部清空时删除存储键；
  /// 最多保留 [kMaxExternalQuotaEntries] 条）。全方法串行化防止并发写与
  /// 回滚相互覆写；写盘失败时回滚内存态并返回 false。
  Future<bool> replaceExternalQuotas(
    List<ExternalQuotaProviderConfig> entries,
  ) => _runExternalQuotasMutation(() => _replaceExternalQuotasLocked(entries));

  Future<bool> _replaceExternalQuotasLocked(
    List<ExternalQuotaProviderConfig> entries,
  ) async {
    final prev = _externalQuotas;
    final next = <String, ExternalQuotaProviderConfig>{};
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      final key = e.apiKey.trim();
      final pid = e.providerId.trim();
      if (key.isEmpty || pid.isEmpty) continue;
      if (next.length >= kMaxExternalQuotaEntries) {
        return false;
      }
      final id = _uniqueExternalQuotaId(next, e.id, pid, i);
      next[id] = ExternalQuotaProviderConfig(
        id: id,
        providerId: pid,
        apiKey: key,
        baseUrl: e.baseUrl.trim(),
        label: e.label.trim(),
      );
    }
    _externalQuotas = next;
    notifyListeners();
    final payload = _externalQuotas.isEmpty
        ? null
        : jsonEncode([for (final v in _externalQuotas.values) v.toJson()]);
    final ok = await _persist(_keyExternalQuotas, payload);
    if (!ok) {
      _externalQuotas = prev;
      notifyListeners();
    }
    return ok;
  }

  /// 保存或清除单个外部订阅账号的配置（apiKey 留空即删除该项）。
  /// 未传 [entryId] 时，优先匹配首个同 [providerId] 的现有条目，避免多账号下
  /// 静默新建重复槽位或删除失效；写盘失败时回滚内存态防重开丢 Key。
  Future<bool> setExternalQuotaConfig(
    String providerId, {
    required String apiKey,
    String baseUrl = '',
    String label = '',
    String? entryId,
  }) => _runExternalQuotasMutation(() async {
    final pid = providerId.trim();
    if (pid.isEmpty) return false;
    String targetId;
    if (entryId != null && entryId.trim().isNotEmpty) {
      targetId = entryId.trim();
    } else {
      ExternalQuotaProviderConfig? matched;
      for (final cfg in _externalQuotas.values) {
        if (cfg.providerId == pid) {
          matched = cfg;
          break;
        }
      }
      targetId = matched?.id ?? pid;
    }
    final trimmedKey = apiKey.trim();
    final nextList = <ExternalQuotaProviderConfig>[];
    var replaced = false;
    for (final cfg in _externalQuotas.values) {
      if (cfg.id == targetId) {
        replaced = true;
        if (trimmedKey.isNotEmpty) {
          nextList.add(
            ExternalQuotaProviderConfig(
              id: targetId,
              providerId: pid,
              apiKey: trimmedKey,
              baseUrl: baseUrl.trim(),
              label: label.trim(),
            ),
          );
        }
      } else {
        nextList.add(cfg);
      }
    }
    if (!replaced && trimmedKey.isNotEmpty) {
      nextList.add(
        ExternalQuotaProviderConfig(
          id: targetId,
          providerId: pid,
          apiKey: trimmedKey,
          baseUrl: baseUrl.trim(),
          label: label.trim(),
        ),
      );
    }
    return _replaceExternalQuotasLocked(nextList);
  });
}
