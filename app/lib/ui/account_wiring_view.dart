import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart' hide Text;

import '../core/localized_text.dart';
import '../core/text_layout.dart';
import '../core/theme.dart';
import '../state/account_store.dart';
import '../state/app_state.dart';
import '../state/app_state_scope.dart';
import '../state/device_stack_registry.dart' show AccountRebindRequired;
import '../transport/connection_params.dart';
import '../transport/z_transport.dart';
import 'account_wiring_model.dart';
import 'computer_actions.dart';
import 'device_list_page.dart';
import 'login_page.dart';
import 'pairing_page.dart';
import 'settings_conversation_page.dart';

/// 账号↔电脑独立双列关系连线图（account-wiring-6）：
/// 左列＝独立账号列表、右列＝独立物理电脑列表（含同账号云端在线新发现）、
/// 中间＝支持跨行与换号引导的连线槽。切换当前状态时两列卡片位置稳定不跳位。
///
/// 纯模型部分（独立双列构建／几何／双轴正交线型）在 `account_wiring_model.dart`。

/// 连线图及其上的全部账号/电脑操作。宿主只需给 Scaffold 与标题。
class AccountWiringView extends StatefulWidget {
  const AccountWiringView({super.key});

  @override
  State<AccountWiringView> createState() => _AccountWiringViewState();
}

class _AccountWiringViewState extends State<AccountWiringView> {
  final _dialogControllers = <TextEditingController>[];
  List<StoredAccount> _accounts = const [];
  String? _currentAccountId;
  DesktopOverview? _overview;
  bool _overviewLoading = false;
  bool _legendExpanded = false;
  AppState? _listened;
  int _accountRevision = -1;
  int _accountLoadSerial = 0;

  /// 页面内位置稳定性记忆：切换当前账号/电脑时不跳位；仅新增/删号/
  /// 改绑完成时平滑更新。
  List<String> _stableAccountKeys = const [];
  List<String> _stableComputerKeys = const [];

