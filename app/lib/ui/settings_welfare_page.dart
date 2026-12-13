import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import '../core/l10n.dart';
import '../core/localized_text.dart';
import '../core/theme.dart';
import '../core/welfare_human_check.dart';
import '../state/app_state.dart';
import '../state/app_state_scope.dart';
import '../state/welfare_center_controller.dart';
import '../transport/marketing_client.dart';
import 'login_page.dart';
import 'marketing_captcha_page.dart';

typedef WelfareChallengeBuilder =
    WelfareArithmeticChallenge Function({
      WelfareArithmeticChallenge? avoid,
    });

/// 福利领取防脚本确认与口算真人校验共用弹窗。
///
/// 在进入官方阿里云验证码 SDK 之前展示明确的「目标账号名 + 目标福利名」，
/// 并要求完成一道简单的两位以内四则整数口算才能解锁确认按钮。
Future<bool> confirmWelfareClaimWithHumanCheck(
  BuildContext context, {
  required String accountDisplayName,
  required String rewardName,
  WelfareChallengeBuilder? challengeBuilder,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => _WelfareHumanCheckDialog(
      accountDisplayName: accountDisplayName,
      rewardName: rewardName,
      challengeBuilder: challengeBuilder,
    ),
  );
  return result == true;
}

class _WelfareHumanCheckDialog extends StatefulWidget {
  const _WelfareHumanCheckDialog({
    required this.accountDisplayName,
    required this.rewardName,
    this.challengeBuilder,
  });

  final String accountDisplayName;
  final String rewardName;
  final WelfareChallengeBuilder? challengeBuilder;

  @override
  State<_WelfareHumanCheckDialog> createState() =>
      _WelfareHumanCheckDialogState();
}

class _WelfareHumanCheckDialogState extends State<_WelfareHumanCheckDialog> {
  final _answerController = TextEditingController();
  late WelfareArithmeticChallenge _challenge;
  bool _solved = false;
  String? _errorText;
  bool _autoDismissed = false;
  bool _popped = false;

  void _popOnce(bool result) {
    if (_popped || !mounted) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    _popped = true;
    Navigator.of(context).pop(result);
  }

  @override
  void initState() {
    super.initState();
    _challenge = _nextChallenge();
  }

  @override
  void dispose() {
    _answerController.dispose();
    super.dispose();
  }

  WelfareArithmeticChallenge _nextChallenge({
    WelfareArithmeticChallenge? avoid,
  }) {
    final custom = widget.challengeBuilder;
    if (custom != null) return custom(avoid: avoid);
    return generateWelfareArithmeticChallenge(avoid: avoid);
  }

  void _refreshChallenge() {
    setState(() {
      _challenge = _nextChallenge(avoid: _challenge);
      _answerController.clear();
      _solved = false;
      _errorText = null;
    });
  }

  void _onChanged(String raw) {
    final trimmed = raw.trim();
    final ok = _challenge.verify(trimmed);
    final answerLen = _challenge.answer.toString().length;
    setState(() {
      _solved = ok;
      if (ok || trimmed.isEmpty || trimmed.length < answerLen) {
        _errorText = null;
      } else {
        _errorText = '答案不正确，请重新计算或换一题';
      }
    });
  }

  void _onSubmitted(String raw) {
    final app = AppStateScope.maybeOf(context);
    if (app != null && !app.uiPrefs.welfareEnabled) {
      _popOnce(false);
      return;
    }
    final ok = _challenge.verify(raw);
    if (ok) {
      _popOnce(true);
      return;
    }
    setState(() {
      _solved = false;
      _errorText = '答案不正确，请重新计算或换一题';
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.maybeOf(context);
    if (app == null) return _buildDialog(context, featureEnabled: true);
    return ListenableBuilder(
      listenable: app.uiPrefs,
      builder: (context, _) {
        final enabled = app.uiPrefs.welfareEnabled;
        if (!enabled && !_autoDismissed) {
          _autoDismissed = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _popOnce(false);
          });
        }
        return _buildDialog(context, featureEnabled: enabled);
      },
    );
  }

