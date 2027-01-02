import 'dart:async';
import 'dart:convert' show utf8;
import 'dart:io' show Platform;

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import '../core/diagnostic_log.dart';
import '../core/external_quota.dart' show sharedExternalQuotaClient;
import '../core/localized_text.dart';
import '../core/official_account_quota.dart' show sharedStartPlanDirectClient;
import '../core/theme.dart';
import '../core/update_check.dart' show kInAppUpdateDisabled;
import '../core/whats_new.dart';
import '../platform/capabilities.dart';
import '../state/app_state_scope.dart';
import '../transport/z_transport.dart' show AccountV2Profile, RelayProfile;
import 'app_widgets.dart';
import 'markdown_view.dart';
import 'share_flow.dart' show shareBytesAsFile;
import 'update_flow.dart';
import 'whats_new_sheet.dart';

/// 关于 ZPocket（2026-11-04 开源说明聚合批）：
/// 设置-关于组的唯一入口——把原先散落在 README / LICENSE /
/// THIRD-PARTY-NOTICES / NOTICE-ZCode 里的说明搬进 app：非官方声明、
/// 服务条款提示、隐私说明、项目许可证、第三方来源声明、依赖许可。
/// 文档内容不改写（许可证/声明原文照搬资产文件），只做呈现。
class AboutZcodePocketPage extends StatefulWidget {
  /// 测试/游览缝：跳过原生版本通道，固定展示值。
  final String? versionOverride;

  const AboutZcodePocketPage({super.key, this.versionOverride});

  @override
  State<AboutZcodePocketPage> createState() => _AboutZcodePocketPageState();
}

class _AboutZcodePocketPageState extends State<AboutZcodePocketPage> {
  String? _version;
  String? _buildNumber;

