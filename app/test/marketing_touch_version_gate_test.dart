// 手机端原生领取福利：用一台「严格的」
// 回环服务端把真机对照出的服务端规则钉死——
// - 拉投放只对官方桌面客户端版本串投放（自有版本号=0 条）；
// - 领取只接受「验证头＋完整来源头」的请求，否则 400/3001 参数错误。
// 本文件只放真实网络用例，且不得加入 testWidgets：测试绑定一旦初始化，
// 整个文件里的 HttpClient 都会被换成恒回 400 的假客户端。
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/official_account_quota.dart'
    show kOfficialStartPlanBalanceUri;
import 'package:zpocket/state/marketing_controller.dart';
import 'package:zpocket/transport/marketing_client.dart';

/// 按请求头分流的回环服务端（模拟服务端规则）。
class _StrictServer {
  _StrictServer({this.gate = '4.2.0'});

  /// 拉投放的版本门槛。
  final String gate;
  final touchVersions = <String?>[];
  final claimHeaders = <Map<String, String>>[];
  late Uri origin;

  static Future<_StrictServer> start({String gate = '4.2.0'}) async {
    final self = _StrictServer(gate: gate);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) async {
      await utf8.decoder.bind(req).drain();
      final headers = <String, String>{};
      req.headers.forEach((k, v) => headers[k.toLowerCase()] = v.join(', '));
      var status = 200;
      Map<String, dynamic> payload;
      switch (req.uri.path) {
        case '/api/v1/marketing/touch':
          self.touchVersions.add(headers['x-zcode-app-version']);
          payload = {
            'code': 0,
            'data': {
              'server_time': 1760000000,
              'language': 'zh-CN',
              'deliveries': [
                if (headers['x-zcode-app-version'] == self.gate)
                  {
                    'campaign_id': 'cmp-weekend',
                    'priority': 50,
                    'resource_position': 'banner',
                    'banner': {
                      'buttons': [
                        {
                          'text': {'format': 'plaintext', 'content': ''},
                          'action': {
                            'type': 'claim_zcode_plan',
                            'args': {'plan_id': 'plan-weekend'},
                          },
                        },
                      ],
                    },
                  },
              ],
            },
          };
        case '/api/v1/client/configs':
          payload = {
            'code': 0,
            'data': {
              'configs': {
                'captcha': {
                  'enabled': true,
                  'prefix': 'no8xfe',
                  'region': 'cn',
                  'sceneId': '11xygtvd',
                  'skip_model_request': true,
                },
              },
            },
          };
        case '/api/v1/zcode-plan/billing/claim':
          self.claimHeaders.add(headers);
          if (_acceptedClaim(headers)) {
            payload = {
              'code': 0,
              'msg': 'ok',
              'data': {
                'plan': {
                  'user_plan_id': 'upl-1',
                  'plan_id': 'plan-weekend',
                  'status': 'active',
                  'entitlements': [
                    {
                      'entitlement_id': 'ent-1',
                      'show_name': 'GLM-5.3-Flash',
                    },
                  ],
                },
              },
            };
          } else {
            status = 400;
            payload = {'code': 3001, 'msg': 'parameter error'};
          }
        case '/api/v1/marketing/touch/action':
          payload = {'code': 0};
        default:
          status = 404;
          payload = {'code': 404};
      }
      req.response.statusCode = status;
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode(payload));
      await req.response.close();
    });
    self.origin = Uri.parse('http://127.0.0.1:${server.port}');
    return self;
  }

  /// 领取受理条件：验证头在场＋来源头齐全＋平台照实。
  static bool _acceptedClaim(Map<String, String> h) =>
      h['x-aliyun-captcha-verify-param'] == 'proof-test' &&
      h['x-aliyun-captcha-verify-region'] == 'cn' &&
      h['x-zcode-app-version'] == '4.2.0' &&
      h['x-platform'] == 'android' &&
      (h['user-agent'] ?? '').startsWith('ZCodePocket/') &&
      (h['x-title'] ?? '').startsWith('ZCodePocket@') &&
      h.containsKey('x-device-mid') &&
      h.containsKey('x-client-timezone') &&
      h.containsKey('x-os-category') &&
      h.containsKey('x-os-version') &&
      h.containsKey('x-client-language') &&
      h.containsKey('x-request-id') &&
      h.containsKey('http-referer');
}