  Widget _buildDialog(BuildContext context, {required bool featureEnabled}) {
    final c = context.colors;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _popped = true;
      },
      child: AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      titlePadding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
      contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
      actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
      title: const Text(
        '确认领取官方福利',
        style: TextStyle(fontSize: AppType.uiLg, fontWeight: FontWeight.w600),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 目标账号与福利名称常驻顶部固定区，避免 Android 软键盘弹出时被滚动出视口。
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: c.brandAccent.withValues(alpha: AppAlpha.faint),
                borderRadius: BorderRadius.circular(AppRadius.sm),
                border: Border.all(color: c.borderFaint),
              ),
              child: Text(
                '确认以账号「${widget.accountDisplayName}」领取「${widget.rewardName}」',
                style: TextStyle(
                  fontSize: AppType.uiBase,
                  fontWeight: FontWeight.w600,
                  color: c.foreground,
                  height: 1.3,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '请先完成下方简单口算以确认本人操作，随后将进入官方安全验证。',
                      style: TextStyle(
                        fontSize: AppType.uiCaption,
                        color: c.foregroundSubtle,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: c.surface,
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                        border: Border.all(color: c.borderFaint),
                      ),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            _challenge.expression,
                            translate: false,
                            style: TextStyle(
                              fontSize: AppType.uiXl,
                              fontWeight: FontWeight.w700,
                              color: c.foreground,
                            ),
                          ),
                          TextButton.icon(
                            key: const ValueKey('welfare-check-refresh'),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(48, 48),
                            ),
                            onPressed: _refreshChallenge,
                            icon: const Icon(Icons.refresh, size: 16),
                            label: const Text('换一题'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const ValueKey('welfare-check-answer'),
                      controller: _answerController,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(4),
                      ],
                      onChanged: _onChanged,
                      onSubmitted: _onSubmitted,
                      decoration: InputDecoration(
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        labelText: tr('计算结果'),
                        hintText: tr('输入整数答案'),
                        errorText: _errorText == null ? null : tr(_errorText!),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('welfare-check-cancel'),
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: () => _popOnce(false),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const ValueKey('welfare-check-confirm'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(48, 48),
            backgroundColor: c.brandAccent,
            foregroundColor: c.onBrandAccent,
          ),
          onPressed: (_solved && featureEnabled)
              ? () => _popOnce(true)
              : null,
          child: const Text('确认领取'),
        ),
      ],
      ),
    );
  }
}

/// 设置「福利中心」：列出全部已登录账号的福利活动、领取状态与 Start Plan 余量。
///
/// 职责边界：
/// - 严格逐账号手动确认并分别领取，绝不提供一键批量全领；
/// - 直连官方服务，不依赖桌面端在线。
class SettingsWelfarePage extends StatefulWidget {
  const SettingsWelfarePage({super.key});

  static int _openCount = 0;

  /// 是否已处于打开状态（供通知点击防重入使用）。
  static bool get isRouteOpen => _openCount > 0;

  /// 测试/截图注入缝：代替真实阿里云 WebView 验证码页。
  @visibleForTesting
  static Future<MarketingCaptchaProof?> Function(
    BuildContext context,
    MarketingCaptchaConfig config,
  )?
  debugCaptchaLauncher;

  /// 测试/截图注入缝：固定口算题以便自动化验证与真字体采集。
  @visibleForTesting
  static WelfareChallengeBuilder? debugChallengeBuilder;

  @override
  State<SettingsWelfarePage> createState() => _SettingsWelfarePageState();
}

class _SettingsWelfarePageState extends State<SettingsWelfarePage> {
  WelfareCenterController? _ctrl;
  bool _initialRequested = false;
  bool _togglingEnabled = false;
  int _toggleSeq = 0;
  int _lastAccountRev = -1;

  @override
  void initState() {
    super.initState();
    SettingsWelfarePage._openCount++;
  }

