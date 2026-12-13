import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/official_account_quota.dart';
import 'package:zpocket/notify/notification_service.dart';
import 'package:zpocket/state/account_store.dart';
import 'package:zpocket/state/notify_store.dart';
import 'package:zpocket/state/welfare_center_controller.dart';
import 'package:zpocket/state/welfare_notify_ledger.dart';
import 'package:zpocket/transport/marketing_client.dart';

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
  }) async {
    data.remove(key);
  }
}

class _FakeBackend implements NotificationBackend {
  final List<({int id, String title, String body, String channel})> shown = [];
  final List<int> cancelled = [];

  @override
  Future<bool> initialize() async => true;

  @override
  void setTapHandler(void Function(NotifyTapPayload payload)? handler) {}

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<bool?> checkPermission() async => true;

  @override
  Future<void> show(
    int id,
    String title,
    String body,
    String channel,
    String payload, {
    List<NotifyNotificationAction> actions = const [],
  }) async {
    shown.add((id: id, title: title, body: body, channel: channel));
  }

  @override
  Future<void> cancel(int id) async {
    cancelled.add(id);
  }

  @override
  Future<void> cancelAll() async {}

  @override
  Future<List<NotifyActiveEntry>> activeNotifications() async => const [];

  @override
  Future<String?> launchPayload() async => null;
}

class _LoopbackMarketingServer {
  _LoopbackMarketingServer._(this._server);
  final HttpServer _server;
  Uri get origin => Uri.parse('http://127.0.0.1:${_server.port}');

  final List<String> touchAuthHeaders = [];
  final List<String> claimAuthHeaders = [];
  int claimHits = 0;
  int actionConfirmHits = 0;

  late Map<String, ({int status, Map<String, dynamic> body})> Function(
    String auth,
  ) onTouch;
  late ({int status, Map<String, dynamic> body}) Function(
    String auth,
    String? planId,
    String? verifyParam,
  ) onClaim;

  static Future<_LoopbackMarketingServer> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final wrapper = _LoopbackMarketingServer._(server);
    server.listen((req) async {
      final path = req.uri.path;
      final auth = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
      final rawBody = await utf8.decodeStream(req);
      if (path == MarketingApiClient.touchPath) {
        wrapper.touchAuthHeaders.add(auth);
        final resMap = wrapper.onTouch(auth);
        final res = resMap[auth] ??
            const (
              status: 200,
              body: {
                'code': 0,
                'data': {
                  'server_time': 1764550000,
                  'language': 'zh-CN',
                  'deliveries': [],
                },
              },
            );
        req.response
          ..statusCode = res.status
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(res.body));
        await req.response.close();
        return;
      }
      if (path == MarketingApiClient.clientConfigPath) {
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'code': 0,
              'data': {
                'configs': {
                  'captcha': {
                    'enabled': true,
                    'region': 'cn',
                    'prefix': 'p1',
                    'sceneId': 's1',
                  },
                },
              },
            }),
          );
        await req.response.close();
        return;
      }
      if (path == MarketingApiClient.claimPath) {
        wrapper.claimHits++;
        wrapper.claimAuthHeaders.add(auth);
        final decoded =
            (rawBody.isEmpty ? <String, dynamic>{} : jsonDecode(rawBody))
                as Map<String, dynamic>;
        final verifyParam = req.headers.value('X-Aliyun-Captcha-Verify-Param');
        final res = wrapper.onClaim(
          auth,
          decoded['plan_id'] as String?,
          verifyParam,
        );
        req.response
          ..statusCode = res.status
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(res.body));
        await req.response.close();
        return;
      }
      if (path == MarketingApiClient.touchActionPath) {
        wrapper.actionConfirmHits++;
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'code': 0}));
        await req.response.close();
        return;
      }
      req.response.statusCode = 404;
      await req.response.close();
    });
    return wrapper;
  }

  Future<void> close() => _server.close(force: true);
}

Map<String, dynamic> _touchBodyWithCampaign(
  String campaignId, {
  String title = '官方福利包',
  String planId = 'plan-flash',
}) => {
  'code': 0,
  'data': {
    'server_time': 1764550000,
    'language': 'zh-CN',
    'deliveries': [
      {
        'campaign_id': campaignId,
        'priority': 90,
        'resource_position': 'banner',
        'banner': {
          'buttons': [
            {
              'text': {'content': '立即领取'},
              'action': {
                'type': 'claim_zcode_plan',
                'args': {'plan_id': planId},
              },
            },
          ],
          'description': title,
        },
      },
    ],
  },
};

