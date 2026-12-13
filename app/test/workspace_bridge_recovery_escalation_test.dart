import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/relay_v2.dart';

import 'fake_relay_v2.dart';

/// 桥恢复期按工作区路径重开被桌面拒绝后的处置（与
/// workspace_bridge_intent_escalation_test 同根因的传输层一半）。
///
/// 桌面重启或标签页未激活后 relay 重连，旧桥随旧终端销毁，恢复循环按
/// workspaceKey 重开——不带意图的请求被桌面以「目标工作区不在当前桌面
/// 窗口中」拒绝（电脑端日志：升级桌面 4.1.2 当日 30 秒一次连拒近 3 小时）。
/// 旧实现只会在 3s×15→30s 的循环里永远重发同一条请求。
///
/// 红=旧实现：①目录里知道该目录属于哪个项目也不带意图重开，桥永不恢复；
/// ②无意图可用时照样快循环打桌面，且 degraded 是内部错误串。

/// 模拟桌面 4.1.2 的 workspace-bridge-open 裁决：不带 project/task 意图
/// 的请求只在当前窗口「可用工作区」里找，找不到即拒。
class _Desktop {
  _Desktop(this.device);

  final FakeDeviceSide device;

  /// 拒绝一切不带意图的开桥请求。
  bool rejectBareOpens = false;

  /// 拒绝一切开桥请求（含带意图——模拟意图本身失效）。
  bool rejectAll = false;

  final openPayloads = <Map<String, dynamic>>[];

  static _Desktop attach(FakeDeviceSide device) {
    final desktop = _Desktop(device);
    device.onData.listen(desktop._onPayload);
    return desktop;
  }

  void _onPayload(Map<String, dynamic> payload) {
    final type = payload['zcode_type'];
    final requestId = payload['requestId'];
    switch (type) {
      case 'workspace-reconnect-request':
        // 官方语义：本地桥恒回 success 但不重建——恢复判定只认 reopen。
        device.sendPayload({
          'zcode_type': 'workspace-reconnect-response',
          'requestId': requestId,
          'workspaceKey': payload['workspaceKey'],
          'success': false,
        });
      case 'workspace-bridge-open':
        openPayloads.add(payload);
        final hasIntent =
            payload['project'] != null || payload['taskId'] != null;
        if (rejectAll || (rejectBareOpens && !hasIntent)) {
          device.sendPayload({
            'zcode_type': 'workspace-bridge-error',
            'bridgeSessionId': payload['bridgeSessionId'],
            'error': '目标工作区不在当前桌面窗口中，无法创建 Web 远程控制 bridge。',
          });
        } else {
          device.sendPayload({
            'zcode_type': 'workspace-bridge-ready',
            'requestId': requestId,
            'bridgeSessionId': payload['bridgeSessionId'],
            'bridge': {
              'bridgeSessionId': payload['bridgeSessionId'],
              'bridgeGeneration': payload['bridgeGeneration'],
              'workspaceKey': payload['workspaceKey'],
              'recoveryId': 'rec-1',
            },
          });
        }
    }
  }

  Iterable<Map<String, dynamic>> get withIntent =>
      openPayloads.where((p) => p['project'] != null);
  Iterable<Map<String, dynamic>> get bare =>
      openPayloads.where((p) => p['project'] == null);
}

typedef _Harness = ({
  FakeRelayV2 fake,
  FakeDeviceSide device,
  CompanionClient client,
  _Desktop desktop,
});