  @override
  void dispose() {
    SettingsWelfarePage._openCount = (SettingsWelfarePage._openCount - 1).clamp(
      0,
      999,
    );
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = AppStateScope.of(context);
    final ctrl = app.ensureWelfareCenter();
    _ctrl = ctrl;
    final rev = app.accountChangeRevision;
    if (!app.uiPrefs.welfareEnabled) {
      _initialRequested = false;
      _lastAccountRev = rev;
      return;
    }
    if (!_initialRequested) {
      _initialRequested = true;
      _lastAccountRev = rev;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && app.uiPrefs.welfareEnabled) unawaited(ctrl.refreshAll());
      });
    } else if (_lastAccountRev != rev) {
      _lastAccountRev = rev;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && app.uiPrefs.welfareEnabled) unawaited(ctrl.refreshAll());
      });
    }
  }

  Future<void> _toggleWelfareEnabled(
    AppState app,
    WelfareCenterController ctrl,
    bool enabled,
  ) async {
    final seq = ++_toggleSeq;
    if (enabled) {
      // 先占位防止开启过渡期 didChangeDependencies 重复触发 refreshAll，也避免闪现「暂无已登录账号」。
      setState(() {
        _initialRequested = true;
        _togglingEnabled = true;
        _lastAccountRev = app.accountChangeRevision;
      });
    } else {
      setState(() {
        _initialRequested = false;
        _togglingEnabled = false;
      });
    }
    try {
      await app.setWelfareEnabled(enabled, checkNotifications: false);
      if (!mounted || seq != _toggleSeq) return;
      if (enabled && app.uiPrefs.welfareEnabled) {
        _initialRequested = true;
        _lastAccountRev = app.accountChangeRevision;
        await ctrl.refreshAll(forceBalance: true);
      } else {
        _initialRequested = false;
      }
    } finally {
      if (mounted && seq == _toggleSeq && _togglingEnabled) {
        setState(() => _togglingEnabled = false);
      }
    }
  }

  Future<void> _openLoginAndRefresh(
    AppState app,
    WelfareCenterController ctrl,
  ) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const LoginPage()));
    if (!mounted) return;
    try {
      await app.reattachAfterAccountLogin();
    } catch (_) {}
    if (!mounted || !app.uiPrefs.welfareEnabled) return;
    await ctrl.refreshAll(forceBalance: true);
  }

  Future<void> _handleClaim(
    WelfareCenterController ctrl,
    WelfareAccountEntry entry,
  ) async {
    final app = AppStateScope.of(context);
    if (!app.uiPrefs.welfareEnabled) return;
    final delivery = entry.delivery;
    if (delivery == null) return;
    final rawTitle = (delivery.title ?? '').trim();
    final rawDesc = (delivery.description ?? '').trim();
    final rewardName = rawTitle.isNotEmpty
        ? rawTitle
        : (rawDesc.isNotEmpty ? rawDesc : tr('官方福利'));

    final confirmed = await confirmWelfareClaimWithHumanCheck(
      context,
      accountDisplayName: entry.account.displayName,
      rewardName: rewardName,
      challengeBuilder: SettingsWelfarePage.debugChallengeBuilder,
    );
    if (!confirmed || !mounted || !app.uiPrefs.welfareEnabled) return;

    final outcome = await ctrl.claimForAccount(
      accountId: entry.account.id,
      expectedDelivery: delivery,
      captchaLauncher: (config) async {
        if (!mounted || !app.uiPrefs.welfareEnabled) return null;
        final seam = SettingsWelfarePage.debugCaptchaLauncher;
        if (seam != null) return seam(context, config);
        return Navigator.of(context).push<MarketingCaptchaProof>(
          MaterialPageRoute(
            builder: (_) => MarketingCaptchaPage(
              config: config,
              language: Localizations.localeOf(context).toLanguageTag(),
            ),
          ),
        );
      },
    );
    if (!mounted || !app.uiPrefs.welfareEnabled) return;

    if (outcome.success) {
      final sep = L10n.resolvedLocale == 'en-US' ? ', ' : '、';
      final names = outcome.entitlementNames.join(sep);
      final msg = names.isEmpty
          ? tr('已领取，可在模型选择中切换使用')
          : tr('已领取：$names');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg, translate: false)),
      );
      return;
    }
    if (outcome.cancelled) return;
    if (outcome.serverOrigin && outcome.message.trim().isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(outcome.message.trim(), translate: false)),
      );
      return;
    }
    final fallback = outcome.rateLimited
        ? '请求过于频繁，请停手稍后或前往电脑端领取'
        : outcome.terminal
        ? '活动已结束或套餐暂不可领取。'
        : outcome.authRequired
        ? '账号凭据已失效，请重新登录后再领取。'
        : outcome.verificationFailed
        ? '安全验证未完成，请重新验证后再领取。'
        : '领取结果未知，请稍后重试。';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(fallback)),
    );
  }

  Future<void> _handleDismiss(
    WelfareCenterController ctrl,
    WelfareAccountEntry entry,
  ) async {
    if (!AppStateScope.of(context).uiPrefs.welfareEnabled) return;
    final delivery = entry.delivery;
    if (delivery == null) return;
    await ctrl.dismissForAccount(entry.account.id, delivery.campaignId);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已忽略本次活动提醒')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final ctrl = _ctrl ?? app.ensureWelfareCenter();
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        title: const Text('福利中心', style: TextStyle(fontSize: AppType.uiLg)),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: context.colors.border),
        ),
        actions: [
          ListenableBuilder(
            listenable: Listenable.merge([app.uiPrefs, ctrl]),
            builder: (context, _) {
              if (!app.uiPrefs.welfareEnabled) {
                return const SizedBox.shrink();
              }
              return IconButton(
                key: const ValueKey('welfare-refresh'),
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                tooltip: tr('刷新'),
                icon: const Icon(Icons.refresh, size: 20),
                onPressed: ctrl.refreshing
                    ? null
                    : () => unawaited(ctrl.refreshAll(forceBalance: true)),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: Listenable.merge([app.uiPrefs, ctrl, L10n.changes]),
          builder: (context, _) {
            final enabled = app.uiPrefs.welfareEnabled;
            final entries = ctrl.entries;
            return Column(
              children: [
                if (enabled && (ctrl.refreshing || _togglingEnabled))
                  LinearProgressIndicator(
                    minHeight: 2,
                    color: context.colors.brandAccent,
                    backgroundColor: context.colors.borderFaint,
                  ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      16,
                      16,
                      24 + MediaQuery.paddingOf(context).bottom,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 660),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _WelfareMasterToggleCard(
                              enabled: enabled,
                              onChanged: (v) =>
                                  unawaited(_toggleWelfareEnabled(app, ctrl, v)),
                            ),
                            const SizedBox(height: 12),
                            if (!enabled)
                              const _WelfareDisabledCard()
                            else ...[
                              _IntroBanner(),
                              const SizedBox(height: 12),
                              if (entries.isEmpty &&
                                  !ctrl.refreshing &&
                                  !_togglingEnabled)
                                _EmptyAccountsCard(
                                  onLogin: () => _openLoginAndRefresh(app, ctrl),
                                )
                              else
                                for (var i = 0; i < entries.length; i++) ...[
                                  if (i > 0) const SizedBox(height: 12),
                                  _WelfareAccountCard(
                                    entry: entries[i],
                                    onClaim: () => unawaited(
                                      _handleClaim(ctrl, entries[i]),
                                    ),
                                    onDismiss: () => unawaited(
                                      _handleDismiss(ctrl, entries[i]),
                                    ),
                                    onRetry: () => unawaited(
                                      ctrl.retryAccount(entries[i].account.id),
                                    ),
                                    onRelogin: () => unawaited(
                                      _openLoginAndRefresh(app, ctrl),
                                    ),
                                  ),
                                ],
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _WelfareMasterToggleCard extends StatelessWidget {
  const _WelfareMasterToggleCard({
    required this.enabled,
    required this.onChanged,
  });

  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      key: const ValueKey('welfare-feature-card'),
      color: c.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.borderFaint),
      ),
      clipBehavior: Clip.antiAlias,
      child: SwitchListTile(
        key: const ValueKey('welfare-feature-toggle'),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        value: enabled,
        onChanged: onChanged,
        title: const Text(
          '官方福利功能',
          style: TextStyle(
            fontSize: AppType.uiBase,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          enabled
              ? '关闭后将立即停用首页福利卡、活动查询、手动领取并清理福利提醒'
              : '默认关闭。开启后将恢复首页福利卡、活动查询、手动领取与福利提醒',
          style: const TextStyle(fontSize: AppType.uiCaption),
        ),
      ),
    );
  }
}

class _WelfareDisabledCard extends StatelessWidget {
  const _WelfareDisabledCard();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      key: const ValueKey('welfare-disabled-card'),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.borderFaint),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.card_giftcard_outlined,
            size: 36,
            color: c.foregroundSubtle,
          ),
          const SizedBox(height: 12),
          Text(
            '官方福利功能已关闭',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: AppType.uiBase,
              fontWeight: FontWeight.w600,
              color: c.foreground,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '关闭期间不会发起官方福利活动查询、首页福利卡展示、手动领取或福利提醒通知。基础订阅用量与已生效福利包余量仍可在「订阅用量」和首页「用量速览」中正常查看。',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: AppType.uiCaption,
              color: c.foregroundSubtle,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

class _IntroBanner extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.colors.borderFaint),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.card_giftcard_outlined,
            size: 18,
            color: context.colors.brandAccent,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '直连官方服务查询各账号福利包余量与活动状态；每账号需分别确认与口算验证后领取。',
              style: TextStyle(
                fontSize: AppType.uiCaption,
                color: context.colors.foregroundSubtle,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyAccountsCard extends StatelessWidget {
  const _EmptyAccountsCard({required this.onLogin});

  final VoidCallback onLogin;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.colors.borderFaint),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.manage_accounts_outlined,
            size: 36,
            color: context.colors.foregroundSubtle,
          ),
          const SizedBox(height: 12),
          Text(
            '暂无已登录账号',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: AppType.uiBase,
              fontWeight: FontWeight.w600,
              color: context.colors.foreground,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '请先登录 ZCode 账号，再查看各账号福利活动与福利包余量。',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: AppType.uiCaption,
              color: context.colors.foregroundSubtle,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey('welfare-empty-login'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(48, 48),
              backgroundColor: context.colors.brandAccent,
              foregroundColor: context.colors.onBrandAccent,
            ),
            onPressed: onLogin,
            child: const Text('去登录账号'),
          ),
        ],
      ),
    );
  }
}