void main() {
  test('多账号并发拉取、跨账号 JWT 隔离、401 互不阻断', () async {
    final dir = await Directory.systemTemp.createTemp('welfare_ctrl_1_');
    final welfareStore = WelfareNotifyStore(dir);
    addTearDown(() async {
      await welfareStore.close();
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final server = await _LoopbackMarketingServer.start();
    addTearDown(server.close);

    server.onTouch = (_) => {
      'Bearer jwt-a': (
        status: 200,
        body: _touchBodyWithCampaign('cmp-a', planId: 'plan-a'),
      ),
      'Bearer jwt-b': const (status: 401, body: {'code': 401}),
    };

    final accounts = AccountStore(storage: _MemStorage());
    final idA = await accounts.save(
      jwt: 'jwt-a',
      provider: 'bigmodel',
      identity: 'acc-a',
      setActive: true,
    );
    final idB = await accounts.save(
      jwt: 'jwt-b',
      provider: 'bigmodel',
      identity: 'acc-b',
      setActive: false,
    );
    // 切换当前账号为 B，验证领取 A 时仍用 A 的 JWT
    await accounts.setLastUsed(idB);

    final startClient = OfficialStartPlanDirectClient(
      httpGet: (_, headers) async {
        if (headers['Authorization'] == 'Bearer jwt-a') {
          return (
            statusCode: 200,
            body: jsonEncode({
              'code': 0,
              'data': {
                'server_time': 1764550000,
                'plans': [
                  {'user_plan_id': 'up-1', 'plan_id': 'start-plan', 'name': 'GLM-5.3-Flash 福利包', 'status': 'active'},
                ],
                'balances': [
                  {'user_plan_id': 'up-1', 'plan_id': 'start-plan', 'show_name': 'Flash 3亿', 'total_units': 300, 'remaining_units': 240, 'used_units': 60},
                ],
              },
            }),
          );
        }
        return const (statusCode: 401, body: '{}');
      },
    );

    await welfareStore.load();
    final ctrl = WelfareCenterController(
      accountStore: accounts,
      notifyStore: welfareStore,
      startPlanClient: startClient,
      originProvider: () => server.origin,
      deviceMidProvider: () async => '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
      localeProvider: () => 'zh-CN',
      appVersionProvider: () async => '1.0.11-test',
      platformProvider: () => 'android',
    );
    addTearDown(ctrl.dispose);

    await ctrl.refreshAll();
    expect(ctrl.entries, hasLength(2));
    final entryA = ctrl.entries.firstWhere((e) => e.account.id == idA);
    final entryB = ctrl.entries.firstWhere((e) => e.account.id == idB);
    expect(entryA.touchStatus, WelfareTouchStatus.claimable);
    expect(entryA.delivery?.claimPlanId, 'plan-a');
    expect(entryA.balanceStatus, WelfareBalanceStatus.available);
    expect(entryA.balanceWindows.single.label, 'Flash 3亿');
    expect(entryB.touchStatus, WelfareTouchStatus.authRequired);
    expect(entryB.balanceStatus, WelfareBalanceStatus.authRequired);
    expect(entryB.isCurrent, isTrue);

    // 领取 A：即使当前账号是 B，发出的 Authorization 必须是 Bearer jwt-a
    server.onClaim = (auth, planId, verifyParam) => (
      status: 200,
      body: {
        'code': 0,
        'data': {
          'plan': {
            'entitlements': [
              {'entitlement_id': 'e1', 'show_name': 'GLM-5.3-Flash'},
            ],
          },
        },
      },
    );
    final outcome = await ctrl.claimForAccount(
      accountId: idA,
      expectedDelivery: entryA.delivery!,
      captchaLauncher: (_) async =>
          const MarketingCaptchaProof(verifyParam: 'proof-a', region: 'cn'),
    );
    expect(outcome.success, isTrue);
    expect(server.claimAuthHeaders, equals(['Bearer jwt-a']));
    expect(welfareStore.recordFor(idA, 'cmp-a')?.claimed, isTrue);
  });

  test('验证窗口内删号或换号与风控限流/3007 守卫：绝不自动重试', () async {
    final dir = await Directory.systemTemp.createTemp('welfare_ctrl_2_');
    final welfareStore = WelfareNotifyStore(dir);
    addTearDown(() async {
      await welfareStore.close();
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final server = await _LoopbackMarketingServer.start();
    addTearDown(server.close);

    server.onTouch = (_) => {
      'Bearer jwt-a': (
        status: 200,
        body: _touchBodyWithCampaign('cmp-a', planId: 'plan-a'),
      ),
    };

    final accounts = AccountStore(storage: _MemStorage());
    final idA = await accounts.save(
      jwt: 'jwt-a',
      provider: 'bigmodel',
      identity: 'acc-a',
      setActive: true,
    );

    await welfareStore.load();
    final ctrl = WelfareCenterController(
      accountStore: accounts,
      notifyStore: welfareStore,
      startPlanClient: OfficialStartPlanDirectClient(
        httpGet: (_, _) async => const (statusCode: 200, body: '{"code":0,"data":{"plans":[],"balances":[]}}'),
      ),
      originProvider: () => server.origin,
      deviceMidProvider: () async => '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
      localeProvider: () => 'zh-CN',
      appVersionProvider: () async => '1.0.11-test',
      platformProvider: () => 'android',
    );
    addTearDown(ctrl.dispose);

    await ctrl.refreshAll();
    final delivery = ctrl.entries.single.delivery!;

    // 1) 429 限流只打 1 次请求立即停止
    server.onClaim = (_, _, _) => const (
      status: 429,
      body: {'code': 429, 'msg': '请求过于频繁'},
    );
    final rateLimited = await ctrl.claimForAccount(
      accountId: idA,
      expectedDelivery: delivery,
      captchaLauncher: (_) async =>
          const MarketingCaptchaProof(verifyParam: 'p1', region: 'cn'),
    );
    expect(rateLimited.success, isFalse);
    expect(rateLimited.rateLimited, isTrue);
    expect(server.claimHits, 1);

    // 2) 3007 验证拒绝只打 1 次请求不重放
    server.claimHits = 0;
    server.onClaim = (_, _, _) => const (
      status: 400,
      body: {'code': 3007, 'msg': '验证码无效'},
    );
    final captchaRejected = await ctrl.claimForAccount(
      accountId: idA,
      expectedDelivery: delivery,
      captchaLauncher: (_) async =>
          const MarketingCaptchaProof(verifyParam: 'p2', region: 'cn'),
    );
    expect(captchaRejected.success, isFalse);
    expect(captchaRejected.verificationFailed, isTrue);
    expect(server.claimHits, 1);

    // 3) 验证码 await 期间凭据被替换 -> 中止且零 claim 请求
    server.claimHits = 0;
    final rotated = await ctrl.claimForAccount(
      accountId: idA,
      expectedDelivery: delivery,
      captchaLauncher: (_) async {
        await accounts.save(
          jwt: 'jwt-a-changed',
          provider: 'bigmodel',
          identity: 'acc-a',
        );
        return const MarketingCaptchaProof(verifyParam: 'p3', region: 'cn');
      },
    );
    expect(rotated.success, isFalse);
    expect(server.claimHits, 0);
  });

  test('后台/回前台 30 分钟冷却检查、多账号合并通知与领完清通知', () async {
    final dir = await Directory.systemTemp.createTemp('welfare_ctrl_3_');
    final notifyDir = await Directory.systemTemp.createTemp('welfare_notify_');
    final welfareStore = WelfareNotifyStore(dir);
    final notifyStore = NotifyStore(notifyDir);
    addTearDown(() async {
      await welfareStore.close();
      await notifyStore.flush();
      await notifyStore.debugDrainWrites();
      if (await dir.exists()) await dir.delete(recursive: true);
      if (await notifyDir.exists()) await notifyDir.delete(recursive: true);
    });
    final server = await _LoopbackMarketingServer.start();
    addTearDown(server.close);

    var emptyTouch = false;
    server.onTouch = (_) {
      if (emptyTouch) {
        return const {};
      }
      return {
        'Bearer jwt-a': (
          status: 200,
          body: _touchBodyWithCampaign('cmp-1', title: '福利一'),
        ),
        'Bearer jwt-b': (
          status: 200,
          body: _touchBodyWithCampaign('cmp-2', title: '福利二'),
        ),
      };
    };

    final accounts = AccountStore(storage: _MemStorage());
    await accounts.save(jwt: 'jwt-a', provider: 'bigmodel', identity: 'acc-a');
    await accounts.save(jwt: 'jwt-b', provider: 'bigmodel', identity: 'acc-b');

    final backend = _FakeBackend();
    final notifyService = NotificationService(backend: backend);
    await notifyService.init();
    await notifyStore.load();
    await welfareStore.load();

    var now = DateTime(2026, 12, 1, 10, 0);
    var notifyEnabled = true;

    final ctrl = WelfareCenterController(
      accountStore: accounts,
      notifyStore: welfareStore,
      startPlanClient: OfficialStartPlanDirectClient(
        httpGet: (_, _) async => const (statusCode: 200, body: '{"code":0,"data":{"plans":[],"balances":[]}}'),
      ),
      originProvider: () => server.origin,
      deviceMidProvider: () async => '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
      localeProvider: () => 'zh-CN',
      appVersionProvider: () async => '1.0.11-test',
      platformProvider: () => 'android',
      notifyServiceProvider: () => notifyService,
      notifyLedgerStoreProvider: () => notifyStore,
      notifyEnabledProvider: () => notifyEnabled,
      clock: () => now,
    );
    addTearDown(ctrl.dispose);

    // 开关关闭不发请求
    notifyEnabled = false;
    await ctrl.checkAllAccountsForNotification();
    expect(server.touchAuthHeaders, isEmpty);

    // 开启开关：合并发 1 条通知并落一条通知台账
    notifyEnabled = true;
    await ctrl.checkAllAccountsForNotification();
    expect(backend.shown, hasLength(1));
    expect(backend.shown.single.title, contains('2'));
    expect(
      notifyStore.recentLedger().where((e) => e.kind == 'welfareAvailable'),
      hasLength(1),
    );

    // 29 分钟内不再触发全账号拉取
    server.touchAuthHeaders.clear();
    now = now.add(const Duration(minutes: 29));
    await ctrl.checkAllAccountsForNotification();
    expect(server.touchAuthHeaders, isEmpty);

    // 31 分钟后若全空无未领，主动取消通知栏条目 900
    now = now.add(const Duration(minutes: 2));
    emptyTouch = true;
    await ctrl.checkAllAccountsForNotification();
    expect(
      backend.cancelled,
      contains(NotificationService.welfareNotificationId),
    );
  });

  test('未进入福利中心前多账号外部领取：号一领完保留 900，号二也处理后取消 900', () async {
    final dir = await Directory.systemTemp.createTemp('welfare_ctrl_4_');
    final welfareStore = WelfareNotifyStore(dir);
    addTearDown(() async {
      await welfareStore.close();
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    final accounts = AccountStore(storage: _MemStorage());
    final idA = await accounts.save(
      jwt: 'jwt-a',
      provider: 'bigmodel',
      identity: 'acc-a',
    );
    final idB = await accounts.save(
      jwt: 'jwt-b',
      provider: 'bigmodel',
      identity: 'acc-b',
    );

    final backend = _FakeBackend();
    final notifyService = NotificationService(backend: backend);
    await notifyService.init();
    await welfareStore.load();

    final now = DateTime(2026, 12, 1, 10, 0);
    welfareStore.recordNotified([
      WelfareClaimableCandidate(
        accountId: idA,
        accountDisplayName: '号一',
        campaignId: 'cmp-1',
        campaignTitle: '福利一',
      ),
      WelfareClaimableCandidate(
        accountId: idB,
        accountDisplayName: '号二',
        campaignId: 'cmp-2',
        campaignTitle: '福利二',
      ),
    ], now.millisecondsSinceEpoch);

    final ctrl = WelfareCenterController(
      accountStore: accounts,
      notifyStore: welfareStore,
      startPlanClient: OfficialStartPlanDirectClient(
        httpGet: (_, _) async => const (statusCode: 200, body: '{}'),
      ),
      originProvider: () => Uri.parse('https://zcode.z.ai'),
      deviceMidProvider: () async => '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
      localeProvider: () => 'zh-CN',
      appVersionProvider: () async => '1.0.11-test',
      platformProvider: () => 'android',
      notifyServiceProvider: () => notifyService,
      notifyEnabledProvider: () => true,
      clock: () => now,
    );
    addTearDown(ctrl.dispose);

    // 未打开福利中心（entries 为空）：首页先领完号一 -> 号二仍在通知台账待领，保留 900
    await ctrl.syncExternalClaim(idA, 'cmp-1');
    expect(backend.cancelled, isEmpty);

    // 号二随后也在外部忽略/领取 -> 全部解决，取消通知 900
    await ctrl.syncExternalDismiss(idB, 'cmp-2');
    expect(
      backend.cancelled,
      contains(NotificationService.welfareNotificationId),
    );
  });

  test('总开关真实回环：关闭态零请求，验证中关停中止提交且零 claim/confirm', () async {
    final dir = await Directory.systemTemp.createTemp('welfare_ctrl_pf7_');
    final welfareStore = WelfareNotifyStore(dir);
    addTearDown(() async {
      await welfareStore.close();
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final server = await _LoopbackMarketingServer.start();
    addTearDown(server.close);

    server.onTouch = (_) => {
      'Bearer jwt-a': (
        status: 200,
        body: _touchBodyWithCampaign('cmp-pf7', planId: 'plan-pf7'),
      ),
    };
    server.onClaim = (_, _, _) => const (
      status: 200,
      body: {
        'code': 0,
        'data': {
          'plan': {
            'entitlements': [
              {'entitlement_id': 'e1', 'show_name': 'GLM-5.3-Flash'},
            ],
          },
        },
      },
    );

    final accounts = AccountStore(storage: _MemStorage());
    final idA = await accounts.save(
      jwt: 'jwt-a',
      provider: 'bigmodel',
      identity: 'acc-a',
      setActive: true,
    );
    final backend = _FakeBackend();
    final notifyService = NotificationService(backend: backend);
    await notifyService.init();
    await welfareStore.load();

    var featureEnabled = false;
    var balanceHits = 0;
    final ctrl = WelfareCenterController(
      accountStore: accounts,
      notifyStore: welfareStore,
      startPlanClient: OfficialStartPlanDirectClient(
        httpGet: (_, _) async {
          balanceHits++;
          return const (
            statusCode: 200,
            body: '{"code":0,"data":{"plans":[],"balances":[]}}',
          );
        },
      ),
      originProvider: () => server.origin,
      deviceMidProvider: () async => '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
      localeProvider: () => 'zh-CN',
      appVersionProvider: () async => '1.0.11-test',
      platformProvider: () => 'android',
      notifyServiceProvider: () => notifyService,
      featureEnabledProvider: () => featureEnabled,
      notifyEnabledProvider: () => true,
      clock: () => DateTime(2026, 12, 1, 12, 0),
    );
    addTearDown(ctrl.dispose);

    // 1) 总开关关闭：refreshAll 与强制通知检查均零 HTTP 请求、零通知
    await ctrl.refreshAll(forceBalance: true);
    await ctrl.checkAllAccountsForNotification(force: true);
    expect(server.touchAuthHeaders, isEmpty);
    expect(balanceHits, 0);
    expect(backend.shown, isEmpty);
    expect(
      backend.cancelled,
      contains(NotificationService.welfareNotificationId),
    );

    // 2) 开启总开关后可正常拉取；验证码回调期间关闭总开关 -> 必须中止且零 claim/confirm
    featureEnabled = true;
    await ctrl.refreshAll(forceBalance: true);
    expect(server.touchAuthHeaders, hasLength(1));
    expect(balanceHits, 1);
    final delivery = ctrl.entries.single.delivery!;

    final outcome = await ctrl.claimForAccount(
      accountId: idA,
      expectedDelivery: delivery,
      captchaLauncher: (_) async {
        featureEnabled = false;
        ctrl.resetForDisabled();
        return const MarketingCaptchaProof(verifyParam: 'proof-late', region: 'cn');
      },
    );
    expect(outcome.success, isFalse);
    expect(outcome.cancelled, isTrue);
    expect(server.claimHits, 0, reason: '验证途中关闭总开关绝不得提交 claim');
    expect(server.actionConfirmHits, 0, reason: '中止后绝不得补报 confirm');
    expect(ctrl.entries, isEmpty);
  });
}