Future<void> _until(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) fail('等待条件超时');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  const timing = RelayV2Timing(
    heartbeatBase: Duration(milliseconds: 60),
    heartbeatJitter: Duration.zero,
    ackTimeout: Duration(milliseconds: 400),
    waitingTimeout: Duration(milliseconds: 400),
    deviceOfflineGrace: Duration(milliseconds: 200),
    backoffInitial: Duration(milliseconds: 20),
    backoffMax: Duration(milliseconds: 80),
    kickFirstMin: Duration(milliseconds: 10),
    kickFirstMax: Duration(milliseconds: 20),
    kickWindow: Duration(milliseconds: 400),
  );

  Future<_Harness> setUpHarness({List<String>? logs}) async {
    final fake = FakeRelayV2();
    await fake.start();
    final sid = fake.registerDevice('jwt-alice');
    final device = await fake.connectDevice(sid);
    final desktop = _Desktop.attach(device);
    final client = CompanionClient.v2(
      config: RelayV2Config(
        endpointOrigin: fake.origin,
        deviceSid: sid,
        deviceName: '测试机',
        appVersion: 'test',
      ),
      jwtProvider: () async => 'jwt-alice',
      timing: timing,
      onLog: logs?.add,
      fastRecoveryDelay: const Duration(milliseconds: 10),
      slowRecoveryDelay: const Duration(milliseconds: 200),
    );
    addTearDown(() => fake.close());
    addTearDown(device.close);
    addTearDown(client.dispose);
    client.connect();
    await client.waitPaired();
    return (fake: fake, device: device, client: client, desktop: desktop);
  }

  void degrade(_Harness h, BridgeSession session) {
    h.device.sendPayload({
      'zcode_type': 'bridge-degraded',
      'bridgeSessionId': session.bridge['bridgeSessionId'],
      'reason': 'rpc-transport-fault',
    });
  }

  group('桥恢复期按路径重开被桌面拒绝', () {
    test('解析器给出项目意图 → 带意图重开并恢复；后续重开沿用该意图', () async {
      final h = await setUpHarness();
      final session = await h.client.openBridge('wk-a');
      final resolvedKeys = <String>[];
      h.client.workspaceIntentResolver = (key) async {
        resolvedKeys.add(key);
        return {
          'project': {'projectId': 'p1'},
        };
      };
      // 桌面重启后该工作区标签页未激活：按路径重开一律被拒。
      h.desktop.rejectBareOpens = true;

      degrade(h, session);
      // 先等被拒的那次按路径重开到达桌面，再等恢复——降级消息经中继异步
      // 送达，直接等 degraded==null 会在消息到达前空过。
      await _until(() => h.desktop.bare.length >= 2);
      await _until(() => session.degraded.value == null);
      expect(resolvedKeys, ['wk-a'], reason: '按被拒的工作区键解析一次');
      expect(h.desktop.withIntent, hasLength(1));
      expect(
        h.desktop.withIntent.single['project'],
        {'projectId': 'p1'},
        reason: '重开请求携带 project intent（桌面现场导航到该项目）',
      );
      expect(h.client.debugWorkspaceGoneRecovery(session), isFalse);
      expect(
        session.recovered.value,
        1,
        reason: '恢复后订阅层凭它重订阅（与普通恢复同语义）',
      );

      // 再次降级：意图已按会话记住，不再问解析器，直接带意图重开。
      degrade(h, session);
      await _until(() => session.recovered.value >= 2);
      expect(resolvedKeys, ['wk-a']);
      expect(h.desktop.withIntent, hasLength(2));
      expect(h.desktop.bare.length, 2, reason: '初次开桥 1 次 + 被拒那次重开');
    });

    test('解析不出意图 → 慢档节奏 + 人话文案；桌面窗口点开后自愈', () async {
      final logs = <String>[];
      final h = await setUpHarness(logs: logs);
      final session = await h.client.openBridge('wk-a');
      h.client.workspaceIntentResolver = (_) async => null;
      h.desktop.rejectBareOpens = true;
      final opensBefore = h.desktop.openPayloads.length;

      degrade(h, session);
      await _until(
        () => session.degraded.value == workspaceGoneDegradedMessage,
      );
      expect(h.client.debugWorkspaceGoneRecovery(session), isTrue);

      // 慢档节奏：700ms 内至多 ~4 次尝试（快档 10ms 会是几十次）。
      await Future<void>.delayed(const Duration(milliseconds: 700));
      final attempts = h.desktop.openPayloads.length - opensBefore;
      expect(attempts, greaterThanOrEqualTo(2), reason: '慢档仍持续保底尝试');
      expect(
        attempts,
        lessThanOrEqualTo(5),
        reason: '修复前：确定性拒绝照样 3s×15 快档连打桌面',
      );
      expect(
        session.degraded.value,
        workspaceGoneDegradedMessage,
        reason: '修复前：degraded 是「reopen-failed: Bad state: …」内部串',
      );
      expect(
        logs.any((l) => l.contains('workspace not in desktop window, slow')),
        isTrue,
        reason: '降慢档应留痕',
      );

      // 用户在电脑上点开该工作区：下一次慢档重开成功，degraded 清空。
      h.desktop.rejectBareOpens = false;
      await _until(() => session.degraded.value == null);
      expect(h.client.debugWorkspaceGoneRecovery(session), isFalse);
    });

    test('未接解析器：同样进慢档 + 人话文案（不因缺解析器退化成快循环）', () async {
      final h = await setUpHarness();
      final session = await h.client.openBridge('wk-a');
      h.desktop.rejectBareOpens = true;
      final opensBefore = h.desktop.openPayloads.length;

      degrade(h, session);
      await _until(
        () => session.degraded.value == workspaceGoneDegradedMessage,
      );
      await Future<void>.delayed(const Duration(milliseconds: 700));
      expect(h.desktop.openPayloads.length - opensBefore, lessThanOrEqualTo(5));
    });

    test('已带 project 意图仍被拒 → 不再问解析器（意图本身失效，重解析无意义）', () async {
      final h = await setUpHarness();
      final session = await h.client.openBridge(
        'wk-a',
        project: {
          'projectId': 'p-gone',
        },
      );
      final resolvedKeys = <String>[];
      h.client.workspaceIntentResolver = (key) async {
        resolvedKeys.add(key);
        return {
          'project': {'projectId': 'p-other'},
        };
      };
      h.desktop.rejectAll = true;
      final intentsBefore = h.desktop.withIntent.length;

      degrade(h, session);
      await _until(() => session.degraded.value != null);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(resolvedKeys, isEmpty);
      final retried = h.desktop.withIntent.length - intentsBefore;
      expect(retried, greaterThanOrEqualTo(1), reason: '带原意图照常重试');
      expect(
        retried,
        lessThanOrEqualTo(3),
        reason: '确定性拒绝进慢档（200ms），不回到 10ms 快循环',
      );
      expect(
        h.desktop.withIntent.every((p) => p['project']?['projectId'] == 'p-gone'),
        isTrue,
        reason: '沿用会话自带意图，不被解析器改写',
      );
    });
  });
}