  @override
  void initState() {
    super.initState();
    final override = widget.versionOverride;
    if (override != null && override.trim().isNotEmpty) {
      _version = override;
      return;
    }
    const MethodChannel('companion/appinfo')
        .invokeMethod<Map>('get')
        .then((res) {
          final raw = res?['versionName'];
          final rawCode = res?['versionCode'];
          final name = raw is String && raw.trim().isNotEmpty ? raw : null;
          final code = rawCode != null ? '$rawCode'.trim() : null;
          if (mounted && (name != null || (code != null && code.isNotEmpty))) {
            setState(() {
              if (name != null) _version = name;
              if (code != null && code.isNotEmpty) _buildNumber = code;
            });
          }
        })
        .catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        title: Text(
          tr('关于 ZPocket'),
          style: const TextStyle(fontSize: AppType.uiLg),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: context.colors.border),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _header(context),
          const AppSectionHeader('更新与说明'),
          ListTile(
            key: const ValueKey('about-whats-new'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.auto_awesome_outlined, size: 20),
            title: Text(
              tr('本版更新说明'),
              style: const TextStyle(fontSize: AppType.uiBase),
            ),
            subtitle: Text(
              tr('查看 v${kCurrentWhatsNew.version} 新增功能与体验优化'),
              translate: false,
              style: TextStyle(
                fontSize: AppType.uiCaption,
                color: context.colors.foregroundSubtle,
              ),
            ),
            trailing: const Icon(Icons.chevron_right, size: 18),
            onTap: () => showWhatsNewSheet(context),
          ),
          if (!kInAppUpdateDisabled && ZpCapabilities.supportsSelfUpdate) ...[
            ListTile(
              key: const ValueKey('about-check-update'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.system_update_outlined, size: 20),
              title: Text(
                tr('软件更新'),
                style: const TextStyle(fontSize: AppType.uiBase),
              ),
              subtitle: Text(
                tr('检查新版本并应用内下载安装（需安装权限）'),
                style: TextStyle(
                  fontSize: AppType.uiCaption,
                  color: context.colors.foregroundSubtle,
                ),
              ),
              trailing: const Icon(Icons.chevron_right, size: 18),
              onTap: () {
                if (AppStateScope.maybeOf(context) != null) {
                  unawaited(checkAndPrompt(context, manual: true));
                }
              },
            ),
            if (AppStateScope.maybeOf(context) case final app?)
              ListenableBuilder(
                listenable: app.uiPrefs,
                builder: (context, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SwitchListTile(
                      key: const ValueKey('settings-update-in-app'),
                      contentPadding: EdgeInsets.zero,
                      secondary: const Icon(Icons.download_outlined, size: 20),
                      title: Text(
                        tr('应用内更新'),
                        style: const TextStyle(fontSize: AppType.uiBase),
                      ),
                      subtitle: Text(
                        tr('关闭后仅提示新版本，不下载也不申请安装权限'),
                        style: TextStyle(
                          fontSize: AppType.uiCaption,
                          color: context.colors.foregroundSubtle,
                        ),
                      ),
                      value: app.uiPrefs.updateInAppEnabled,
                      onChanged: (v) => app.uiPrefs.setUpdateInAppEnabled(v),
                    ),
                    // 更新源（ZPocket v1.3.0）：auto=双通道测速择优——国内走自建
                    // 服务器，海外自动落 GitHub Releases；也可手动固定。
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              tr('更新源'),
                              style: TextStyle(
                                fontSize: AppType.uiCaption,
                                color: context.colors.foregroundSubtle,
                              ),
                            ),
                          ),
                          _UpdateSourceSelector(
                            value: app.uiPrefs.updateSource,
                            onChanged: (v) =>
                                unawaited(app.uiPrefs.setUpdateSource(v)),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              tr('自动=测速择优：国内走自建服务器，海外走 GitHub'),
                              style: TextStyle(
                                fontSize: AppType.uiXs,
                                color: context.colors.foregroundSubtlest,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const AppSectionHeader('声明'),
          _paragraph(
            context,
            tr('本项目为社区驱动的第三方客户端，与 ZCode / 智谱无关联、'
                '未经其授权或认可；ZCode 名称归其所有者。本应用基于开源项目 '
                'zcode-pocket（Apache 2.0）修改。'),
          ),
          const SizedBox(height: 8),
          _paragraph(
            context,
            tr('使用本应用连接 ZCode 官方服务时，须自行遵守官方服务条款：'
                '现行条款默认限非商业的个人研究学习用途，商业使用需与官方另行约定。'),
          ),
          const AppSectionHeader('隐私'),
          _paragraph(
            context,
            tr('本应用无遥测、无第三方统计；聊天与任务数据只连你配置的 '
                'ZCode 桌面端 / 官方服务。凭据保存在系统安全存储，'
                '系统云备份已关闭。'),
          ),
          const SizedBox(height: 8),
          _paragraph(
            context,
            tr('锁屏默认可能显示通知内容：任务标题与最近回复的前 60 字；'
                '可在系统设置中隐藏敏感通知或关闭锁屏通知。'),
          ),
          const SizedBox(height: 8),
          _paragraph(
            context,
            tr('任务与用量快照、会话缓存以明文 JSON 存于应用私有目录，'
                '不参与系统备份；可随时清除，重新打开各页面时自动重建。'),
          ),
          if (AppStateScope.maybeOf(context) != null)
            ListTile(
              key: const ValueKey('about-clear-cache'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.cleaning_services_outlined, size: 20),
              title: Text(
                tr('清除本地缓存'),
                style: const TextStyle(fontSize: AppType.uiBase),
              ),
              subtitle: Text(
                tr('删除任务/会话快照与通知台账；不影响草稿、排队消息、账号与设置'),
                style: TextStyle(
                  fontSize: AppType.uiCaption,
                  color: context.colors.foregroundSubtle,
                ),
              ),
              trailing: const Icon(Icons.chevron_right, size: 18),
              onTap: () => _confirmClearCache(context),
            ),
          ListTile(
            key: const ValueKey('about-export-diag-log'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.bug_report_outlined, size: 20),
            title: Text(
              tr('导出诊断日志'),
              style: const TextStyle(fontSize: AppType.uiBase),
            ),
            subtitle: Text(
              tr('仅含本次运行内存日志，已自动脱敏'),
              style: TextStyle(
                fontSize: AppType.uiCaption,
                color: context.colors.foregroundSubtle,
              ),
            ),
            trailing: const Icon(Icons.chevron_right, size: 18),
            onTap: () => unawaited(_confirmExportDiagnosticLog(context)),
          ),
          const AppSectionHeader('开源'),
          ListTile(
            key: const ValueKey('about-project-license'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.description_outlined, size: 20),
            title: Text(
              tr('项目许可证（Apache 2.0）'),
              style: const TextStyle(fontSize: AppType.uiBase),
            ),
            subtitle: Text(
              tr('Apache License 2.0 全文随包分发'),
              style: TextStyle(
                fontSize: AppType.uiCaption,
                color: context.colors.foregroundSubtle,
              ),
            ),
            trailing: const Icon(Icons.chevron_right, size: 18),
            onTap: () => _openText(
              context,
              asset: 'LICENSE',
              title: tr('项目许可证'),
              markdown: false,
            ),
          ),
          ListTile(
            key: const ValueKey('about-third-party-notices'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.handshake_outlined, size: 20),
            title: Text(
              tr('第三方来源声明'),
              style: const TextStyle(fontSize: AppType.uiBase),
            ),
            subtitle: Text(
              tr('移植来源、品牌图标与商标说明'),
              style: TextStyle(
                fontSize: AppType.uiCaption,
                color: context.colors.foregroundSubtle,
              ),
            ),
            trailing: const Icon(Icons.chevron_right, size: 18),
            onTap: () => _openText(
              context,
              asset: 'THIRD-PARTY-NOTICES.md',
              title: tr('第三方来源声明'),
              markdown: true,
            ),
          ),
          ListTile(
            key: const ValueKey('about-dependency-licenses'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.inventory_2_outlined, size: 20),
            title: Text(
              tr('开源依赖许可'),
              style: const TextStyle(fontSize: AppType.uiBase),
            ),
            subtitle: Text(
              tr('随安装包分发的第三方依赖许可文本'),
              style: TextStyle(
                fontSize: AppType.uiCaption,
                color: context.colors.foregroundSubtle,
              ),
            ),
            trailing: const Icon(Icons.chevron_right, size: 18),
            onTap: () => showLicensePage(
              context: context,
              applicationName: 'ZPocket',
              applicationLegalese:
                  tr('非官方第三方客户端，与 ZCode/智谱无关联。') +
                  '\n' +
                  tr('第三方来源详见仓库 THIRD-PARTY-NOTICES.md。'),
            ),
          ),
          const AppSectionHeader('版权'),
          _paragraph(context, 'Copyright © 2026 JZYLukis and ZPocket contributors'),
        ],
      ),
    );
  }

