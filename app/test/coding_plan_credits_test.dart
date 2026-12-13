import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/coding_plan_credits.dart';
import 'package:zpocket/core/usage_timezone.dart';
import 'package:zpocket/transport/channel_client.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/rpc_frame_transport.dart';

import 'local_time_text.dart';

/// 加油包只读契约：灰度、账号资格、请求载荷、余额口径与静默降级。
class _Call {
  final String channel;
  final String method;
  final List<Object?> args;
  _Call(this.channel, this.method, this.args);
}

class _Channel extends ChannelClient {
  _Channel() : super(sendBody: (_) {});
  final calls = <_Call>[];
  Map<String, dynamic> config = const {
    'codingPlanBoosterPack': {'bigmodel': true, 'zai': false, 'zai_cn': false},
  };
  Object? creditsError;
  Map<String, dynamic>? credits = const {
    'generatedAt': 1700000000000,
    'balance': {
      'remainingPercent': 37.25,
      'packageCount': 2,
      'nearestExpireTime': '2026-12-31T12:30:00+08:00',
    },
    'purchase': {
      'purchasable': true,
      'maxPurchaseNum': 3,
      'subscriptionVersion': 'V1',
      'hasProducts': true,
    },
  };

  @override
  Future<dynamic> call(
    String channel,
    String method,
    List<Object?> args, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    calls.add(_Call(channel, method, args));
    if (channel == Channels.clientConfig && method == 'getSnapshot') {
      return config;
    }
    if (channel == Channels.usageStats && method == 'getCodingPlanCredits') {
      final error = creditsError;
      if (error != null) throw error;
      return credits;
    }
    return const {};
  }
}

class _Bridge implements BridgeSession {
  final _Channel channel = _Channel();
  @override
  Map<String, dynamic>? get projectIntent => null;
  @override
  Map<String, dynamic>? get taskIntent => null;
  @override
  final ValueNotifier<String?> degraded = ValueNotifier(null);
  @override
  final ValueNotifier<int> recovered = ValueNotifier(0);
  @override
  Future<void> waitHealthy({
    Duration timeout = const Duration(seconds: 45),
  }) async {}
  @override
  Map<String, dynamic> get bridge => const {};
  @override
  RpcFrameTransport get transport => throw UnimplementedError();
  @override
  ChannelClient get channels => channel;
  @override
  String? get workspaceKey => 'ws-credits';
  @override
  String? get initialTaskId => null;
  @override
  ConversationTransport conversation(
    Map<String, dynamic> scope, {
    void Function(String line)? onLog,
  }) => throw UnimplementedError();
  @override
  void dispose() {}
}

Map<String, dynamic> _ent({bool valid = true}) => {
      'authenticated': valid,
      'provider': {'id': 'account:bigmodel-individual-coding-plan'},
      'subscription': {
        'details': [
          {'productName': 'Coding Pro'},
        ],
      },
    };

