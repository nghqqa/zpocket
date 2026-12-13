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

  /// 「正在连接…」发出后的上线观察窗：真实的激活/改指对「电脑没开」从不
  /// 抛错（建栈后异步 start），只有这一句乐观提示——窗口内没等到在线就补
  /// 一条失败提示。随页面销毁取消，不能在退出后 setState。
  Timer? _switchWatch;
  static const _switchWatchWindow = Duration(seconds: 12);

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
    _switchWatch?.cancel();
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

  /// 刷新各账号设备清单。返回本次是否真的拿到了概览——取不到/页面已退出
  /// 时返回 false：调用方不能拿上一次的旧概览当结论（「设为当前」会按过期
  /// 目标改绑档案，随后一直等桌面）。`force: true` 时 `desktopOverview`
  /// 可能复用一个切换前刚发起的在途请求——几秒前的概览也是概览，只要它
  /// 是完整的就能用（完整性由调用方另行核对）。
  Future<bool> _refreshOverview({bool force = false}) async {
    final app = AppStateScope.of(context);
    setState(() => _overviewLoading = true);
    try {
      final overview = await app.desktopOverview(force: force);
      if (!mounted) return false;
      setState(() => _overview = overview);
      return true;
    } on Object {
      // 取不到就保持未知：连线按中性画，界面提示状态可能不准，不弹错。
      return false;
    } finally {
      if (mounted) setState(() => _overviewLoading = false);
    }
  }

  /// 提示条内容：不带图标时就是一行文字（与此前逐像素一致）；带图标时
  /// 图标在左、文字占满余宽。
  Widget _snackContent(String message, {IconData? icon}) => icon == null
      ? Text(message, translate: false)
      : Row(
          children: [
            Icon(
              icon,
              size: 18,
              color: Theme.of(context).colorScheme.onInverseSurface,
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(message, translate: false)),
          ],
        );

  void _showSnack(
    String message, {
    IconData? icon,
    Duration duration = const Duration(seconds: 2),
  }) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: _snackContent(message, icon: icon),
        duration: duration,
      ),
    );
  }

  /// 接不上时的提示。这条路径此前「点了没反应」，一掠而过的例行字条会让人
  /// 再以为没点上：带错误图标、停 4 秒、可直接重试。
  /// [message] 是「还没开始就没成」的另一档说法（清单没取到等）。
  /// persist 必须显式关：本 SDK 的 SnackBar 带 action 时默认不过期。
  void _showSwitchFailure(AppState app, String id, {String? message}) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 4),
        persist: false,
        content: _snackContent(
          message ?? tr('切换当前账号失败，请重试'),
          icon: Icons.error_outline,
        ),
        action: SnackBarAction(
          label: tr('重试'),
          onPressed: () => unawaited(_runSwitch(app, id)),
        ),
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
    // 「设为当前」会顺带接哪台电脑，写在按钮上——弹层背后那张「暂无电脑」的
    // 账号卡会把人往「只是换个当前账号」上引，而它其实会把换号的那台电脑
    // 改绑过来。按打开弹层时的下落判断；点下去时会再强制刷新一次。
    final usePlan = isCurrent
        ? null
        : planAccountSwitch(
            accountId: id,
            profiles: app.profiles,
            phaseOf: app.statusOf,
            overview: _overview,
            activeSid: app.activeProfile?.deviceSid,
          );
    final useTarget = switch (usePlan?.kind) {
      WiringSwitchKind.retarget => usePlan?.profile?.label,
      WiringSwitchKind.discover => usePlan?.discovered?.displayName,
      _ => null,
    };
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
              label: useTarget == null
                  ? tr('设为当前')
                  : '${tr('设为当前并连接「')}$useTarget${tr('」')}',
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
        await _runSwitch(app, id);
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

  /// 「设为当前」全流程：切账号＋接电脑，再重读账号与设备清单（失败提示的
  /// 「重试」也走这里）。
  Future<void> _runSwitch(AppState app, String id) async {
    // 失败提示条挂在根级 ScaffoldMessenger 上，页面退出后 4 秒内「重试」
    // 仍可点——回到已销毁的 State 上必须什么都不做。
    if (!mounted) return;
    _switchWatch?.cancel();
    await _switchCurrentAccount(app, id);
    if (!mounted) return;
    await _reloadAccounts();
    if (!mounted) return;
    await _refreshOverview(force: true);
  }

  /// 「设为当前」：切到该账号，并把它名下能用的电脑接上。接不上要说话——
  /// 此前激活/改指的异常被整段吞掉，点了没有任何反应。
  Future<void> _switchCurrentAccount(AppState app, String id) async {
    if (!mounted) return;
    // 下落以最新设备清单为准（缓存 20 秒）：电脑端换没换账号只有清单说了算。
    final refreshed = await _refreshOverview(force: true);
    if (!mounted) return;
    final overview = _overview;
    if (!refreshed ||
        overview == null ||
        overview.missingAccountIds.contains(id)) {
      // 目标账号的清单没取到（刷新失败，或这一个账号拉取出错）：看不到
      // 它名下的电脑不等于它名下没有电脑，落 `none` 会说「暂无电脑」；拿
      // 上一次的旧概览下结论，则会按过期目标改绑档案然后一直等桌面。都
      // 中止，不写任何指针。别的账号清单没取到不算——只影响那些账号的
      // 电脑，一个令牌过期的副账号不该挡住所有账号的切换。
      _showSwitchFailure(
        app,
        id,
        message: tr('设备清单没取到，未切换账号'),
      );
      return;
    }
    final plan = planAccountSwitch(
      accountId: id,
      profiles: app.profiles,
      phaseOf: app.statusOf,
      overview: overview,
      activeSid: app.activeProfile?.deviceSid,
    );
    switch (plan.kind) {
      case WiringSwitchKind.none:
        // 确实没有能接的电脑：不再单改当前账号指针——连线图的「当前账号」
        // 与「扫码添加电脑」的默认账号都跟活跃电脑走，只写指针会让提示说
        // 切了、界面纹丝不动（两套真值）。如实提示并引导，重试没有意义。
        _showSnack(
          _noComputerSwitchHint(app, id),
          // 十来个字，2 秒读不完。
          duration: const Duration(seconds: 3),
        );
      case WiringSwitchKind.choose:
        // 同机器码多个在线连接，中继替用户挑不了——与首页横幅同路：去设备列表选。
        if (!mounted) return;
        _showSnack(tr('这台电脑有多个在线连接'));
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => DeviceListPage(accountId: id),
          ),
        );
      case WiringSwitchKind.retarget:
      case WiringSwitchKind.activate:
        final sid = plan.profile?.deviceSid;
        // 改指成功后档案换成新 sid（旧卡消失）：改指前就把新旧两个 sid 都
        // 标上「连接中」，等待期里新卡也有即时态，而不是一段空白。
        final newSid = plan.kind == WiringSwitchKind.retarget
            ? plan.target?.deviceSid
            : null;
        final connecting = {?sid, ?newSid};
        if (connecting.isNotEmpty) {
          setState(() => _connectingSids.addAll(connecting));
        }
        var ok = false;
        try {
          if (plan.kind == WiringSwitchKind.retarget) {
            ok = await app.reconnectComputerToTarget(
              plan.profile!,
              plan.target!,
            );
          } else {
            await app.activate(plan.profile!);
            ok = true;
          }
        } on Object catch (e) {
          // 原始错误只进日志（类型不含设备标识）；给用户的是一句能照做的话。
          debugPrint('[wiring] switch account failed: ${e.runtimeType}');
        } finally {
          if (mounted && connecting.isNotEmpty) {
            setState(() => _connectingSids.removeAll(connecting));
          }
        }
        if (!mounted) return;
        if (ok) {
          _showSnack(
            // 电脑名不进提示：带上它 375 宽会掉一个孤字，而哪台在连、
            // 连线图上那张卡自己会说明。
            '${tr('已切换到「')}${_accountDisplayName(id)}${tr('」，正在连接…')}',
            icon: Icons.check_circle_outline,
          );
          final watchSid = newSid ?? sid;
          if (watchSid != null) _watchSwitchOnline(app, id, watchSid);
        } else {
          _showSwitchFailure(app, id);
        }
      case WiringSwitchKind.discover:
        await _connectDiscovered(app, plan.discovered!);
    }
  }

  /// `none` 档的如实说法，按名下电脑的实际去处分三种：
  /// - 只有凭据失效的档案（卡上写着「凭据失效，需重扫」）→ 重扫；
  /// - 能用的电脑都换到了别的账号下在线（电脑端换了号）→ 去电脑端切回。
  ///   电脑明明在，只是不在这个账号下，说「请先添加」会让人再去扫一台；
  /// - 其余 → 引导先添加一台。
  String _noComputerSwitchHint(AppState app, String id) {
    final owned = app.profiles
        .whereType<AccountV2Profile>()
        .where((p) => p.accountId == id)
        .toList();
    if (owned.isNotEmpty && owned.every((p) => p.invalid)) {
      return tr('该账号下的电脑凭据已失效，请重新扫码');
    }
    final signedInAs = _accountsNowHolding(owned, id);
    if (signedInAs != null) {
      return '${tr('电脑端已登录「')}'
          '${signedInAs.join(tr('」「'))}'
          '${tr('」')}${tr('，切回后再设为当前')}';
    }
    return tr('该账号下暂无可连接的电脑，请先添加');
  }

  /// 名下能用的电脑此刻全在别的账号下在线时，返回那些账号的显示名（按档案
  /// 顺序去重）。有一台不是这个去处、或清单里没写账号名，就不下这个结论
  /// （返回 null）——清单只认刚刷新过的那份。
  List<String>? _accountsNowHolding(List<AccountV2Profile> owned, String id) {
    final names = <String>[];
    for (final p in owned.where((p) => !p.invalid)) {
      final target = _overview?.bySid[p.deviceSid];
      final elsewhere = target != null &&
          target.kind == DesktopTargetKind.movedToAccount &&
          (target.accountId ?? '').isNotEmpty &&
          target.accountId != id;
      if (!elsewhere) return null;
      final label = target.accountLabel ?? '';
      if (label.isNotEmpty && !names.contains(label)) names.add(label);
    }
    return names.isEmpty ? null : names;
  }

  /// 「正在连接…」发出后盯一下 [sid] 有没有真的上线。真实激活/改指很少
  /// 抛错（建栈之后才异步开始连），窗口内没上线要有下文：
  /// - 已上线：什么都不说；
  /// - 等电脑上线：切换本身已成，电脑开机后自动连接——如实告知，重试
  ///   没有意义；
  /// - 其余（还在连／出错／被接管／凭据失效）：补一条失败提示，可原地重试。
  void _watchSwitchOnline(AppState app, String id, String sid) {
    _switchWatch?.cancel();
    _switchWatch = Timer(_switchWatchWindow, () {
      if (!mounted) return;
      DeviceProfile? profile;
      for (final p in app.profiles) {
        if (p.deviceSid == sid) {
          profile = p;
          break;
        }
      }
      // 档案已经不在（期间被删除或又被改指）：这次切换无从谈起，不再多说。
      if (profile == null) return;
      final phase = app.statusOf(profile);
      if (phase == LinkPhase.online) return;
      if (phase == LinkPhase.waitingDesktop) {
        _showSnack(
          tr('已切换当前账号，电脑上线后会自动连接'),
          icon: Icons.schedule,
          duration: const Duration(seconds: 3),
        );
        return;
      }
      _showSwitchFailure(app, id);
    });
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
      // 后台保活/汇总在线：直接点击秒切为当前主控电脑，消除切换死路。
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
    _switchWatch?.cancel();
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
    _switchWatch?.cancel();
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
    _switchWatch?.cancel();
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
        // 大字号／矮屏下五项动作可能超过弹层的高度上限——可滚动，不溢出。
        child: SingleChildScrollView(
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

/// 文本的实测宽度／是否放得下。样式合并与默认字号缩放同 material.Text
/// 一致——量出来的结论才等于实际渲染。
TextPainter _textPainter(
  BuildContext context,
  String text,
  TextStyle style,
  int maxLines,
) => TextPainter(
  text: TextSpan(text: text, style: DefaultTextStyle.of(context).style.merge(style)),
  textDirection: Directionality.of(context),
  textScaler: MediaQuery.textScalerOf(context),
  maxLines: maxLines,
);

bool _textFits(
  BuildContext context, {
  required String text,
  required TextStyle style,
  required int maxLines,
  required double maxWidth,
}) {
  final painter = _textPainter(context, text, style, maxLines)
    ..layout(maxWidth: math.max(0.0, maxWidth));
  final fits = !painter.didExceedMaxLines;
  painter.dispose();
  return fits;
}

double _textWidth(
  BuildContext context, {
  required String text,
  required TextStyle style,
}) {
  final painter = _textPainter(context, text, style, 1)..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// 电脑卡副行：「当前」标＋状态文案。两者同排放不下时**标让位**——整两行
/// 留给状态。此前英文下换号警示被截成「Current Desktop signed …」，换到哪个
/// 账号整段看不到。第一行仍全宽留给电脑名（标不上第一行）；
/// 让位时读屏仍念出「当前」。
class _StatusLine extends StatelessWidget {
  const _StatusLine({
    required this.tag,
    required this.tagLabel,
    required this.tagStyle,
    required this.allowYield,
    required this.text,
    required this.style,
    required this.deviceSid,
  });

  final Widget? tag;
  final String tagLabel;
  final TextStyle tagStyle;

  /// 只有「当前」标会让位；「汇总中」胶囊照旧。
  final bool allowYield;
  final String text;
  final TextStyle style;
  final String deviceSid;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final yields =
            allowYield &&
            tag != null &&
            !_textFits(
              context,
              text: text,
              style: style,
              maxLines: 2,
              maxWidth:
                  constraints.maxWidth -
                  _textWidth(context, text: tagLabel, style: tagStyle) -
                  4,
            );
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (tag != null && !yields) ...[
              Padding(padding: const EdgeInsets.only(top: 1), child: tag),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                text,
                key: ValueKey('computer-status-$deviceSid'),
                translate: false,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                semanticsLabel: yields ? '$tagLabel $text' : null,
                style: style,
              ),
            ),
          ],
        );
      },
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
      // 警示字落在淡底上（当前卡=品牌蓝淡底，其余=琥珀淡底）：用淡底专用档。
      WireTone.warning => colors.warningOnTint,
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
    final tagStyle = TextStyle(
      fontSize: AppType.uiXs,
      fontWeight: FontWeight.w600,
      color: colors.brandAccentBright,
    );
    final current = isPrimary
        ? Text('当前', style: tagStyle)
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
    final status = _StatusLine(
      tag: current,
      tagLabel: tr('当前'),
      tagStyle: tagStyle,
      allowYield: isPrimary,
      text: statusText,
      style: TextStyle(
        fontSize: AppType.uiSm,
        color: statusColor,
        height: 1.25,
      ),
      deviceSid: node.deviceSid,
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
                          status,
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
