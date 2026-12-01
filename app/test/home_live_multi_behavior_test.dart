import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/state/account_store.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/local_cache.dart';
import 'package:zpocket/state/profile_store.dart';
import 'package:zpocket/state/ui_prefs.dart';
import 'package:zpocket/transport/relay_v2.dart' show relayV2EndpointOverride;
import 'package:zpocket/transport/z_transport.dart';

import 'fake_relay_v2.dart';

class _MemStorage extends FlutterSecureStorage {
  final Map<String, String> _data = {};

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
      _data.remove(key);
    } else {
      _data[key] = value;
    }
  }

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _data[key];

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _data.remove(key);
}

Future<bool> _until(
  bool Function() cond, {
  Duration timeout = const Duration(seconds: 6),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (cond()) return true;
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  return cond();
}

void _attachFakeDesktop(
  FakeDeviceSide device, {
  required String wsPath,
  required String taskId,
  required String taskTitle,
}) {
  device.onData.listen((p) {
    final t = p['zcode_type'];
    final reqId = p['requestId'];
    if (t == 'bootstrap-request') {
      device.sendPayload({
        'zcode_type': 'bootstrap-response',
        'requestId': reqId,
        'result': {
          'desktopAppVersion': '3.18.0',
          'workspaces': [
            {'workspacePath': wsPath, 'label': wsPath.split('/').last},
          ],
        },
      });
    } else if (t == 'workspace-list-request') {
      device.sendPayload({
        'zcode_type': 'workspace-list-response',
        'requestId': reqId,
        'result': {
          'workspaces': [
            {'workspacePath': wsPath, 'label': wsPath.split('/').last},
          ],
          'tasks': [
            {
              'taskId': taskId,
              'title': taskTitle,
              'workspacePath': wsPath,
              'updatedAt': DateTime.now().millisecondsSinceEpoch,
              'displayStatus': 'completed',
            },
          ],
        },
      });
    } else if (t == 'workspace-bridge-open') {
      device.sendPayload({
        'zcode_type': 'workspace-bridge-ready',
        'requestId': reqId,
        'bridgeSessionId': p['bridgeSessionId'],
        'bridge': {
          'bridgeSessionId': p['bridgeSessionId'],
          'kind': 'local',
          'workspaceKey': p['workspaceKey'] ?? wsPath,
          'workspacePath': wsPath,
          'label': wsPath.split('/').last,
        },
      });
    } else if (t == 'workspace-reconnect-request') {
      device.sendPayload({
        'zcode_type': 'workspace-reconnect-response',
        'requestId': reqId,
        'workspaceKey': p['workspaceKey'] ?? wsPath,
        'success': true,
      });
    }
  });
}

void main() {
  const jwt = 'jwt-multi-live';
  const fgChannel = MethodChannel('zcode_pocket/fg_service');

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(fgChannel, (_) async => true);
  });

  tearDownAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(fgChannel, null);
  });

  Future<
    ({
      FakeRelayV2 fake,
      AppState app,
      AccountStore accounts,
      ProfileStore profiles,
      UiPrefs prefs,
      List<AccountV2Profile> onlineProfiles,
      AccountV2Profile offlineProfile,
      List<FakeDeviceSide> devices,
    })
  >
  bootEnv({
    int onlineCount = 3,
    bool enableShowOther = true,
  }) async {
    final fake = FakeRelayV2(users: {jwt: 'u-live'});
    await fake.start();
    relayV2EndpointOverride = fake.origin.toString();

    final mem = _MemStorage();
    final accounts = AccountStore(storage: mem);
    final profiles = ProfileStore(storage: mem);
    final prefs = UiPrefs(storage: mem);
    await prefs.load();
    await accounts.save(jwt: jwt, provider: 'bigmodel', identity: 'u-live');
    if (enableShowOther) {
      await prefs.setShowOtherComputers(true);
    }

    final onlineProfiles = <AccountV2Profile>[];
    final devices = <FakeDeviceSide>[];
    for (var i = 1; i <= onlineCount; i++) {
      final sid = fake.registerDevice(jwt, mid: 'mid-on-$i');
      final dev = await fake.connectDevice(sid);
      _attachFakeDesktop(
        dev,
        wsPath: '/proj/pc$i',
        taskId: 't-pc$i',
        taskTitle: '电脑$i任务',
      );
      devices.add(dev);
      final prof = AccountV2Profile(
        deviceSid: sid,
        deviceMid: 'mid-on-$i',
        accountId: 'u-live',
        label: '在线电脑$i',
        addedAt: DateTime(2026, 1, i),
      );
      await profiles.upsertProfile(prof);
      onlineProfiles.add(prof);
    }

    final offSid = fake.registerDevice(jwt, mid: 'mid-off');
    final offlineProfile = AccountV2Profile(
      deviceSid: offSid,
      deviceMid: 'mid-off',
      accountId: 'u-live',
      label: '离线电脑',
      addedAt: DateTime(2026, 1, 10),
    );
    await profiles.upsertProfile(offlineProfile);

    final cacheDir = Directory.systemTemp.createTempSync('zcode-live-beh-');
    addTearDown(() => cacheDir.deleteSync(recursive: true));
    final app = AppState(
      store: profiles,
      accountStore: accounts,
      uiPrefs: prefs,
      cacheStore: LocalCacheStore(cacheDir),
    );
    app.debugBackgroundDisconnectDelay = const Duration(milliseconds: 60);
    addTearDown(() async {
      app.dispose();
      for (final d in devices) {
        await d.close();
      }
      await fake.close();
      relayV2EndpointOverride = null;
    });

    await profiles.setActiveDeviceSid(onlineProfiles[0].deviceSid);
    await app.load();
    return (
      fake: fake,
      app: app,
      accounts: accounts,
      profiles: profiles,
      prefs: prefs,
      onlineProfiles: onlineProfiles,
      offlineProfile: offlineProfile,
      devices: devices,
    );
  }

  test('同账号仅连在线电脑（总上限 3），离线电脑零连线零轮询', () async {
    final h = await bootEnv(onlineCount: 4);
    expect(
      await _until(() => h.app.homeLiveActiveComputerSids.length == 3),
      isTrue,
      reason: '开启开关后应并发连接当前+2 台同账号在线电脑，总数封顶 3',
    );
    expect(
      h.app.homeLiveActiveComputerSids.contains(h.offlineProfile.deviceSid),
      isFalse,
      reason: '离线电脑绝不进实时池',
    );
    expect(
      h.app.stackOf(h.offlineProfile.deviceSid),
      isNull,
      reason: '离线电脑不得建栈连接',
    );
    expect(
      h.fake.log.any(
        (l) => l.contains('ws terminal connected to ${h.offlineProfile.deviceSid}'),
      ),
      isFalse,
      reason: '离线电脑在假中继上零 WS 连接与零轮询',
    );
  });

  test('开关关闭立即挂起副电脑，离线副电脑掉线立即自挂起且不影响主电脑', () async {
    final h = await bootEnv(onlineCount: 3);
    final p1 = h.onlineProfiles[0];
    final p2 = h.onlineProfiles[1];
    final p3 = h.onlineProfiles[2];
    expect(
      await _until(
        () => h.app.homeLiveActiveComputerSids.containsAll({
          p1.deviceSid,
          p2.deviceSid,
          p3.deviceSid,
        }),
      ),
      isTrue,
    );

    // 副电脑 2 掉线 → 立即自挂起并退出汇总池，不得死循环重连。
    await h.devices[1].close();
    expect(
      await _until(
        () => !h.app.homeLiveActiveComputerSids.contains(p2.deviceSid) &&
            (h.app.stackOf(p2.deviceSid)?.suspended ?? true),
      ),
      isTrue,
      reason: '副电脑离线后必须立刻挂起停轮询并退出多线集合',
    );
    expect(
      h.app.statusOf(p1),
      LinkPhase.online,
      reason: '主电脑保持在线不受影响',
    );
    expect(
      h.app.homeLiveActiveComputerSids.containsAll({p1.deviceSid, p3.deviceSid}),
      isTrue,
    );

    // 关闭开关 → 全部副电脑立即挂起，只保留当前主电脑。
    await h.prefs.setShowOtherComputers(false);
    expect(
      await _until(
        () =>
            setEquals(h.app.homeLiveActiveComputerSids, {p1.deviceSid}) &&
            (h.app.stackOf(p3.deviceSid)?.suspended ?? true),
      ),
      isTrue,
      reason: '关闭开关后副电脑必须立即挂起，仅留当前主电脑',
    );
    expect(h.app.statusOf(p1), LinkPhase.online);
  });

  test('退后台 90s 断连与回前台只恢复真正仍在线的电脑', () async {
    final h = await bootEnv(onlineCount: 2);
    final p1 = h.onlineProfiles[0];
    final p2 = h.onlineProfiles[1];
    expect(
      await _until(
        () => h.app.homeLiveActiveComputerSids.containsAll({
          p1.deviceSid,
          p2.deviceSid,
        }),
      ),
      isTrue,
    );

    // 退后台并等测试断连窗口落下 → 两台实时栈都应进入 suspended。
    h.app.onAppPaused();
    expect(
      await _until(
        () =>
            (h.app.stackOf(p1.deviceSid)?.suspended ?? false) &&
            (h.app.stackOf(p2.deviceSid)?.suspended ?? false),
      ),
      isTrue,
      reason: '退后台断连超时后主/副实时栈均应断连挂起以保电',
    );

    // 模拟副电脑在手机退后台期间已关机离线。
    await h.devices[1].close();
    final wsBeforeResume = h.fake.wsConnections;

    // 回前台：主电脑恢复在线；已离线的副电脑在 overview 判定离线后
    // 不得被盲目重连。
    h.app.onAppResumed();
    expect(
      await _until(() => h.app.statusOf(p1) == LinkPhase.online),
      isTrue,
    );
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(
      h.app.stackOf(p2.deviceSid)?.suspended ?? true,
      isTrue,
      reason: '已离线副电脑回前台不得被 pokeOrResume 盲目拉起',
    );
    expect(h.fake.wsConnections, wsBeforeResume + 1);
  });
}