class _WelfareAccountCard extends StatelessWidget {
  const _WelfareAccountCard({
    required this.entry,
    required this.onClaim,
    required this.onDismiss,
    required this.onRetry,
    required this.onRelogin,
  });

  final WelfareAccountEntry entry;
  final VoidCallback onClaim;
  final VoidCallback onDismiss;
  final VoidCallback onRetry;
  final VoidCallback onRelogin;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      key: ValueKey('welfare-account-${entry.account.id}'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: entry.isCurrent ? c.brandAccent : c.borderFaint,
          width: entry.isCurrent ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.person_outline,
                size: 18,
                color: entry.isCurrent ? c.brandAccentBright : c.foregroundSubtle,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  entry.account.displayName,
                  translate: false,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.uiLg,
                    fontWeight: FontWeight.w600,
                    color: c.foreground,
                  ),
                ),
              ),
              if (entry.isCurrent) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: c.brandAccent.withValues(alpha: AppAlpha.faint),
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                  child: Text(
                    '当前',
                    style: TextStyle(
                      fontSize: AppType.uiXs,
                      fontWeight: FontWeight.w600,
                      color: c.brandAccentBright,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          _BalanceSection(entry: entry),
          const SizedBox(height: 12),
          Container(height: 1, color: c.borderFaint),
          const SizedBox(height: 12),
          _CampaignSection(
            entry: entry,
            onClaim: onClaim,
            onDismiss: onDismiss,
            onRetry: onRetry,
            onRelogin: onRelogin,
          ),
        ],
      ),
    );
  }
}