  Widget _header(BuildContext context) {
    final version = _version;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: context.colors.brand,
              borderRadius: BorderRadius.circular(AppRadius.block),
            ),
            // 字阶守卫：标记字号走 uiXl；Container 宽高给出紧约束，
            // Padding 内收后 FittedBox 真正放大到约 50% 块宽（视觉代理
            // 复核：此前 FittedBox 在松约束下只守字号、实际未放大）。
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: FittedBox(
                fit: BoxFit.contain,
                child: Text(
                  'Z',
                  style: TextStyle(
                    fontSize: AppType.uiXl,
                    fontWeight: FontWeight.w700,
                    color: context.colors.onBrand,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ZPocket',
                  style: TextStyle(
                    fontSize: AppType.uiXl,
                    fontWeight: FontWeight.w600,
                    color: context.colors.foreground,
                  ),
                ),
                if (version != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    version,
                    style: TextStyle(
                      fontSize: AppType.uiCaption,
                      color: context.colors.foregroundSubtle,
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Text(
                  tr('ZCode 桌面端的非官方安卓客户端'),
                  style: TextStyle(
                    fontSize: AppType.uiCaption,
                    color: context.colors.foregroundSubtle,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _paragraph(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 2),
      child: Text(
        text,
        style: TextStyle(
          fontSize: AppType.uiCaption,
          height: 1.6,
          color: context.colors.foregroundSubtle,
        ),
      ),
    );
  }

  /// 清除本地缓存：确认弹窗走统一 showConfirmDialog（红确认键+触感，
  /// 统一确认弹窗红键主操作）→ 清 LocalCacheStore 全部
  /// 快照 + 通知台账 → SnackBar 反馈。草稿/队列/账号/偏好各有独立存储，
  /// 不在此动作范围内。
  Future<void> _confirmClearCache(BuildContext context) async {
    final app = AppStateScope.maybeOf(context);
    if (app == null) return;
    final ok = await showConfirmDialog(
      context,
      title: tr('清除本地缓存？'),
      message: tr('将删除本机的任务/会话快照与通知台账（明文 JSON 缓存），'
          '重新打开各页面时会重新加载；不会删除草稿、排队消息、'
          '账号与设置。'),
      confirmLabel: tr('清除'),
    );
    if (!ok) return;
    await app.cacheStore?.clearAll();
    await app.notifyStore?.clearLedger();
    sharedExternalQuotaClient.clearCache();
    sharedStartPlanDirectClient.clearCache();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('已清除本地缓存'))),
    );
  }

  /// 导出脱敏诊断日志：仅含本次运行内存环形缓冲日志，复用 cache/artifacts/
  /// FileProvider 分享通道，不改权限、不落常驻日志。
  Future<void> _confirmExportDiagnosticLog(BuildContext context) async {
    final app = AppStateScope.maybeOf(context);
    final count = DiagnosticLogBuffer.instance.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('导出诊断日志')),
        content: Text(
          tr('将导出本次运行的内存日志（已自动脱敏，移除令牌、密钥、路径用户名与设备 ID 等敏感信息）。'),
          style: TextStyle(
            fontSize: AppType.uiCaption,
            height: 1.5,
            color: dialogContext.colors.foregroundSubtle,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('取消')),
          ),
          FilledButton(
            key: const ValueKey('about-export-diag-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(tr('导出')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final profile = app?.activeProfile;
    final connectionMode = switch (profile) {
      AccountV2Profile _ => 'Relay',
      RelayProfile _ => 'LAN/Relay',
      _ => 'Disconnected',
    };
    String? osVersion;
    try {
      osVersion = '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';
    } catch (_) {
      osVersion = null;
    }
    final content = DiagnosticLogBuffer.instance.exportText(
      header: DiagnosticHeaderInfo(
        appVersion: _version,
        buildNumber: _buildNumber,
        osVersion: osVersion,
        connectionMode: connectionMode,
        desktopVersion: app?.desktopAppVersion,
      ),
    );
    final fileName = formatDiagnosticLogFileName(DateTime.now());
    final bytes = Uint8List.fromList(utf8.encode(content));
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    await shareBytesAsFile(context, fileName, bytes);
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          count > 0
              ? tr('已生成脱敏诊断日志')
              : tr('当前暂无运行日志，已导出基础信息'),
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  void _openText(
    BuildContext context, {
    required String asset,
    required String title,
    required bool markdown,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => LicenseTextPage(
          asset: asset,
          title: title,
          markdown: markdown,
        ),
      ),
    );
  }
}

/// 许可/声明全文页：资产原文直出（LICENSE 用等宽可选中；Markdown 声明
/// 用现有 MarkdownView 渲染，避免 `#` 记号裸露）。
class LicenseTextPage extends StatefulWidget {
  final String asset;
  final String title;
  final bool markdown;

  const LicenseTextPage({
    super.key,
    required this.asset,
    required this.title,
    this.markdown = false,
  });

  @override
  State<LicenseTextPage> createState() => _LicenseTextPageState();
}

class _LicenseTextPageState extends State<LicenseTextPage> {
  late Future<String> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<String> _load() => rootBundle.loadString(widget.asset);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        title: Text(widget.title, style: const TextStyle(fontSize: AppType.uiLg)),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: context.colors.border),
        ),
      ),
      body: FutureBuilder<String>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError || snapshot.data == null) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    tr('读取失败'),
                    style: TextStyle(color: context.colors.foregroundSubtle),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => setState(() => _future = _load()),
                    child: Text(tr('重试')),
                  ),
                ],
              ),
            );
          }
          final text = snapshot.data!;
          if (widget.markdown) {
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              child: MarkdownView(data: text, codeHighlightEnabled: false),
            );
          }
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            child: SelectableText(
              text,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: AppType.uiCaption,
                height: 1.5,
                color: context.colors.foreground,
              ),
            ),
          );
        },
      ),
    );
  }
}

/// ZPocket 更新源三档段选器（与外观页同款 token 化 50dp 触控高）。
class _UpdateSourceSelector extends StatelessWidget {
  const _UpdateSourceSelector({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  static const _options = [
    ('auto', '自动'),
    ('selfhost', '自建'),
    ('github', 'GitHub'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('update-source-selector'),
      height: 50,
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: context.colors.borderFaint),
      ),
      child: Row(
        children: [
          for (final (id, label) in _options)
            Expanded(
              child: GestureDetector(
                key: ValueKey('update-source-$id'),
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(id),
                child: Container(
                  alignment: Alignment.center,
                  padding: const EdgeInsets.all(3),
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: value == id
                          ? context.colors.selected
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppType.uiCaption,
                        color: value == id
                            ? context.colors.foreground
                            : context.colors.foregroundSubtle,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