  /// 主动点按连接/重连/云端加入时的即时反馈集合（即使 overview 缓存
  /// 仍标 offline 也立刻呈现「连接中…」）。
  final Set<String> _connectingSids = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _bootstrap();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = AppStateScope.of(context);
    if (identical(_listened, app)) return;
    final switched = _listened != null;
    _listened?.removeListener(_onAppChanged);
    app.addListener(_onAppChanged);
    _listened = app;
    if (switched) {
      _accountRevision = -1;
      _stableAccountKeys = const [];
      _stableComputerKeys = const [];
      unawaited(_bootstrap());
    }
  }

  @override
  void dispose() {
    _listened?.removeListener(_onAppChanged);
    for (final c in _dialogControllers) {
      c.dispose();
    }
    super.dispose();
  }

  void _onAppChanged() {
    if (!mounted) return;
    final app = _listened;
    if (app != null && _accountRevision != app.accountChangeRevision) {
      unawaited(_reloadAccounts());
    }
    setState(() {});
  }

  Future<void> _bootstrap() async {
    await _reloadAccounts();
    await _refreshOverview();
  }

  Future<void> _reloadAccounts() async {
    final serial = ++_accountLoadSerial;
    final app = AppStateScope.of(context);
    final revision = app.accountChangeRevision;
    final accounts = await app.accountStore.listAccounts();
    final current = await app.accountStore.lastUsedAccountId;
    if (!mounted || serial != _accountLoadSerial) return;
    _accountRevision = revision;
    setState(() {
      _accounts = accounts;
      _currentAccountId = current;
    });
  }

  String? _activeAccountId(AppState app) => wiringActiveAccountId(
    app.activeProfile,
    fallbackAccountId: _currentAccountId,
  );

  String _accountDisplayName(String accountId) {
    for (final a in _accounts) {
      if (a.id == accountId) return wiringAccountName(a);
    }
    return accountId;
  }

  Future<void> _refreshOverview({bool force = false}) async {
    final app = AppStateScope.of(context);
    setState(() => _overviewLoading = true);
    try {
      final overview = await app.desktopOverview(force: force);
      if (mounted) setState(() => _overview = overview);
    } on Object {
      // 取不到就保持未知：连线按中性画，界面提示状态可能不准，不弹错。
    } finally {
      if (mounted) setState(() => _overviewLoading = false);
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(message, translate: false),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // ------------------------------------------------------------- 账号操作

  Future<void> _addAccount() async {
    final app = AppStateScope.of(context);
    final result = await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const LoginPage()));
    if (!mounted) return;
    final reattached = await _reattach(app, result);
    if (!mounted) return;
    await _reloadAccounts();
    if (!mounted) return;
    await _refreshOverview(force: true);
    if (!mounted) return;
    if (reattached) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(const SnackBar(content: Text('账号已添加，当前账号未变')));
    }
  }

  Future<bool> _reattach(AppState app, Object? result) async {
    try {
      await app.reattachAfterAccountLogin();
    } catch (_) {}
    return result is Map && result['jwt'] is String;
  }

  Future<void> _openPairing(String? accountId) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => PairingPage(accountId: accountId)),
    );
    if (!mounted) return;
    await _reloadAccounts();
    if (!mounted) return;
    await _refreshOverview(force: true);
  }

  Future<void> _renameAccount(AppState app, StoredAccount account) async {
    final controller = TextEditingController(text: account.label);
    _dialogControllers.add(controller);
    final label = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('重命名账号'),
        content: TextField(
          key: const ValueKey('account-rename-input'),
          controller: controller,
          autofocus: true,
          maxLength: 20,
          decoration: InputDecoration(hintText: tr('如「公司订阅」「个人号」（仅本机保存）')),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            key: const ValueKey('account-rename-ok'),
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (label == null) return;
    try {
      await app.accountStore.renameAccount(account.id, label);
    } catch (_) {}
    if (!mounted) return;
    await _reloadAccounts();
    if (!mounted) return;
    app.refreshActiveAccountLabel(force: true);
    app.marketing?.invalidateAccountLabel(account.id);
  }

  Future<void> _removeAccount(StoredAccount account, AppState app) async {
    final boundComputers = app.profiles
        .where((p) => p is AccountV2Profile && p.accountId == account.id)
        .length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('删除账号 ${account.shortLabel}？', translate: false),
        content: Text(
          boundComputers > 0
              ? '该账号名下有 $boundComputers 台电脑档案。删除后这些电脑将无法'
                    '连接（档案保留，重新登录该账号即可恢复）。'
              : '删除后需要重新登录才能连接该账号的电脑。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            key: const ValueKey('account-remove-ok'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await app.removeAccount(account.id);
    } catch (e) {
      debugPrint('[app] removeAccount failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('删除账号失败，请重试'),
            duration: Duration(seconds: 3),
          ),
        );
      }
    }
    if (!mounted) return;
    await _reloadAccounts();
    if (!mounted) return;
    await _refreshOverview(force: true);
  }

  Future<void> _showAccountSheet(WiringAccountNode node) async {
    final account = node.account;
    if (account == null) return;
    final app = AppStateScope.of(context);
    final isCurrent = node.isCurrent;
    final id = account.id;
    final switchTarget = pickBestComputerForAccount(
      accountId: id,
      profiles: app.profiles,
      phaseOf: app.statusOf,
      overview: _overview,
    );
    final action = await showModalBottomSheet<String>(
      context: context,
      constraints: const BoxConstraints(maxWidth: 448),
      builder: (sheetContext) => _Sheet(
        title: Text(wiringAccountName(account), translate: false),
        actions: [
          if (!isCurrent)
            _SheetAction(
              key: ValueKey('account-use-$id'),
              icon: Icons.push_pin_outlined,
              label: tr('设为当前'),
              value: 'use',
              emphasized: true,
            ),
          _SheetAction(
            key: ValueKey('account-devices-$id'),
            icon: Icons.devices_outlined,
            label: tr('查看该账号在线设备'),
            value: 'devices',
          ),
          _SheetAction(
            key: ValueKey('account-connect-$id'),
            icon: Icons.qr_code_scanner,
            label: tr('扫码 / 链接添加电脑'),
            value: 'add',
          ),
          _SheetAction(
            icon: Icons.edit_outlined,
            label: tr('重命名账号'),
            value: 'rename',
          ),
          _SheetAction(
            icon: Icons.delete_outline,
            label: tr('删除账号'),
            value: 'remove',
            destructive: true,
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'use':
        await app.accountStore.setLastUsed(id);
        if (switchTarget != null) {
          try {
            await app.activate(switchTarget);
          } catch (_) {}
        } else if (mounted) {
          _showSnack(tr('已切换当前账号（该账号下暂无电脑）'));
        }
        if (!mounted) return;
        await _reloadAccounts();
        await _refreshOverview(force: true);
      case 'devices':
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => DeviceListPage(accountId: id),
          ),
        );
        if (!mounted) return;
        await _reloadAccounts();
        await _refreshOverview(force: true);
      case 'add':
        await _openPairing(id);
      case 'rename':
        await _renameAccount(app, account);
      case 'remove':
        await _removeAccount(account, app);
    }
  }

  // ------------------------------------------------------------- 电脑操作

  Future<void> _onTapComputer(AppState app, WiringComputerNode node) async {
    if (node.isDiscovered) {
      await _connectDiscovered(app, node.discovered!);
      return;
    }
    final profile = node.profile!;
    final isPrimary = app.activeProfile?.deviceSid == profile.deviceSid;
    if (wireNeedsAction(node.state) || node.state == WireState.invalid) {
      await _showComputerSheet(node);
      return;
    }
    if (!isPrimary && node.state == WireState.connected) {
      // 后台保活/汇总在线：直接点击秒切为当前主控电脑，消除候选 07 死路。
      await _activateComputer(app, profile, feedback: false);
      return;
    }
    if (!isPrimary) {
      await _activateComputer(
        app,
        profile,
        feedback: true,
        feedbackPrefix: tr('正在连接「'),
      );
      return;
    }
    if (node.state != WireState.connected) {
      await _reconnectActiveComputer(app, profile);
      return;
    }
    await _showComputerSheet(node);
  }

  Future<void> _activateComputer(
    AppState app,
    DeviceProfile profile, {
    required bool feedback,
    String? feedbackPrefix,
  }) async {
    final sid = profile.deviceSid;
    setState(() => _connectingSids.add(sid));
    if (feedback) {
      _showSnack('${feedbackPrefix ?? tr('正在连接「')}${profile.label}${tr('」…')}');
    }
    try {
      await app.activate(profile);
    } catch (_) {}
    if (!mounted) return;
    await _reloadAccounts();
    if (!mounted) return;
    await _refreshOverview(force: true);
    if (mounted) {
      setState(() => _connectingSids.remove(sid));
    }
  }

  Future<void> _reconnectActiveComputer(
    AppState app,
    DeviceProfile profile,
  ) async {
    final sid = profile.deviceSid;
    setState(() => _connectingSids.add(sid));
    _showSnack('${tr('正在重新连接「')}${profile.label}${tr('」…')}');
    try {
      await app.activate(profile);
    } catch (_) {}
    try {
      await app.recheckDesktopTarget();
    } catch (_) {}
    if (!mounted) return;
    await _refreshOverview(force: true);
    if (mounted) {
      setState(() => _connectingSids.remove(sid));
    }
  }

  Future<void> _connectDiscovered(
    AppState app,
    DiscoveredDesktop discovered,
  ) async {
    final sid = discovered.deviceSid;
    setState(() => _connectingSids.add(sid));
    _showSnack('${tr('正在连接「')}${discovered.displayName}${tr('」…')}');
    final params = CompanionV2Params(
      deviceSid: sid,
      deviceMid: discovered.deviceMid.trim().isEmpty
          ? null
          : discovered.deviceMid.trim(),
      deviceName: discovered.deviceName,
    );
    var rebindDone = false;
    try {
      try {
        await app.addV2Profile(
          params,
          label: discovered.displayName,
          accountId: discovered.accountId,
        );
        rebindDone = true;
      } on AccountRebindRequired catch (e) {
        if (!mounted) return;
        final from = _accountDisplayName(e.fromAccountId);
        final to = _accountDisplayName(e.toAccountId);
        final ok = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('改绑这台电脑的账号？'),
            content: Text(
              tr('该电脑当前绑定「') +
                  from +
                  tr('」，将改为「') +
                  to +
                  tr('」。改绑后旧账号在此电脑上的连接会失效，需要用旧账号时可再改绑回来。'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('取消'),
              ),
              TextButton(
                key: const ValueKey('account-rebind-ok'),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('改绑'),
              ),
            ],
          ),
        );
        if (ok == true) {
          await app.addV2Profile(
            params,
            label: discovered.displayName,
            accountId: discovered.accountId,
            forceRebind: true,
          );
          rebindDone = true;
        }
      }
      if (rebindDone && mounted) {
        _stableComputerKeys = const [];
        await _reloadAccounts();
        if (!mounted) return;
        await _refreshOverview(force: true);
      }
    } on Object catch (e) {
      if (mounted) _showSnack('${tr('连接失败：')}$e');
    } finally {
      if (mounted) {
        setState(() => _connectingSids.remove(sid));
      }
    }
  }

  Future<void> _showComputerSheet(WiringComputerNode node) async {
    final profile = node.profile;
    if (profile == null) return;
    final app = AppStateScope.of(context);
    final state = node.state;
    final location = node.location;
    final isActive = node.isActive;
    final isPrimary = app.activeProfile?.deviceSid == profile.deviceSid;
    final needsAction = wireNeedsAction(state);
    final showConnect =
        !needsAction &&
        state != WireState.invalid &&
        state != WireState.kicked &&
        (!isPrimary ||
            (state != WireState.connected &&
                state != WireState.connecting &&
                state != WireState.waiting));
    final connectLabel = isPrimary
        ? tr('重新连接这台电脑')
        : (state == WireState.connected ? tr('切换到这台电脑') : tr('连接这台电脑'));
    final action = await showModalBottomSheet<String>(
      context: context,
      constraints: const BoxConstraints(maxWidth: 448),
      builder: (sheetContext) => _Sheet(
        title: Text(profile.label, translate: false),
        subtitle: Text(
          state == WireState.connected && isPrimary
              ? tr('当前已在线')
              : (state == WireState.connected && isActive
                    ? tr('首页实时汇总中')
                    : wireStatusText(
                        state,
                        movedAccountLabel: location?.accountLabel,
                        isActive: isActive,
                      )),
          translate: false,
        ),
        actions: [
          if (needsAction && state != WireState.ambiguous)
            _SheetAction(
              key: const ValueKey('computer-reconnect'),
              icon: Icons.swap_horiz,
              label: state == WireState.moved
                  ? '${tr('改绑到「')}${location?.accountLabel ?? ''}${tr('」并连接')}'
                  : tr('接上新身份并连接'),
              value: 'rebind',
              emphasized: true,
            ),
          if (state == WireState.ambiguous)
            _SheetAction(
              key: const ValueKey('computer-reconnect'),
              icon: Icons.devices_other_outlined,
              label: tr('选择连接'),
              value: 'choose',
              emphasized: true,
            ),
          if (showConnect)
            _SheetAction(
              key: const ValueKey('computer-connect'),
              icon: Icons.cable,
              label: connectLabel,
              value: 'connect',
              emphasized: true,
            ),
          if (state == WireState.waiting)
            _SheetAction(
              icon: Icons.refresh,
              label: tr('重新检查电脑状态'),
              value: 'recheck',
            ),
          _SheetAction(
            icon: Icons.edit_outlined,
            label: tr('重命名'),
            value: 'rename',
          ),
          _SheetAction(
            icon: Icons.delete_outline,
            label: tr('移除电脑'),
            value: 'remove',
            destructive: true,
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'rebind':
        if (profile is AccountV2Profile && location != null) {
          await app.reconnectComputerToTarget(profile, location);
        }
        if (!mounted) return;
        _stableComputerKeys = const [];
        await _reloadAccounts();
        if (!mounted) return;
        await _refreshOverview(force: true);
      case 'choose':
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => DeviceListPage(accountId: location?.accountId),
          ),
        );
        if (!mounted) return;
        await _reloadAccounts();
        if (!mounted) return;
        await _refreshOverview(force: true);
      case 'connect':
        if (isActive) {
          await _reconnectActiveComputer(app, profile);
        } else {
          await _activateComputer(
            app,
            profile,
            feedback: state != WireState.connected,
            feedbackPrefix: tr('正在连接「'),
          );
        }
      case 'recheck':
        await app.recheckDesktopTarget();
        if (mounted) await _refreshOverview(force: true);
      case 'rename':
        final changed = await renameComputerWithDialog(context, app, profile);
        if (changed && mounted) setState(() {});
      case 'remove':
        final changed = await removeComputerWithConfirm(context, app, profile);
        if (changed && mounted) {
          _stableComputerKeys = const [];
          await _reloadAccounts();
          if (!mounted) return;
          await _refreshOverview(force: true);
        }
    }
  }

  // --------------------------------------------------------------- 构建

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final colors = context.colors;
    final graph = buildWiringGraph(
      accounts: _accounts,
      currentAccountId: _activeAccountId(app),
      profiles: app.profiles,
      activeComputerSids: app.homeLiveActiveComputerSids,
      phaseOf: app.statusOf,
      colors: colors,
      overview: _overview,
      stableAccountKeys: _stableAccountKeys,
      stableComputerKeys: _stableComputerKeys,
      connectingSids: _connectingSids,
    );
    // 同步稳定键序：切当前状态时键值集合不变、位置纹丝不动。
    _stableAccountKeys = [for (final a in graph.accounts) a.key];
    _stableComputerKeys = [for (final c in graph.computers) c.key];

    final hasDiagram = graph.accounts.isNotEmpty || graph.computers.isNotEmpty;
    return LayoutBuilder(
      builder: (context, constraints) {
        final metrics = wiringMetricsFor(constraints.maxWidth);
        return Column(
          key: const ValueKey('account-wiring'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (hasDiagram) _header(context, metrics),
            if (!hasDiagram)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  '还没有账号。添加账号后，这里会显示每个账号连着哪些电脑。',
                  style: TextStyle(
                    fontSize: AppType.uiCaption,
                    color: colors.foregroundSubtle,
                  ),
                ),
              )
            else
              _diagram(context, app, graph, metrics),
            const SizedBox(height: 12),
            _actionButtons(context, constraints.maxWidth, _activeAccountId(app)),
            if (graph.computers.length >= 2 || app.profiles.length >= 2) ...[
              const SizedBox(height: 12),
              _homeMultiHint(context, app),
            ],
            if (hasDiagram) ...[
              const SizedBox(height: 8),
              SizedBox(
                height: 48,
                child: TextButton.icon(
                  key: const ValueKey('wiring-legend-toggle'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: EdgeInsets.zero,
                  ),
                  onPressed: () =>
                      setState(() => _legendExpanded = !_legendExpanded),
                  icon: Icon(
                    _legendExpanded ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                  ),
                  label: Text(_legendExpanded ? '收起连线说明' : '连线说明'),
                ),
              ),
            ],
            if (hasDiagram && _legendExpanded) const _WiringLegend(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                '点账号管理账号，点电脑切换或连接。',
                style: TextStyle(
                  fontSize: AppType.uiCaption,
                  color: colors.foregroundSubtle,
                  height: 1.6,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _actionButtons(
    BuildContext context,
    double maxWidth,
    String? activeAccountId,
  ) {
    final addAccount = OutlinedButton.icon(
      key: const ValueKey('account-add'),
      style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
      onPressed: _addAccount,
      icon: const Icon(Icons.add, size: 18),
      label: const Text(
        '添加账号（官方登录）',
        maxLines: 2,
        textAlign: TextAlign.center,
      ),
    );
    final scanAdd = OutlinedButton.icon(
      key: const ValueKey('wiring-scan-add-computer'),
      style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
      onPressed: () => _openPairing(activeAccountId),
      icon: const Icon(Icons.qr_code_scanner, size: 18),
      label: const Text(
        '扫码添加电脑',
        maxLines: 2,
        textAlign: TextAlign.center,
      ),
    );
    if (maxWidth >= 520) {
      return Row(
        children: [
          Expanded(child: addAccount),
          const SizedBox(width: 10),
          Expanded(child: scanAdd),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        addAccount,
        const SizedBox(height: 8),
        scanAdd,
      ],
    );
  }

  Widget _homeMultiHint(BuildContext context, AppState app) {
    final colors = context.colors;
    return ListenableBuilder(
      listenable: app.uiPrefs,
      builder: (context, _) {
        final showOther = app.uiPrefs.showOtherComputers;
        final currentName =
            app.activeProfile?.label.trim().isNotEmpty == true
            ? app.activeProfile!.label.trim()
            : tr('当前电脑');
        final text = showOther
            ? tr('当前首页实时汇总本账号下在线电脑（含「') +
                  currentName +
                  tr('」，最多 3 台），离线电脑仅在已缓存时展示（点击调整）')
            : tr('当前首页仅展示「') +
                  currentName +
                  tr('」任务；如需同时查看其他电脑任务，可前往开启「首页显示其他电脑任务」');
        return Material(
          color: colors.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.sm),
            side: BorderSide(color: colors.borderFaint),
          ),
          child: InkWell(
            key: const ValueKey('wiring-home-multi-hint'),
            borderRadius: BorderRadius.circular(AppRadius.sm),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const SettingsConversationPage(),
              ),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.devices_other_outlined,
                      size: 18,
                      color: colors.foregroundSubtle,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        text,
                        translate: false,
                        style: TextStyle(
                          fontSize: AppType.uiSm,
                          color: colors.foregroundSubtle,
                          height: 1.4,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: colors.foregroundSubtlest,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _header(BuildContext context, WiringMetrics metrics) {
    final colors = context.colors;
    final incomplete = _overview != null && !_overview!.complete;
    return Row(
      children: [
        SizedBox(
          width: metrics.accountWidth + metrics.gutter,
          child: Text(
            '账号',
            style: TextStyle(
              fontSize: AppType.uiXs,
              fontWeight: FontWeight.w600,
              color: colors.foregroundSubtle,
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Text(
              '电脑',
              style: TextStyle(
                fontSize: AppType.uiXs,
                fontWeight: FontWeight.w600,
                color: colors.foregroundSubtle,
              ),
            ),
          ),
        ),
        if (incomplete)
          Flexible(
            child: Text(
              '部分账号的设备清单没取到，在线状态可能不准',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: AppType.uiXs, color: colors.warning),
            ),
          ),
        IconButton(
          key: const ValueKey('wiring-refresh'),
          tooltip: tr('刷新'),
          icon: _overviewLoading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.refresh, size: 20),
          onPressed: _overviewLoading
              ? null
              : () => _refreshOverview(force: true),
        ),
      ],
    );
  }

  Widget _diagram(
    BuildContext context,
    AppState app,
    WiringGraph graph,
    WiringMetrics metrics,
  ) {
    final totalHeight = graph.geometry.totalHeight;
    final left = <Widget>[
      for (var i = 0; i < graph.accounts.length; i++) ...[
        if (i > 0) const SizedBox(height: kWireCardGap),
        SizedBox(
          height: kWireAccountHeight,
          child: _AccountNode(
            key: ValueKey('account-${graph.accounts[i].accountId ?? 'unbound'}'),
            node: graph.accounts[i],
            onTap: graph.accounts[i].account == null
                ? null
                : () => _showAccountSheet(graph.accounts[i]),
          ),
        ),
      ],
    ];
    final right = graph.computers.isEmpty
        ? <Widget>[
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(
                '暂无已添加电脑',
                style: TextStyle(
                  fontSize: AppType.uiCaption,
                  color: context.colors.foregroundSubtle,
                ),
              ),
            ),
          ]
        : <Widget>[
            SizedBox(height: graph.geometry.computerTops.first),
            for (var j = 0; j < graph.computers.length; j++) ...[
              if (j > 0) const SizedBox(height: kWireCardGap),
              SizedBox(
                height: kWireRowHeight,
                child: graph.computers[j].isDiscovered
                    ? _DiscoveredComputerRow(
                        key: ValueKey('discovered-${graph.computers[j].deviceSid}'),
                        node: graph.computers[j],
                        onTap: () => _onTapComputer(app, graph.computers[j]),
                      )
                    : _ComputerRow(
                        key: ValueKey('computer-${graph.computers[j].deviceSid}'),
                        node: graph.computers[j],
                        isPrimary:
                            app.activeProfile?.deviceSid ==
                            graph.computers[j].deviceSid,
                        onTap: () => _onTapComputer(app, graph.computers[j]),
                        onMenu: () => _showComputerSheet(graph.computers[j]),
                      ),
              ),
            ],
          ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: metrics.accountWidth,
          height: totalHeight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: left,
          ),
        ),
        SizedBox(
          width: metrics.gutter,
          height: totalHeight,
          child: CustomPaint(
            painter: _WiresPainter(
              edges: graph.edges,
              background: context.colors.background,
            ),
          ),
        ),
        Expanded(
          child: SizedBox(
            height: totalHeight,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: right,
            ),
          ),
        ),
      ],
    );
  }
}

/// 底部操作弹层：标题（＋副行）＋若干动作行。
class _Sheet extends StatelessWidget {
  const _Sheet({required this.title, this.subtitle, required this.actions});

  final Widget title;
  final Widget? subtitle;
  final List<_SheetAction> actions;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DefaultTextStyle.merge(
                    style: TextStyle(
                      fontSize: AppType.uiLg,
                      fontWeight: FontWeight.w600,
                      color: context.colors.foreground,
                    ),
                    child: title,
                  ),
                  if (subtitle != null)
                    DefaultTextStyle.merge(
                      style: TextStyle(
                        fontSize: AppType.uiXs,
                        color: context.colors.foregroundSubtle,
                      ),
                      child: subtitle!,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            for (final a in actions) a,
          ],
        ),
      ),
    );
  }
}

