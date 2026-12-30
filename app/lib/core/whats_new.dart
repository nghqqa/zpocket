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
  version: '1.11.0',
  headline: '可撤销的置顶与归档、额度提示不再提醒、待办进度',
  // ZPocket 自研功能（桌面端 4.1.1/4.2.3 新功能的手机版），没有配图：
  // 纯文字说明，图标取弹层映射表里已有的名字。
  highlights: [
    WhatsNewHighlight(
      iconName: 'rewind',
      title: '置顶与归档可撤销',
      description:
          '任务主页长按菜单和会话菜单里的置顶、取消置顶、归档，成功后都可以在提示条上点「撤销」撤回，误操作不用再去翻列表。',
    ),
    WhatsNewHighlight(
      iconName: 'usage',
      title: '额度提示可「不再提示」',
      description:
          '个人套餐的额度不足提示条关闭后，本额度周期内不再出现；换了周期、换了账号或额度状态升级时会重新提醒，提示条上可随时撤销。',
    ),
    WhatsNewHighlight(
      iconName: 'order',
      title: '待办完成进度',
      description:
          '「计划清单」和时间线里的待办卡新增完成进度条与完成计数，清单开着时随任务推进实时更新。',
    ),
    WhatsNewHighlight(
      iconName: 'diff',
      title: '附件类型识别更准确',
      description:
          '上传代码、配置文件和 Office 文档时，类型声明与官方一致，桌面端能准确识别；任意二进制文件照常可以上传。',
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