void main() {
  test('client-config 通道常量与官方 ServiceChannels.ClientConfig 一致', () {
    expect(Channels.clientConfig, 'client-config');
  });

  group('资格与灰度', () {
    test('个人套餐 provider 与家族识别；派生／Start／团队不查询', () {
      expect(
        isIndividualCodingPlanProvider('account:bigmodel-individual-coding-plan'),
        isTrue,
      );
      expect(
        isIndividualCodingPlanProvider('account:zai-start-plan'),
        isFalse,
      );
      expect(codingPlanFamilyOf('account:zai-individual-coding-plan'), 'zai');
      expect(codingPlanFamilyOf('custom:model'), isNull);
      expect(codingPlanCreditsEligible(_ent()), isTrue);
      expect(codingPlanCreditsEligible(_ent(valid: false)), isFalse);
      expect(
        codingPlanCreditsEligible({
          ..._ent(),
          'context': {'scope': 'team'},
        }),
        isFalse,
      );
      expect(
        codingPlanCreditsEligible({..._ent(), 'subscription': {'details': []}}),
        isFalse,
      );
    });

    test('每次读取配置都带 forceRefresh；失败不沿用旧灰度', () async {
      final bridge = _Bridge();
      expect(await codingPlanCreditsRolloutEnabled(bridge, 'bigmodel'), isTrue);
      expect(bridge.channel.calls.single.channel, Channels.clientConfig);
      expect(bridge.channel.calls.single.method, 'getSnapshot');
      expect(bridge.channel.calls.single.args.single, {'forceRefresh': true});

      expect(await codingPlanCreditsRolloutEnabled(bridge, 'zai'), isFalse);
      bridge.channel.config = const {};
      expect(await codingPlanCreditsRolloutEnabled(bridge, 'bigmodel'), isFalse);
    });

    test('读取载荷严格为 preferredProviderId+accountAccess；不直连业务接口', () async {
      final bridge = _Bridge();
      final result = await readCodingPlanCredits(
        bridge,
        preferredProviderId: 'account:bigmodel-individual-coding-plan',
        accountAccess: codingPlanScope(
          'bigmodel',
          'individual-coding-plan',
        )['accountAccess'] as Map<String, dynamic>,
        entitlement: _ent(),
      );
      expect(result, isNotNull);
      expect(bridge.channel.calls, hasLength(2));
      final call = bridge.channel.calls.last;
      expect(call.channel, Channels.usageStats);
      expect(call.method, 'getCodingPlanCredits');
      final payload = call.args.single as Map;
      expect(payload['preferredProviderId'], 'account:bigmodel-individual-coding-plan');
      expect(payload['accountAccess'], isA<Map>());
      expect(payload.keys.toSet(), {'preferredProviderId', 'accountAccess'});
    });

    test('旧桌面无方法、账号不符、换号：静默 null，不发第二次请求', () async {
      final bridge = _Bridge()
        ..channel.creditsError = StateError('coding_plan_credits_account_changed');
      final result = await readCodingPlanCredits(
        bridge,
        preferredProviderId: 'account:bigmodel-individual-coding-plan',
        accountAccess: const {},
        entitlement: _ent(),
      );
      expect(result, isNull);
      expect(bridge.channel.calls, hasLength(2));
    });

    test('灰度关闭或非个人档：零加油包 RPC', () async {
      final bridge = _Bridge();
      expect(
        await readCodingPlanCredits(
          bridge,
          preferredProviderId: 'account:bigmodel-start-plan',
          accountAccess: const {},
          entitlement: _ent(),
        ),
        isNull,
      );
      expect(bridge.channel.calls, isEmpty);
      bridge.channel.config = const {
        'codingPlanBoosterPack': {'bigmodel': false},
      };
      expect(
        await readCodingPlanCredits(
          bridge,
          preferredProviderId: 'account:bigmodel-individual-coding-plan',
          accountAccess: const {},
          entitlement: _ent(),
        ),
        isNull,
      );
      expect(bridge.channel.calls, hasLength(1));
    });
  });

  group('余额与到期', () {
    test('剩余比例不反转；无包与未知余额严格区分', () {
      final balance = codingPlanCreditsBalance(const {
        'balance': {'remainingPercent': 37.25, 'packageCount': 2},
      });
      expect(balance, isNotNull);
      expect(balance!.remainingPercent, 37.25);
      expect(balance.packageCount, 2);
      expect(
        codingPlanCreditsBalance(const {
          'balance': {'remainingPercent': null, 'packageCount': 0},
        })!.packageCount,
        0,
        reason: '0 包是已知余额，影响耗尽文案',
      );
      expect(
        codingPlanCreditsBalance(const {
          'balance': {'remainingPercent': null, 'packageCount': 2},
        }),
        isNull,
        reason: '有包但百分比未知不能冒充 0 或 100',
      );
      expect(
        hasUsableCodingPlanCredits(const {
          'balance': {'remainingPercent': 0, 'packageCount': 2},
        }),
        isFalse,
      );
      expect(
        hasUsableCodingPlanCredits(const {
          'balance': {'remainingPercent': 12, 'packageCount': 1},
        }),
        isTrue,
      );
    });

    test('到期时间到分钟；不可解析静默省略', () {
      expect(
        codingPlanCreditsExpiryText('2026-12-31T12:30:00+08:00'),
        localIsoMinuteText('2026-12-31T12:30:00+08:00'),
      );
      expect(codingPlanCreditsExpiryText(''), isNull);
      expect(codingPlanCreditsExpiryText('not-a-date'), isNull);
      expect(codingPlanCreditsExpiryText(-1), isNull);
    });
  });
}
