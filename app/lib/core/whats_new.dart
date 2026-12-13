/// 版本更新说明（What's New）数据与触发判定（v1.0.10 起）：
///
/// 原则：
/// 1. 仅随包内置**当前版本**的亮点内容与精选 WebP 截图（仅对视觉/交互变化显著的项
///    配图，纯规则/文字即可说清的项不强行塞图，保持安装包轻量化、离线秒开、零外网请求）。
/// 2. 触发纪律：
///    - 仅当安装包 SemVer 与 [kCurrentWhatsNew.version] 精确一致时启用（开发期构建
///      或旧说明不误弹）；
///    - 全新安装（本地无已配对电脑且无已读记录）静默记已读、不打断首次配对；
///    - 从旧版本升级的老用户（已有电脑/账号或已读版本不同）进入任务主页时弹一次，
///      关闭后持久化 `ui.lastSeenWhatsNewVersion`，后续不再重复弹出；
///    - 随时可在「设置 → 关于 → 本版更新说明」回看。
library;

/// 单条版本更新亮点（[lightImageAsset]/[darkImageAsset] 为空时仅展示文字）。
class WhatsNewHighlight {
  const WhatsNewHighlight({
    required this.iconName,
    required this.title,
    required this.description,
    this.lightImageAsset,
    this.darkImageAsset,
    this.imageAspectRatio,
  });

  /// 图标语义键（'usage' | 'workflow' | 'vision' | 'order' | 'settings' | 'window'
  /// | 'ios' | 'diff' | 'agents' | 'rewind' | 'fix' 等，见更新说明弹层的映射表）。
  final String iconName;
  final String title;
  final String description;
  final String? lightImageAsset;
  final String? darkImageAsset;

  /// 配图卡的宽高比（750 宽素材为 width / height），避免短图被限高容器撑出空带。
  final double? imageAspectRatio;

  bool get hasScreenshot =>
      (lightImageAsset != null && lightImageAsset!.isNotEmpty) ||
      (darkImageAsset != null && darkImageAsset!.isNotEmpty);

  String? assetForBrightness({required bool isDark}) =>
      isDark ? (darkImageAsset ?? lightImageAsset) : (lightImageAsset ?? darkImageAsset);
}

/// 单个版本的更新说明定义。
class WhatsNewRelease {
  const WhatsNewRelease({
    required this.version,
    required this.headline,
    required this.highlights,
  });

  /// 规范 SemVer（如 '1.0.10'），与打包版本主版本号比对。
  final String version;
  final String headline;
  final List<WhatsNewHighlight> highlights;
}

