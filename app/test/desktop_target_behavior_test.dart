// 桌面目标解析——行为级红绿（2026-11-28 真机事故）。
//
// 事故：电脑端退出账号改登另一个 → 桌面重新注册（同一 device_mid 换新
// device_sid，旧 SID 永远留在原账号名下当离线记录）→ 手机档案仍钉着
// 「旧 SID＋旧账号」，中继一直回 waiting（不是 AUTH_FAILED），首页只剩
// 「等待桌面端确认…」＋「正在恢复连接」两条假话，刷新与大退都无效。
//
// 本文件只走生产行为链（真 ComputerStack × RelayV2Client × 本机假中继
// 的 HTTP 设备清单＋WS），断言只看既有公开面（失败原因／档案库／中继
// 日志），不改注册表内部。真实网络用例不得与渲染用例同文件
// （testWidgets 会把 HttpClient 换成恒 400 的替身）。
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/state/account_store.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/computer_stack.dart';
import 'package:zpocket/state/profile_store.dart';
import 'package:zpocket/transport/relay_client.dart';
import 'package:zpocket/transport/relay_v2.dart';
import 'package:zpocket/transport/z_transport.dart';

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

final _jwtA = _jwt('acc-a');
final _jwtB = _jwt('acc-b');
const _mid = 'mid-home';

Future<bool> _until(
  bool Function() cond, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (cond()) return true;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  return cond();
}

/// 事故现场：档案「家里」绑 acc-a、指向旧 SID；桌面端换到 acc-b 后以
/// 同一机器码重新注册并在线。
Future<
  ({
    FakeRelayV2 fake,
    AppState app,
    AccountStore accounts,
    ProfileStore profiles,
    String oldSid,
    String newSid,
    AccountV2Profile profile,
  })
>
_bootMoved({required bool desktopSwitchedAccount}) async {
  final fake = FakeRelayV2(users: {_jwtA: 'acc-a', _jwtB: 'acc-b'});
  await fake.start();
  relayV2EndpointOverride = fake.origin.toString();
  // 旧 SID：桌面端原先在 acc-a 下注册，现已离线（中继对它回 waiting）。
  final oldSid = fake.registerDevice(_jwtA, mid: _mid);
  final newSid = fake.registerDevice(
    desktopSwitchedAccount ? _jwtB : _jwtA,
    mid: _mid,
  );
  final device = await fake.connectDevice(newSid);

  final mem = _MemStorage();
  final accounts = AccountStore(storage: mem);
  final profiles = ProfileStore(storage: mem);
  await accounts.save(jwt: _jwtA, provider: 'bigmodel');
  await accounts.save(jwt: _jwtB, provider: 'zai');
  // 用户在手机上把「当前账号」切到了桌面端现在用的那个。
  await accounts.setLastUsed(desktopSwitchedAccount ? 'acc-b' : 'acc-a');
  final profile = AccountV2Profile(
    deviceSid: oldSid,
    deviceMid: _mid,
    accountId: 'acc-a',
    label: '家里',
    addedAt: DateTime.fromMillisecondsSinceEpoch(1700000000000),
  );
  await profiles.upsertProfile(profile);
  final app = AppState(store: profiles, accountStore: accounts);
  addTearDown(() {
    app.dispose();
    device.close();
    fake.close();
    relayV2EndpointOverride = null;
  });
  await app.activate(profile);
  // 中继已认证但没配上桌面——真机 01:52:53 之后的常态。
  expect(
    await _until(() => app.phase == LinkPhase.waitingDesktop),
    isTrue,
    reason: '前置：旧 SID 离线，连接栈应停在等待桌面态',
  );
  return (
    fake: fake,
    app: app,
    accounts: accounts,
    profiles: profiles,
    oldSid: oldSid,
    newSid: newSid,
    profile: profile,
  );
}

/// 中继 30 秒等待超时发出的失败事件（真机每 30 秒一条 desktop-disconnected）。
Future<void> _emitWaitingTimeout(AppState app, AccountV2Profile profile) =>
    app.debugStackFailure(
      ComputerStack(profile: profile, onLog: (_) {}, onFailure: (_, _) {}),
      const RelayFailure('desktop-disconnected', '桌面端不在线'),
    );

