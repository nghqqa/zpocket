// 账号↔电脑连线图的测试夹具（account-wiring-6）：真 AppState
// ＋内存安全存储，种子三个账号——主账号两台电脑（一台此刻连着、一台实际
// 在别的账号下在线）、工作账号一台电脑（可连接）、一个没有电脑的账号；
// 可选加一台「账号已删除」的旧电脑。概览、相位与建档可注入，改绑/连接计数。
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/state/account_store.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/desktop_target.dart';
import 'package:zpocket/state/device_stack_registry.dart'
    show AccountRebindRequired;
import 'package:zpocket/state/profile_store.dart';
import 'package:zpocket/state/ui_prefs.dart';
import 'package:zpocket/transport/connection_params.dart';
import 'package:zpocket/transport/z_transport.dart';
import 'package:zpocket/ui/settings_accounts_page.dart';

class WiringMemStorage extends FlutterSecureStorage {
  final Map<String, String> data = {};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => data[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      data.remove(key);
    } else {
      data[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => data.remove(key);
}

String wiringJwt(String sub) {
  String b64(Map m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${b64({'alg': 'none'})}.${b64({'sub': sub})}.${b64({'s': 1})}';
}

const movedTarget = DesktopTarget(
  kind: DesktopTargetKind.movedToAccount,
  accountId: 'acc-work',
  accountLabel: '公司号',
  deviceSid: 'sid-living-new',
  accountIds: ['acc-work'],
);

const reachableTarget = DesktopTarget(
  kind: DesktopTargetKind.onlineBound,
  accountId: 'acc-work',
  accountLabel: '公司号',
  deviceSid: 'sid-office',
  accountIds: ['acc-work'],
);

class WiringApp extends AppState {
  WiringApp._(WiringMemStorage mem)
    : super(
        store: ProfileStore(storage: mem),
        accountStore: AccountStore(storage: mem),
        uiPrefs: UiPrefs(storage: mem)..markMemoryReady(),
      );

  factory WiringApp() => WiringApp._(WiringMemStorage());

  final phases = <String, LinkPhase>{};
  DesktopOverview? overview;
  Future<DesktopOverview> Function(bool force)? overviewLoader;

  bool useDefaultOverview = true;
  int overviewCalls = 0;
  int forcedOverviewCalls = 0;
  int rechecks = 0;
  int reconnects = 0;
  (AccountV2Profile, DesktopTarget)? lastReconnect;
  int activates = 0;
  DeviceProfile? lastActivated;
  bool activateKeepsPhase = false;
  final addedProfiles = <({
    CompanionV2Params params,
    String? label,
    String? accountId,
    bool forceRebind,
  })>[];
  bool throwRebindOnAdd = false;

  /// 改指失败（registry 返回 false）／激活抛错——「设为当前」的失败提示用。
  bool failReconnect = false;
  Object? activateError;

  /// 改指在途闸门：挂住「改指已落到档案、连接还没回来」的等待期。
  Completer<void>? reconnectGate;

  @override
  List<DeviceProfile> profiles = const [];

  @override
  LinkPhase statusOf(DeviceProfile profile) =>
      phases[profile.deviceSid] ?? LinkPhase.offline;

  @override
  Future<DesktopOverview> desktopOverview({bool force = false}) async {
    overviewCalls++;
    if (force) forcedOverviewCalls++;
    if (overviewLoader != null) return overviewLoader!(force);
    if (!useDefaultOverview) return super.desktopOverview(force: force);
    return overview ??
        DesktopOverview(
          bySid: const {'sid-living': movedTarget, 'sid-office': reachableTarget},
          complete: true,
          at: DateTime(2026),
        );
  }

  @override
  Future<DesktopTarget?> recheckDesktopTarget() async {
    rechecks++;
    return null;
  }

  @override
  Future<bool> reconnectComputerToTarget(
    AccountV2Profile profile,
    DesktopTarget target,
  ) async {
    reconnects++;
    lastReconnect = (profile, target);
    if (failReconnect) return false;
    // 与真实注册表同口径：改指先落档案（旧 sid 换新 sid、活跃指针跟过去），
    // 再等连接回来——等待期界面上该是新卡而不是旧卡。
    final newSid = target.deviceSid;
    if (newSid != null && newSid.isNotEmpty) {
      final updated = profile.retarget(
        deviceSid: newSid,
        accountId: target.accountId,
        deviceName: target.deviceName,
      );
      profiles = [
        for (final p in profiles)
          if (p.deviceSid == profile.deviceSid) updated else p,
      ];
      activeProfile = updated;
      if (!activateKeepsPhase) phases[newSid] = LinkPhase.online;
      if (target.accountId != null) {
        await accountStore.setLastUsed(target.accountId!);
      }
      notifyListeners();
    }
    final gate = reconnectGate;
    if (gate != null) await gate.future;
    return true;
  }

  @override
  Future<void> activate(DeviceProfile profile) async {
    activates++;
    lastActivated = profile;
    if (activateError != null) throw activateError!;
    activeProfile = profile;
    if (!activateKeepsPhase) {
      phases[profile.deviceSid] = LinkPhase.online;
    }
    // 真实注册表在激活收尾同步当前账号指针（_syncCurrentAccount）——夹具必须
    // 同口径，否则「改指成功但账号指针没跟着走」类缺陷测不出来。
    if (profile is AccountV2Profile && profile.accountId != null) {
      await accountStore.setLastUsed(profile.accountId!);
    }
    notifyListeners();
  }

  @override
  Future<void> addV2Profile(
    CompanionV2Params params, {
    String? label,
    String? accountId,
    bool forceRebind = false,
  }) async {
    addedProfiles.add((
      params: params,
      label: label,
      accountId: accountId,
      forceRebind: forceRebind,
    ));
    if (throwRebindOnAdd && !forceRebind) {
      throw const AccountRebindRequired(
        deviceSid: 'sid-cloud',
        deviceLabel: '云端主机',
        fromAccountId: 'acc-main',
        toAccountId: 'acc-work',
      );
    }
    final next = AccountV2Profile(
      deviceSid: params.deviceSid ?? 'sid-added',
      deviceMid: params.deviceMid,
      deviceName: params.deviceName,
      accountId: accountId,
      label: label ?? params.deviceName ?? '新电脑',
      addedAt: DateTime(2026, 2, 1),
    );
    await store.upsertProfile(next);
    profiles = await store.listProfiles();
    activeProfile = next;
    phases[next.deviceSid] = LinkPhase.online;
    notifyListeners();
  }

  Future<void> seed({bool withOrphan = false}) async {
    await accountStore.save(jwt: wiringJwt('acc-main'), provider: 'bigmodel');
    await accountStore.save(jwt: wiringJwt('acc-work'), provider: 'zai');
    await accountStore.renameAccount('acc-work', '公司号');
    await accountStore.save(jwt: wiringJwt('acc-spare'), provider: 'zai');
    await accountStore.renameAccount('acc-spare', '测试号');
    await accountStore.setLastUsed('acc-work');
    final home = _computer('sid-home', 'acc-main', '家里');
    final seeded = [
      home,
      _computer('sid-living', 'acc-main', '客厅台式机'),
      _computer('sid-office', 'acc-work', '公司'),
      if (withOrphan) _computer('sid-old', 'acc-gone', '旧笔记本'),
    ];
    for (final p in seeded) {
      await store.upsertProfile(p);
    }
    profiles = seeded;
    activeProfile = home;
    phases['sid-home'] = LinkPhase.online;
  }
}

AccountV2Profile _computer(String sid, String accountId, String label) =>
    AccountV2Profile(
      deviceSid: sid,
      deviceMid: 'mid-$sid',
      accountId: accountId,
      label: label,
      addedAt: DateTime(2026, 1, 1),
    );

Future<WiringApp> pumpWiringPage(
  WidgetTester tester, {
  WiringApp? app,
  Size size = const Size(375, 806),
  double textScale = 1,
  ThemeData? theme,
  bool withOrphan = false,
  bool wrapBoundary = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final seeded = app ?? (WiringApp()..useDefaultOverview = true);
  if (app == null) await seeded.seed(withOrphan: withOrphan);
  final page = AppStateScope(
    app: seeded,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: const SettingsAccountsPage(),
    ),
  );
  await tester.pumpWidget(
    wrapBoundary
        ? RepaintBoundary(key: const ValueKey('wiring-shot'), child: page)
        : page,
  );
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return seeded;
}

Future<void> pumpSheet(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}