/// 当前随包发布的版本更新说明（发下一版时替换为新版本内容与精选截图）。
const WhatsNewRelease kCurrentWhatsNew = WhatsNewRelease(
  version: '1.9.0',
  headline: '账号与电脑连线图、福利中心与多电脑首页汇总',
  highlights: [
    WhatsNewHighlight(
      iconName: 'wiring',
      title: '「账号与电脑」连线图',
      description:
          '设置里的账号管理页改为左账号、右电脑的关系图：蓝色表示当前激活，实线与虚线区分是否真的连通；电脑端换了账号会画出跨行改绑关系，点一下就能改绑并接上。',
      lightImageAsset: 'assets/whats_new/wiring_light.webp',
      darkImageAsset: 'assets/whats_new/wiring_dark.webp',
    ),
    WhatsNewHighlight(
      iconName: 'gift',
      title: '福利中心与官方福利提醒',
      description:
          '设置新增「福利中心」，一屏查看本机全部账号的福利包余量与活动，逐账号确认领取（领取前需完成简单口算与官方安全验证）；通知设置可开启「官方福利提醒」，未领福利按冷却与夜间免打扰规则提醒，点通知直达福利中心。',
      lightImageAsset: 'assets/whats_new/welfare_center_light.webp',
      darkImageAsset: 'assets/whats_new/welfare_center_dark.webp',
    ),
    WhatsNewHighlight(
      iconName: 'devices',
      title: '同账号多电脑首页实时汇总',
      description:
          '开启「首页显示其他电脑任务」后，首页实时汇总当前账号下最多 3 台在线电脑的项目与任务，卡片与项目组标明所属电脑；新建任务时也能直接切换电脑。',
      lightImageAsset: 'assets/whats_new/home_multi_light.webp',
      darkImageAsset: 'assets/whats_new/home_multi_dark.webp',
    ),
    WhatsNewHighlight(
      iconName: 'usage',
      title: '首页「用量速览」与多账号聚合',
      description:
          '首页顶栏新增用量速览，同屏查看官方 GLM Coding Plan、激活态 Start Plan 福利包（桌面离线也可直连查看）与多账号缓存；点右上角 + 可自定义排序、显隐，并按需添加外部套餐额度查询（支持 Kimi Coding、OpenCode Go、GLM Coding Plan 直连、小米 MiMo Token Plan、Ollama Cloud、Command Code，查询方式与开源工具 cc-switch 的实现同类；仅查剩余额度，订阅与模型配置请在桌面端完成）。',
      lightImageAsset: 'assets/whats_new/usage_quick_light.webp',
      darkImageAsset: 'assets/whats_new/usage_quick_dark.webp',
    ),
    WhatsNewHighlight(
      iconName: 'workflow',
      title: '已保存工作流一键启动',
      description:
          '任务主页右上角菜单新增「已保存工作流」，按当前项目与全局分类浏览，支持无参一键运行或填写参数校验后直接启动。',
      lightImageAsset: 'assets/whats_new/saved_workflows_light.webp',
      darkImageAsset: 'assets/whats_new/saved_workflows_dark.webp',
    ),
    WhatsNewHighlight(
      iconName: 'claim',
      title: '手机端直接领取官方福利',
      description:
          '首页的官方福利卡现在可以直接在手机上领取，完成官方安全验证后即刻到账，不必再跑到电脑端操作。',
    ),
    WhatsNewHighlight(
      iconName: 'relink',
      title: '电脑端换账号后手机自动接续',
      description:
          '电脑端退出并登录另一个账号后，手机不再一直停在「等待桌面端确认」：会识别这台电脑的新账号并给出「换账号重连」，点一下即接上；同一账号下换了设备身份则自动接上。',
    ),
    WhatsNewHighlight(
      iconName: 'window',
      title: '小窗模式白屏修复',
      description:
          '部分机型把应用挂到系统小窗后整页空白、只剩悬浮按钮；现已修正被错误放大的顶部安全区，小窗内可正常使用。',
    ),
  ],
);

/// 从 `versionName` 提取规范 `MAJOR.MINOR.PATCH`（如 `1.0.10-abc123` → `1.0.10`）；
/// 0.x 开发占位版或非法字符串返回 null。
String? normalizeReleaseSemver(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final match = RegExp(r'^v?(\d+\.\d+\.\d+)(?:[-+].*)?$').firstMatch(trimmed);
  if (match == null) return null;
  final semver = match.group(1)!;
  if (semver.startsWith('0.')) return null;
  return semver;
}

/// 首页检查更新说明后的动作决策。
enum WhatsNewAction {
  /// 不弹窗、不写存储（版本不匹配或已看过）。
  none,

  /// 全新安装：静默记录当前版本号，不打断首次配对流程。
  recordOnly,

  /// 老用户升级：弹出本版更新说明，关闭后记录已读。
  showPopup,
}

/// 判定进入首页后是否弹出版本更新说明（纯函数，供单测直接覆盖所有边界）。
WhatsNewAction decideWhatsNewAction({
  required String? appVersion,
  required String? lastSeenVersion,
  required bool hasExistingSetup,
  WhatsNewRelease release = kCurrentWhatsNew,
}) {
  final current = normalizeReleaseSemver(appVersion);
  if (current == null || current != release.version) {
    return WhatsNewAction.none;
  }
  final seen = normalizeReleaseSemver(lastSeenVersion);
  if (seen == current) {
    return WhatsNewAction.none;
  }
  if (seen == null && !hasExistingSetup) {
    return WhatsNewAction.recordOnly;
  }
  return WhatsNewAction.showPopup;
}