void main() {
  test('电脑端换账号：失败原因说明白「桌面已在另一账号在线」，不再是不在线', () async {
    final h = await _bootMoved(desktopSwitchedAccount: true);

    await _emitWaitingTimeout(h.app, h.profile);

    expect(
      await _until(() => h.app.lastRelayFailReason == 'desktop-moved'),
      isTrue,
      reason:
          '等待超时后应查各账号设备清单：同一台机器（同 MID）在另一个已登录'
          '账号下唯一在线＝电脑端换了账号。旧实现只记一笔 desktop-disconnected，'
          '首页只会说「等待桌面端确认…」',
    );
    // 诊断先行，不动档案：换账号属改绑，须用户点一下。
    final stored = (await h.profiles.listProfiles()).single;
    expect(stored.deviceSid, h.oldSid, reason: '未经用户确认不得自动改绑账号');
    expect((stored as AccountV2Profile).accountId, 'acc-a');
    expect(h.app.desktopTarget?.kind, DesktopTargetKind.movedToAccount);
    expect(h.app.desktopTarget?.accountId, 'acc-b');
    expect(h.app.desktopTarget?.deviceSid, h.newSid);

    // 用户点一下「换账号重连」：档案原位改指，连上新账号下的同一台机器。
    expect(await h.app.reconnectDesktopToTarget(), isTrue);
    expect(
      await _until(
        () => h.fake.log.any(
          (l) => l.contains('ws terminal connected to ${h.newSid} (matched)'),
        ),
      ),
      isTrue,
      reason: '改指后应以新账号凭据连上新 SID',
    );
    final after = (await h.profiles.listProfiles()).single;
    expect(after.deviceSid, h.newSid);
    expect(after.label, '家里', reason: '用户眼里始终是同一台电脑');
    expect((after as AccountV2Profile).accountId, 'acc-b');
    expect(after.deviceMid, _mid);
    expect(h.app.activeProfile?.deviceSid, h.newSid);
    expect(
      await h.profiles.activeDeviceSid(),
      h.newSid,
      reason: '持久活跃指针跟着新 SID 走——冷启动直接落回这台电脑',
    );
    expect(h.app.desktopTarget, isNull, reason: '改指后结论清空');
    expect(h.app.lastRelayFailReason, isNull);
  });

  test('桌面同账号重新注册（换了 SID）：自动接上新 SID，无需用户动作', () async {
    final h = await _bootMoved(desktopSwitchedAccount: false);

    await _emitWaitingTimeout(h.app, h.profile);

    expect(
      await _until(
        () =>
            h.fake.log.any(
              (l) => l.contains('ws terminal connected to ${h.newSid} (matched)'),
            ),
      ),
      isTrue,
      reason:
          '官方语义（relay-v2-pairing.md §手机设备列表与最近设备）：最近 SID '
          '不在线但同一 MID 在当前账号下恰有 1 个在线 SID＝直接接上。旧实现'
          '永远等着旧 SID',
    );
    final stored = (await h.profiles.listProfiles()).single;
    expect(stored.deviceSid, h.newSid);
    expect(stored.label, '家里', reason: '用户眼里始终是同一台电脑');
    expect((stored as AccountV2Profile).accountId, 'acc-a', reason: '账号不变');
    expect(stored.deviceMid, _mid);
    expect(h.app.activeProfile?.deviceSid, h.newSid);
    expect(
      await h.profiles.activeDeviceSid(),
      h.newSid,
      reason: '持久活跃指针跟着新 SID 走——冷启动直接落回这台电脑',
    );
    expect(h.app.desktopTarget, isNull, reason: '改指后结论清空');
    expect(h.app.lastRelayFailReason, isNull);
  });

  test('电脑端确实不在线：结论为不在线，档案与失败原因都不动', () async {
    final fake = FakeRelayV2(users: {_jwtA: 'acc-a', _jwtB: 'acc-b'});
    await fake.start();
    relayV2EndpointOverride = fake.origin.toString();
    final oldSid = fake.registerDevice(_jwtA, mid: _mid);
    final mem = _MemStorage();
    final accounts = AccountStore(storage: mem);
    final profiles = ProfileStore(storage: mem);
    await accounts.save(jwt: _jwtA, provider: 'bigmodel');
    await accounts.save(jwt: _jwtB, provider: 'zai');
    await accounts.setLastUsed('acc-b');
    final profile = AccountV2Profile(
      deviceSid: oldSid,
      deviceMid: _mid,
      accountId: 'acc-a',
      label: '家里',
      addedAt: DateTime.fromMillisecondsSinceEpoch(1700000000000),
    );
    await profiles.upsertProfile(profile);
    final app = AppState(store: profiles, accountStore: accounts);
    addTearDown(() {
      app.dispose();
      fake.close();
      relayV2EndpointOverride = null;
    });
    await app.activate(profile);
    expect(await _until(() => app.phase == LinkPhase.waitingDesktop), isTrue);

    await _emitWaitingTimeout(app, profile);
    expect(
      await _until(() => app.desktopTarget != null),
      isTrue,
      reason: '两个账号都查到了清单、都没有这台机器的在线连接＝不在线',
    );
    expect(app.desktopTarget?.kind, DesktopTargetKind.offline);
    expect(app.lastRelayFailReason, 'desktop-disconnected', reason: '「不在线」沿用原失败原因');
    expect(await app.reconnectDesktopToTarget(), isFalse, reason: '没有可改指的目标');
    final stored = (await profiles.listProfiles()).single;
    expect(stored.deviceSid, oldSid);
    expect((stored as AccountV2Profile).accountId, 'acc-a');
  });

  test('目标自己在线：直接配上，不下任何结论', () async {
    final fake = FakeRelayV2(users: {_jwtA: 'acc-a'});
    await fake.start();
    relayV2EndpointOverride = fake.origin.toString();
    final sid = fake.registerDevice(_jwtA, mid: _mid);
    final device = await fake.connectDevice(sid);
    final mem = _MemStorage();
    final accounts = AccountStore(storage: mem);
    final profiles = ProfileStore(storage: mem);
    await accounts.save(jwt: _jwtA, provider: 'bigmodel');
    final profile = AccountV2Profile(
      deviceSid: sid,
      deviceMid: _mid,
      accountId: 'acc-a',
      label: '家里',
      addedAt: DateTime.fromMillisecondsSinceEpoch(1700000000000),
    );
    await profiles.upsertProfile(profile);
    final app = AppState(store: profiles, accountStore: accounts);
    addTearDown(() {
      app.dispose();
      device.close();
      fake.close();
      relayV2EndpointOverride = null;
    });
    await app.activate(profile);
    expect(
      await _until(
        () => fake.log.any((l) => l.contains('ws terminal connected to $sid (matched)')),
      ),
      isTrue,
      reason: '前置：桌面在线，中继直接配上',
    );
    // 等过主动探测的时点，确认没有多余结论、没有改指。
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(app.desktopTarget, isNull);
    expect(app.lastRelayFailReason, isNull);
    expect((await profiles.listProfiles()).single.deviceSid, sid);
  });
}
