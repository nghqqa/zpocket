// 单账号多电脑行为验证（2026-11-30 用户质疑「单账号可以连多电脑的，
// 你看下现在能实现吗」）：不渲染、不看图例，直接用真 AppState＋真
// ComputerStack×RelayV2Client×本机假中继，验证同账号三台桌面在线时
// A→B 切换的真实连接与概览定位。
//
// 真实网络用例不得与 testWidgets 同文件（测试绑定会把 HttpClient 换成
// 恒 400 的替身）。
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/state/account_store.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/desktop_target.dart';
import 'package:zpocket/state/profile_store.dart';
import 'package:zpocket/transport/relay_v2.dart';
import 'package:zpocket/transport/z_transport.dart';
import 'package:zpocket/ui/account_wiring_model.dart';

import 'fake_relay_v2.dart';

class _MemStorage extends FlutterSecureStorage {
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
  }) async =>
      data[key];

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
  }) async =>
      data.remove(key);
}

String _jwt(String sub) {
  String b64(Map m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${b64({'alg': 'none'})}.${b64({'sub': sub})}.${b64({'s': 1})}';
}

Future<bool> _until(bool Function() cond) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (DateTime.now().isBefore(deadline)) {
    if (cond()) return true;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  return cond();
}

AccountV2Profile _profile(String sid) => AccountV2Profile(
  deviceSid: sid,
  deviceMid: 'mid-$sid',
  accountId: 'acc-a',
  label: '电脑-$sid',
  addedAt: DateTime(2026),
);

void main() {
  test('同账号三电脑：A→B 两路真实连接并存，C 可连接，概览逐台定位', () async {
    final jwt = _jwt('acc-a');
    final fake = FakeRelayV2(users: {jwt: 'acc-a'});
    await fake.start();
    relayV2EndpointOverride = fake.origin.toString();

    final sids = <String>[];
    final devices = <FakeDeviceSide>[];
    for (final label in ['A', 'B', 'C']) {
      final sid = fake.registerDevice(jwt, mid: 'mid-$label');
      sids.add(sid);
      devices.add(await fake.connectDevice(sid));
    }

    final mem = _MemStorage();
    final accounts = AccountStore(storage: mem);
    final store = ProfileStore(storage: mem);
    await accounts.save(jwt: jwt, provider: 'bigmodel');
    final profiles = [for (final sid in sids) _profile(sid)];
    for (final p in profiles) {
      await store.upsertProfile(p);
    }
    final app = AppState(store: store, accountStore: accounts);
    // load() 的生产路径会把档案灌进注册表；本测试不走平台通道，直接
    // 用同一公开 setter 完成启动灌档，概览不再读空注册表。
    app.profiles = await store.listProfiles();
    addTearDown(() {
      app.dispose();
      for (final d in devices) {
        d.close();
      }
      fake.close();
      relayV2EndpointOverride = null;
    });

    bool paired(String sid) => fake.log.any(
      (line) => line.contains('ws terminal connected to $sid (matched)'),
    );

    // 先连 A：真实 WS 配对，不是改一份 UI 夹具。
    await app.activate(profiles[0]);
    expect(await _until(() => paired(sids[0])), isTrue, reason: 'A 应真实配上');

    // 连线模型：三台电脑在同一个账号下有三条独立边且出口防扎堆。
    final graph = buildWiringGraph(
      accounts: [const StoredAccount(id: 'acc-a', provider: 'bigmodel')],
      currentAccountId: 'acc-a',
      profiles: profiles,
      activeComputerSids: {sids[0]},
      phaseOf: (p) => p.deviceSid == sids[0] ? LinkPhase.online : LinkPhase.offline,
      colors: AppThemeSpec.light.colors,
    );
    expect(graph.accounts, hasLength(1));
    expect(graph.accounts.single.computerCount, 3);
    expect(graph.computers.map((c) => c.deviceSid), sids);
    expect(graph.edges.map((e) => e.startY).toSet(), hasLength(3));

    // 概览：三台各自独立定位，不被合并成一台，也不报多连接歧义。
    var overview = await app.desktopOverview(force: true);
    expect(overview.bySid.keys, unorderedEquals(sids));
    for (final sid in sids) {
      final target = overview.bySid[sid];
      expect(target?.kind, DesktopTargetKind.onlineBound, reason: '$sid 在线且属于当前账号');
      expect(target?.deviceSid, sid);
      expect(target?.accountId, 'acc-a');
    }

    // 切到 B：B 真实配上，A 的中继不能被拆掉（后台栈 demote 保活）。
    await app.activate(profiles[1]);
    expect(await _until(() => paired(sids[1])), isTrue, reason: 'B 应真实配上');
    expect(app.activeProfile?.deviceSid, sids[1]);
    expect(
      fake.log.any((line) => line.contains('ws terminal closed on ${sids[0]}')),
      isFalse,
      reason: '切换活跃电脑不得关掉 A 的中继——单账号多电脑不是单连接互斥',
    );

    // C 从未连接，但官方清单仍在线；概览继续给「可连接」而不是不在线。
    expect(paired(sids[2]), isFalse, reason: 'C 是未连接但在线的第三台');
    overview = await app.desktopOverview(force: true);
    expect(overview.bySid[sids[2]]?.kind, DesktopTargetKind.onlineBound);
    expect(overview.bySid[sids[2]]?.deviceSid, sids[2]);

    // A/B 的配对事实仍在，且清单仍逐台给出同一个在线目标。
    expect(paired(sids[0]), isTrue);
    expect(paired(sids[1]), isTrue);
    expect(overview.bySid.keys, unorderedEquals(sids));
  });
}