class _BalanceSection extends StatelessWidget {
  const _BalanceSection({required this.entry});

  final WelfareAccountEntry entry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '福利包与 Start Plan 余量',
              style: TextStyle(
                fontSize: AppType.uiXs,
                fontWeight: FontWeight.w600,
                color: c.foregroundSubtle,
              ),
            ),
            if (entry.balanceStatus == WelfareBalanceStatus.available &&
                (entry.balancePlanName ?? '').trim().isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(AppRadius.bubbleTail),
                ),
                child: Text(
                  entry.balancePlanName!.trim(),
                  translate: false,
                  style: TextStyle(
                    fontSize: AppType.uiXs,
                    color: c.foregroundSubtle,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        switch (entry.balanceStatus) {
          WelfareBalanceStatus.loading => Text(
            '正在读取余量…',
            style: TextStyle(
              fontSize: AppType.uiCaption,
              color: c.foregroundSubtle,
            ),
          ),
          WelfareBalanceStatus.authRequired => Text(
            '凭据已失效，无法读取余量',
            style: TextStyle(
              fontSize: AppType.uiCaption,
              color: c.warning,
            ),
          ),
          WelfareBalanceStatus.unavailable => Text(
            '暂无法读取余量',
            style: TextStyle(
              fontSize: AppType.uiCaption,
              color: c.foregroundSubtle,
            ),
          ),
          WelfareBalanceStatus.none => Text(
            '当前暂无生效中的 Start Plan / 福利包',
            style: TextStyle(
              fontSize: AppType.uiCaption,
              color: c.foregroundSubtle,
            ),
          ),
          WelfareBalanceStatus.available => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < entry.balanceWindows.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                _BalanceBucketRow(bucket: entry.balanceWindows[i]),
              ],
            ],
          ),
        },
      ],
    );
  }
}