class _SheetAction extends StatelessWidget {
  const _SheetAction({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.destructive = false,
    this.emphasized = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool destructive;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = destructive
        ? colors.destructive
        : (emphasized ? colors.brandAccentBright : colors.foreground);
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(
        label,
        style: TextStyle(
          color: color,
          fontWeight: emphasized ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
      onTap: () => Navigator.of(context).pop(value),
    );
  }
}

/// 左列账号块：头像字＋显示名＋一行身份＋多电脑计数；高度固定 80dp。
class _AccountNode extends StatelessWidget {
  const _AccountNode({
    super.key,
    required this.node,
    required this.onTap,
  });

  final WiringAccountNode node;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isCurrent = node.isCurrent;
    final name = node.title;
    return SizedBox(
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.only(right: 2),
        child: Material(
          color: isCurrent
              ? colors.brandAccent.withValues(alpha: AppAlpha.faint)
              : colors.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.sm),
            side: BorderSide(
              color: isCurrent ? colors.brandAccent : colors.borderFaint,
              width: isCurrent ? 1.8 : 1,
            ),
          ),
          child: InkWell(
            key: ValueKey('account-menu-${node.accountId ?? 'unbound'}'),
            onTap: onTap,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final arrow = !node.orphan && !isCurrent;
                  final hint = node.orphan
                      ? tr(node.hint)
                      : isCurrent
                      ? tr('当前账号')
                      : node.computerCount == 0
                      ? tr('暂无电脑')
                      : tr('设为当前');
                  final tone = node.orphan
                      ? _ChipTone.warning
                      : (isCurrent ? _ChipTone.accent : _ChipTone.hint);
                  final regular =
                      constraints.hasBoundedWidth &&
                      naturalLineWidth(
                                context,
                                arrow ? '$hint ›' : hint,
                                const TextStyle(fontSize: AppType.uiXs),
                              ) +
                              (isCurrent ? 12 : 0) <=
                          constraints.maxWidth;
                  final title = Text(
                    name,
                    translate: false,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppType.uiBase,
                      fontWeight: FontWeight.w600,
                      color: colors.foreground,
                    ),
                  );
                  return FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: regular
                          ? BoxConstraints(maxWidth: constraints.maxWidth)
                          : const BoxConstraints(),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _Avatar(name: name, isCurrent: isCurrent),
                              const SizedBox(width: 5),
                              if (regular) Flexible(child: title) else title,
                            ],
                          ),
                          const SizedBox(height: 3),
                          _IdentityLine(
                            text: hint,
                            hintArrow: arrow,
                            tone: tone,
                          ),
                          if (node.computerCount > 1) ...[
                            const SizedBox(height: 2),
                            Text(
                              '${node.computerCount} ${tr('台电脑')}',
                              translate: false,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: AppType.uiXs,
                                color: isCurrent
                                    ? colors.brandAccentBright
                                    : colors.foregroundSubtlest,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.name, required this.isCurrent});
  final String name;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final initial = name.trim().isEmpty
        ? '?'
        : name.trim().characters.first.toUpperCase();
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: isCurrent
            ? colors.brandAccent.withValues(alpha: AppAlpha.light)
            : colors.sidebar,
        shape: BoxShape.circle,
      ),
      child: Text(
        initial,
        translate: false,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: isCurrent ? colors.brandAccentBright : colors.foregroundSubtle,
        ),
      ),
    );
  }
}