MarketingController _controller(Uri origin) => MarketingController(
  accountIdProvider: () async => 'acc-1',
  jwtProvider: (id) async => 'jwt-$id',
  deviceMidProvider: () async => '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
  localeProvider: () => 'zh-CN',
  appVersionProvider: () async => '1.0.10-test',
  platformProvider: () => 'android',
  originProvider: () => origin,
  osNameProvider: () => 'android',
  osVersionProvider: () async => 'Linux 6.1.75-android14-11',
  clientTimezoneProvider: () async => 'Asia/Shanghai',
);


const _proof = MarketingCaptchaProof(verifyParam: 'proof-test', region: 'cn');

void main() {
  test('版本串常量=官方桌面当前版本（改值须经官方版本复核）', () {
    expect(MarketingApiClient.touchAppVersion, '4.2.0');
  });

  test('直连三处版本串一起跟：验证码配置、Start Plan 余额端点', () {
    // 官方桌面 4.2.0 发布（2026-12-07）：线上实测该串被 /remote/v4/ 与
    // client/configs 接受、两版配置全等，直连源码零变化。三处必须同跟，
    // 否则同一应用对不同官方端点报两个桌面版本。
    expect(MarketingApiClient.verificationConfigAppVersion, '4.2.0');
    expect(kOfficialStartPlanBalanceUri.queryParameters['app_version'], '4.2.0');
  });

  test('带版本门槛的投放：拉得到卡；点领取→验证→领取成功收卡', () async {
    final server = await _StrictServer.start();
    final c = _controller(server.origin);
    await c.pull();
    expect(
      c.card?.delivery.campaignId,
      'cmp-weekend',
      reason: '服务端只对官方桌面版本串投放——手机端须上报它才看得到卡',
    );
    expect(server.touchVersions, ['4.2.0']);

    await c.claim(captchaLauncher: (config) async {
      expect(config.sceneId, '11xygtvd');
      return _proof;
    });
    expect(server.claimHeaders, hasLength(1), reason: '领取只提交一次');
    final h = server.claimHeaders.single;
    expect(h['x-platform'], 'android', reason: '平台照实上报');
    expect(h['user-agent'], 'ZCodePocket/1.0.10-test');
    expect(h['x-title'], 'ZCodePocket@android');
    expect(h['x-os-version'], 'android Linux 6.1.75-android14-11');
    expect(h['x-client-timezone'], 'Asia/Shanghai');
    expect(h['x-zcode-app-version'], '4.2.0');
    expect(c.card, isNull, reason: '领取成功后收卡');
    expect(c.lastClaimedNames, ['GLM-5.3-Flash']);
    expect(c.claiming, isFalse);
  });

  test('设备事实读不到：来源头回 unknown，领取照常提交', () async {
    final server = await _StrictServer.start();
    final c = MarketingController(
      accountIdProvider: () async => 'acc-1',
      jwtProvider: (id) async => 'jwt-$id',
      deviceMidProvider: () async => 'mid',
      localeProvider: () => 'zh-CN',
      appVersionProvider: () async => '1.0.10-test',
      platformProvider: () => 'android',
      originProvider: () => server.origin,
      osVersionProvider: () async => throw StateError('boom'),
    );
    await c.pull();
    await c.claim(captchaLauncher: (config) async => _proof);
    final h = server.claimHeaders.single;
    expect(h['x-os-category'], 'unknown');
    expect(h['x-os-version'], 'unknown unknown');
    expect(h['x-client-timezone'], 'unknown');
    expect(c.card, isNull, reason: '设备事实缺失不得让领取失败');
  });

  test('门槛高于上报版本时不出卡、不报错（投放因活动而异）', () async {
    final server = await _StrictServer.start(gate: '9.9.9');
    final c = _controller(server.origin);
    await c.pull();
    expect(c.card, isNull);
    expect(c.errorKind, isNull);
    expect(c.pulling, isFalse);
    expect(server.claimHeaders, isEmpty);
  });
}