class _BalanceBucketRow extends StatelessWidget {
  const _BalanceBucketRow({required this.bucket});

  final WelfareBalanceBucket bucket;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final pct = bucket.remainingPercent;
    final pctText = pct == pct.roundToDouble()
        ? '${pct.toInt()}%'
        : '${pct.toStringAsFixed(1)}%';
    final low = pct <= 15;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                bucket.label,
                translate: false,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppType.uiSm,
                  color: c.foreground,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '剩余 $pctText',
              style: TextStyle(
                fontSize: AppType.uiXs,
                fontWeight: FontWeight.w600,
                color: low ? c.warning : c.brandAccentBright,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.bubbleTail),
          child: LinearProgressIndicator(
            value: (pct / 100.0).clamp(0.0, 1.0),
            minHeight: 4,
            color: low ? c.warning : c.brandAccent,
            backgroundColor: c.borderFaint,
          ),
        ),
        if (bucket.resetText.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            '重置 ${bucket.resetText}',
            style: TextStyle(
              fontSize: AppType.uiXs,
              color: c.foregroundSubtle,
            ),
          ),
        ],
      ],
    );
  }
}

class _CampaignSection extends StatelessWidget {
  const _CampaignSection({
    required this.entry,
    required this.onClaim,
    required this.onDismiss,
    required this.onRetry,
    required this.onRelogin,
  });

