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
  version: '1.10.0',
  headline: '完整输入侧状态区、PDF 与文本预览、桌面 4.2.0 适配',
  highlights: [
    WhatsNewHighlight(
      iconName: 'diff',
      title: '完整输入侧状态区',
      description:
          'Goal、Todo、Activity、文件改动与上下文合并为同一行胶囊：目标可暂停/恢复，计划与活动可下钻，上下文保留详情与压缩入口。权限模式移到输入框 + 号旁，以图标和角标展示；窄屏可横滑，不再堆长进度条和整行文件卡。',
      lightImageAsset: 'assets/whats_new/status_capsules_light.webp',
      darkImageAsset: 'assets/whats_new/status_capsules_dark.webp',
      imageAspectRatio: 750 / 222,
    ),
    WhatsNewHighlight(
      iconName: 'vision',
      title: '普通对话 Agent PDF 预览',
      description:
          'Agent 在普通回复中生成或引用 PDF 时，正文文件名和下方文件卡都可直接点开预览，不再显示原始引用标记。支持相对路径、~/、中文与空格；文件缺失、变化、超限或损坏都有明确提示。预览页右上角可一键保存到手机。',
      lightImageAsset: 'assets/whats_new/agent_pdf_preview_light.webp',
      darkImageAsset: 'assets/whats_new/agent_pdf_preview_dark.webp',
      imageAspectRatio: 750 / 540,
    ),
    WhatsNewHighlight(
      iconName: 'diff',
      title: '文本与 PDF 附件预览',
      description:
          'Markdown、JSON、代码、日志等文本附件可滚动阅读、选择复制和分享；PDF 附件在应用内逐页预览、缩放、翻页和分享，两个预览页都带保存按钮。文本超过 512KiB、PDF 超过 16MB 时转入保存到手机，可用系统应用打开。',
      lightImageAsset: 'assets/whats_new/attachment_pdf_preview_light.webp',
      darkImageAsset: 'assets/whats_new/attachment_pdf_preview_dark.webp',
      imageAspectRatio: 750 / 520,
    ),
    WhatsNewHighlight(
      iconName: 'gift',
      title: '加油包与额度提醒（桌面 4.2.0）',
      description:
          '用量页与速览显示加油包余量、包数和到期时间；会话页区分额度偏低、耗尽与自动使用加油包。额度名称统一为官方口径，补团队套餐卡与 Start Plan 今日余额；百分比保留一位小数，重置时间显示到几点几分。',
    ),
    WhatsNewHighlight(
      iconName: 'fix',
      title: '工作区与账号连接修复',
      description:
          '桌面标签页开着但未激活时，手机改为带项目意图让桌面现场打开，不再反复重发并重新加载；无法自动打开时降慢档重试并说明原因。切当前账号、电脑未开、无可接电脑与电脑端已换账号等场景都有明确反馈。',
    ),
    WhatsNewHighlight(
      iconName: 'agents',
      title: '桌面 4.2.0 适配',
      description:
          '单次消息附件上限提高到 10 个；编辑重发不再误触发压缩或改错 Goal；子智能体非法名称就地提示，与内置名称重名时保存前拦截，不再只显示英文错误。',
    ),
    WhatsNewHighlight(
      iconName: 'fix',
      title: '修复与细节',
      description:
          '重置额度修复请求编号、超时核对、防连点与申领冷却：重试复用同一次请求、核销前先向服务端对账，不再多扣机会；额度缺值、团队账号缓存、多账号首载与 Start Plan 显示问题一并修复。',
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