enum _ChipTone { accent, hint, warning }

class _IdentityLine extends StatelessWidget {
  const _IdentityLine({
    required this.text,
    required this.tone,
    required this.hintArrow,
  });

  final String text;
  final _ChipTone tone;
  final bool hintArrow;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fg = switch (tone) {
      _ChipTone.accent => colors.brandAccentBright,
      _ChipTone.hint => colors.foregroundSubtle,
      _ChipTone.warning => colors.warning,
    };
    final label = Text(
      hintArrow ? '$text ›' : text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: AppType.uiXs, color: fg),
    );
    if (tone != _ChipTone.accent) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: label,
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: colors.brandAccent.withValues(alpha: AppAlpha.faint),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: label,
    );
  }
}

/// 右列已配对电脑卡：状态点＋电脑名＋（当前）＋状态文案＋右侧 ⋮ 按钮。
/// 整卡可一键切换/连接/重连/处理；⋮ 或长按打开完整操作底栏。
class _ComputerRow extends StatelessWidget {
  const _ComputerRow({
    super.key,
    required this.node,
    this.isPrimary = true,
    required this.onTap,
    required this.onMenu,
  });

  final WiringComputerNode node;
  final bool isPrimary;
  final VoidCallback onTap;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final state = node.state;
    final isActive = node.isActive;
    final tone = wireToneOf(state);
    final statusText = wireStatusText(
      state,
      movedAccountLabel: node.location?.accountLabel,
      isActive: isActive,
    );
    final liveSecondary = !isPrimary && isActive;
    final statusColor = switch (tone) {
      WireTone.warning => colors.warning,
      WireTone.danger => colors.destructive,
      WireTone.active => (isPrimary && isActive)
          ? colors.brandAccentBright
          : colors.foregroundSubtle,
      WireTone.neutral => colors.foregroundSubtle,
    };
    final dot = Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        color: wireDotColor(state, colors, isActive: isActive),
        shape: BoxShape.circle,
      ),
    );
    final name = Text(
      node.label,
      translate: false,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: AppType.uiBase,
        fontWeight: isActive
            ? (isPrimary ? FontWeight.w600 : FontWeight.w500)
            : FontWeight.w400,
        color: colors.foreground,
      ),
    );
    final current = isPrimary
        ? Text(
            '当前',
            style: TextStyle(
              fontSize: AppType.uiXs,
              fontWeight: FontWeight.w600,
              color: colors.brandAccentBright,
            ),
          )
        : (liveSecondary
              ? Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: colors.brandAccent.withValues(alpha: AppAlpha.faint),
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Text(
                    '汇总中',
                    style: TextStyle(
                      fontSize: AppType.uiXs,
                      fontWeight: FontWeight.w500,
                      color: colors.brandAccentBright,
                    ),
                  ),
                )
              : null);
    final status = Text(
      statusText,
      key: ValueKey('computer-status-${node.deviceSid}'),
      translate: false,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: AppType.uiSm, color: statusColor, height: 1.25),
    );
    return Material(
      color: isPrimary
          ? colors.brandAccent.withValues(alpha: AppAlpha.faint)
          : (liveSecondary
                ? colors.card
                : (tone == WireTone.warning
                      ? colors.warning.withValues(alpha: AppAlpha.faint)
                      : colors.card)),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.sm),
        side: BorderSide(
          color: isPrimary
              ? colors.brandAccent
              : (liveSecondary
                    ? colors.brandAccent.withValues(alpha: AppAlpha.strong)
                    : (tone == WireTone.warning
                          ? colors.warning.withValues(alpha: AppAlpha.mid)
                          : colors.borderFaint)),
          width: isPrimary ? 1.8 : (liveSecondary ? 1.2 : 1),
        ),
      ),
      child: InkWell(
        onTap: onTap,
        onLongPress: onMenu,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: Padding(
          padding: const EdgeInsets.only(left: 8, top: 2, bottom: 2),
          child: Row(
            children: [
              dot,
              const SizedBox(width: 6),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) => FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: constraints.maxWidth),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          name,
                          const SizedBox(height: 2),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (current != null) ...[
                                Padding(
                                  padding: const EdgeInsets.only(top: 1),
                                  child: current,
                                ),
                                const SizedBox(width: 4),
                              ],
                              Flexible(child: status),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                key: ValueKey('computer-menu-${node.deviceSid}'),
                tooltip: tr('更多操作'),
                icon: Icon(
                  Icons.more_vert,
                  size: 18,
                  color: colors.foregroundSubtle,
                ),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: onMenu,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 右列云端在线新发现电脑卡：虚线边框＋淡底＋「在线 · 点按连接」，点按直接加入并连接。
class _DiscoveredComputerRow extends StatelessWidget {
  const _DiscoveredComputerRow({
    super.key,
    required this.node,
    required this.onTap,
  });

  final WiringComputerNode node;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final dot = Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        color: wireDotColor(node.state, colors),
        shape: BoxShape.circle,
      ),
    );
    return CustomPaint(
      painter: _DashedCardPainter(
        color: colors.borderHover,
        radius: AppRadius.sm,
      ),
      child: Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
            child: Row(
              children: [
                dot,
                const SizedBox(width: 8),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) => FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: constraints.maxWidth),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              node.label,
                              translate: false,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: AppType.uiBase,
                                fontWeight: FontWeight.w500,
                                color: colors.foreground,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              wireStatusText(node.state),
                              key: ValueKey('computer-status-${node.deviceSid}'),
                              translate: false,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: AppType.uiSm,
                                color: colors.foregroundSubtle,
                                height: 1.25,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.add_link,
                  size: 18,
                  color: colors.foregroundSubtle,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedCardPainter extends CustomPainter {
  const _DashedCardPainter({required this.color, required this.radius});
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    const dash = 5.0, gap = 3.5;
    for (final metric in path.computeMetrics()) {
      var start = 0.0;
      while (start < metric.length) {
        final end = math.min(start + dash, metric.length);
        canvas.drawPath(metric.extractPath(start, end), paint);
        start = end + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedCardPainter old) =>
      old.color != color || old.radius != radius;
}

/// 连线图例：严格与 _WiresPainter 2×2 双轴线样／端点色／引导箭头同源绘制。
class _WiringLegend extends StatelessWidget {
  const _WiringLegend();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final currentOnline = wireStyleOf(WireState.connected, colors, isActive: true);
    final currentOffline = wireStyleOf(WireState.offline, colors, isActive: true);
    final otherOnline = wireStyleOf(WireState.connected, colors, isActive: false);
    final otherOffline = wireStyleOf(WireState.offline, colors, isActive: false);
    final moved = movedGuidanceWireStyle(colors);
    final entries = <(WireStyle, Color, String, bool)>[
      (currentOnline, currentOnline.color, tr('当前已连通'), false),
      (currentOffline, currentOffline.color, tr('当前未连通'), false),
      (otherOnline, otherOnline.color, tr('非当前已连通'), false),
      (otherOffline, otherOffline.color, tr('非当前未连通'), false),
      (moved, moved.color, tr('换账号（点按改绑）'), true),
    ];
    return Column(
      key: const ValueKey('wiring-legend'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '连线状态',
          style: TextStyle(
            fontSize: AppType.uiXs,
            fontWeight: FontWeight.w600,
            color: colors.foregroundSubtle,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 16,
          runSpacing: 8,
          children: [
            for (final (style, dot, label, arrow) in entries)
              _LegendItem(style: style, dot: dot, label: label, arrow: arrow),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.style,
    required this.dot,
    required this.label,
    required this.arrow,
  });

  final WireStyle style;
  final Color dot;
  final String label;
  final bool arrow;

  @override
  Widget build(BuildContext context) {
    final background = context.colors.background;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 220),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 36,
            height: 10,
            child: CustomPaint(
              painter: _WireSamplePainter(
                style,
                dot,
                background: background,
                arrow: arrow,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppType.uiXs,
                color: context.colors.foregroundSubtle,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WireSamplePainter extends CustomPainter {
  const _WireSamplePainter(
    this.style,
    this.dot, {
    required this.background,
    this.arrow = false,
  });

  final WireStyle style;
  final Color dot;
  final Color background;
  final bool arrow;

  Color _ink(Color color) =>
      color.a < 1 ? Color.alphaBlend(color, background) : color;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = _ink(style.color);
    final paint = Paint()
      ..color = ink
      ..strokeWidth = style.width
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final y = size.height / 2;
    final lineEnd = arrow ? size.width - 10 : size.width - 9;
    if (!style.dashed) {
      canvas.drawLine(Offset(0, y), Offset(lineEnd, y), paint);
    } else {
      var x = 0.0;
      while (x < lineEnd) {
        final end = math.min(x + 4.0, lineEnd);
        canvas.drawLine(Offset(x, y), Offset(end, y), paint);
        x = end + 3.0;
      }
    }
    if (arrow) {
      final path = Path()
        ..moveTo(size.width - 8.5, y - 4.0)
        ..lineTo(size.width - 1.5, y)
        ..lineTo(size.width - 8.5, y + 4.0)
        ..close();
      canvas.drawPath(path, Paint()..color = ink);
    } else {
      canvas.drawCircle(
        Offset(size.width - 4, y),
        style.width >= 2 ? 3.5 : 3.0,
        Paint()..color = _ink(dot),
      );
    }
  }

  @override
  bool shouldRepaint(_WireSamplePainter old) =>
      old.style != style ||
      old.dot != dot ||
      old.background != background ||
      old.arrow != arrow;
}

/// 独立双列连线绘制器：按强弱升序绘制（弱线先画，高亮激活蓝线压顶）；
/// 支持跨行连接、多线出口错开以及换号琥珀引导箭头。
class _WiresPainter extends CustomPainter {
  const _WiresPainter({required this.edges, required this.background});

  final List<WiringEdge> edges;
  final Color background;

  Color _ink(Color color) =>
      color.a < 1 ? Color.alphaBlend(color, background) : color;

  @override
  void paint(Canvas canvas, Size size) {
    if (edges.isEmpty) return;
    final countByAccount = <int, int>{};
    for (final edge in edges) {
      countByAccount[edge.accountIndex] =
          (countByAccount[edge.accountIndex] ?? 0) + 1;
    }
    final sorted = List<WiringEdge>.of(edges)
      ..sort((a, b) => a.style.strength.compareTo(b.style.strength));
    for (final edge in sorted) {
      final ink = _ink(edge.style.color);
      final isGuidance = edge.kind == WiringEdgeKind.movedGuidance;
      final endX = isGuidance ? size.width - 7.0 : size.width - 3.0;
      final path = Path()..moveTo(0, edge.startY);
      if ((edge.endY - edge.startY).abs() < 0.5) {
        path.lineTo(endX, edge.endY);
      } else {
        path.cubicTo(
          size.width * 0.42,
          edge.startY,
          size.width * 0.58,
          edge.endY,
          endX,
          edge.endY,
        );
      }
      _stroke(canvas, edge.style, ink, path);
      final denseStart = (countByAccount[edge.accountIndex] ?? 1) >= 6;
      canvas.drawCircle(
        Offset(0, edge.startY),
        denseStart ? 2.0 : (isGuidance ? 2.5 : 3.2),
        Paint()..color = ink,
      );
      if (isGuidance) {
        final arrow = Path()
          ..moveTo(size.width - 8.5, edge.endY - 4.0)
          ..lineTo(size.width - 1.5, edge.endY)
          ..lineTo(size.width - 8.5, edge.endY + 4.0)
          ..close();
        canvas.drawPath(arrow, Paint()..color = ink);
      } else {
        canvas.drawCircle(
          Offset(endX, edge.endY),
          3.0,
          Paint()..color = ink,
        );
      }
    }
  }

  void _stroke(Canvas canvas, WireStyle style, Color ink, Path path) {
    final paint = Paint()
      ..color = ink
      ..strokeWidth = style.width
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (!style.dashed) {
      canvas.drawPath(path, paint);
      return;
    }
    const dash = 4.0, gap = 3.0;
    for (final metric in path.computeMetrics()) {
      var start = 0.0;
      while (start < metric.length) {
        final end = math.min(start + dash, metric.length);
        canvas.drawPath(metric.extractPath(start, end), paint);
        start = end + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_WiresPainter old) =>
      !listEquals(old.edges, edges) || old.background != background;
}