  final WelfareAccountEntry entry;
  final VoidCallback onClaim;
  final VoidCallback onDismiss;
  final VoidCallback onRetry;
  final VoidCallback onRelogin;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    switch (entry.touchStatus) {
      case WelfareTouchStatus.loading:
        return Row(
          children: [
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '正在检查福利活动…',
                style: TextStyle(
                  fontSize: AppType.uiCaption,
                  color: c.foregroundSubtle,
                ),
              ),
            ),
          ],
        );

      case WelfareTouchStatus.claimed:
        final sep = L10n.resolvedLocale == 'en-US' ? ', ' : '、';
        final names = entry.claimedNames.join(sep);
        return Row(
          children: [
            Icon(Icons.check_circle_outline, size: 18, color: c.success),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                names.isEmpty ? tr('已领取') : tr('已领取：$names'),
                translate: false,
                style: TextStyle(
                  fontSize: AppType.uiSm,
                  fontWeight: FontWeight.w600,
                  color: c.success,
                ),
              ),
            ),
          ],
        );

      case WelfareTouchStatus.none:
        return Text(
          '当前暂无可领福利',
          style: TextStyle(
            fontSize: AppType.uiSm,
            color: c.foregroundSubtle,
          ),
        );

      case WelfareTouchStatus.failed:
        return Row(
          children: [
            Icon(Icons.error_outline, size: 18, color: c.warning),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '检查失败，请检查网络后重试',
                style: TextStyle(fontSize: AppType.uiSm, color: c.warning),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              key: ValueKey('welfare-retry-${entry.account.id}'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(48, 48),
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(
                    Radius.circular(AppRadius.sm),
                  ),
                ),
              ),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('重试'),
            ),
          ],
        );

      case WelfareTouchStatus.authRequired:
        return Row(
          children: [
            Icon(Icons.lock_outline, size: 18, color: c.warning),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '凭据失效，请重新登录',
                style: TextStyle(fontSize: AppType.uiSm, color: c.warning),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              key: ValueKey('welfare-relogin-${entry.account.id}'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(48, 48),
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(
                    Radius.circular(AppRadius.sm),
                  ),
                ),
              ),
              onPressed: onRelogin,
              child: const Text('去重新登录'),
            ),
          ],
        );

      case WelfareTouchStatus.claimable:
        final d = entry.delivery!;
        final title = (d.title ?? '').trim();
        final desc = (d.description ?? '').trim();
        final btnLabel = (d.buttonText ?? '').trim();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.auto_awesome_outlined, size: 18, color: c.brandAccent),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (title.isNotEmpty)
                        Text(
                          '${tr('待领取：')}$title',
                          translate: false,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: AppType.uiBase,
                            fontWeight: FontWeight.w600,
                            color: c.foreground,
                          ),
                        )
                      else
                        Text(
                          '待领取：官方福利',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: AppType.uiBase,
                            fontWeight: FontWeight.w600,
                            color: c.foreground,
                          ),
                        ),
                      if (desc.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          desc,
                          translate: false,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: AppType.uiCaption,
                            color: c.foregroundSubtle,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            if (entry.dismissedInLedger) ...[
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 18,
                    child: Center(
                      child: Icon(
                        Icons.notifications_off_outlined,
                        size: 14,
                        color: c.foregroundSubtle,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '已忽略通知提醒（仍可在此手动领取）',
                      style: TextStyle(
                        fontSize: AppType.uiXs,
                        color: c.foregroundSubtle,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (entry.claimError != null) ...[
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.error_outline, size: 16, color: c.warning),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      entry.claimError!,
                      translate: !entry.claimErrorServerOrigin,
                      style: TextStyle(
                        fontSize: AppType.uiCaption,
                        color: c.warning,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (entry.rateLimited && entry.claimErrorServerOrigin) ...[
              const SizedBox(height: 4),
              Text(
                '已触发限流或风控提示，请前往电脑端 ZCode 客户端完成领取。',
                style: TextStyle(
                  fontSize: AppType.uiCaption,
                  color: c.foregroundSubtle,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton(
                  key: ValueKey('welfare-claim-${entry.account.id}'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    backgroundColor: c.brandAccent,
                    foregroundColor: c.onBrandAccent,
                  ),
                  onPressed: entry.claiming ? null : onClaim,
                  child: entry.claiming
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 8),
                            const Text('领取中…'),
                          ],
                        )
                      : btnLabel.isEmpty
                      ? const Text('领取')
                      : Text(btnLabel, translate: false),
                ),
                if (!entry.dismissedInLedger)
                  OutlinedButton(
                    key: ValueKey('welfare-dismiss-${entry.account.id}'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      shape: const RoundedRectangleBorder(
                        borderRadius: BorderRadius.all(
                          Radius.circular(AppRadius.sm),
                        ),
                      ),
                    ),
                    onPressed: entry.claiming ? null : onDismiss,
                    child: const Text('忽略本次活动'),
                  ),
              ],
            ),
          ],
        );
    }
  }
}
