import '../transport/marketing_client.dart';

export '../core/test_network_policy.dart'
    show directOriginAllowedByDefault;

/// 默认传输被测试网络策略拦下时的零网络客户端：所有请求按「暂不可用」
/// 失败——领取卡/福利中心据此走与断网相同的已处理路径（不出卡、不报错）。
class OfflineMarketingApiClient extends MarketingApiClient {
  OfflineMarketingApiClient()
    : super(
        origin: Uri.parse('https://offline.invalid'),
        jwtProvider: () async => null,
        deviceMid: 'offline',
      );

  static const _unavailable = MarketingUnavailable(
    '测试环境默认传输只放行回环地址：未注入假客户端，不访问官方服务',
  );

  Never _fail() => throw _unavailable;

  @override
  Future<MarketingTouchSnapshot> touch() async => _fail();

  @override
  Future<MarketingCaptchaConfig> captchaConfig() async => _fail();

  @override
  Future<MarketingClaimResult> claim(
    String planId, {
    required String captchaVerifyParam,
    String? captchaRegion,
  }) async => _fail();

  @override
  Future<void> reportAction(String campaignId, {required bool confirm}) async =>
      _fail();
}
