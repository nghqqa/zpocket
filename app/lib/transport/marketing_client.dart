import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'dart:math';
import 'dart:typed_data';

import 'protocol_drift.dart';
import 'relay_v2.dart' show RelayV2AuthRequired, relayV2MaxHttpResponseBytes;

/// 官方营销投放/福利领取直连客户端（经对抗审查修复批全面
/// 收紧；手机端原生领取回到发布线）。
///
/// 契约出处（官方最新源码快照 3.18.2 源码，已核实到行；4.0.0/4.1.2/4.2.0 复核一致）：
/// - 投放查询：`GET /api/v1/marketing/touch?seq=N`，headers
///   `X-Device-Mid`(UUID)/`X-Client-Language`/`X-ZCode-App-Version`/
///   `Authorization`（可选——本应用只在有账号时拉取，故实现为必填）
///   （marketingTouchService.ts:42-47、query :53-54）。
///   信封 `{code:0, data:{server_time(秒), language, deliveries[]}}`；
///   单条坏投放丢弃不影响其余（marketingTouch.ts parseMarketingTouchResponse）；
///   deliveries>32 官方 zod max(32) 拒整个响应——同款拒绝不截断（:153）。
///   版本串上报 [MarketingApiClient.touchAppVersion]（服务端按客户端版本
///   门槛投放），不是本应用版本号。
/// - 行为上报：`POST /api/v1/marketing/touch/action`，body
///   `{campaign_id, action_type: confirm|cancel}`，成功=code=0（仅分析用）。
/// - 验证码配置：`GET /api/v1/client/configs?app_version=&platform=`，只读
///   公开配置；端点只接受桌面平台枚举，故查询参数用官方桌面取值（见
///   [verificationConfigAppVersion]／[verificationConfigPlatform]）。
/// - 领取：`POST /api/v1/zcode-plan/billing/claim`，body `{plan_id}`。
///   code=0 且 data.plan 在场=成功；1001-1005 终态失败；code 可为数字
///   字符串；失败文案在 `data.message`（服务端已翻译），成功在 `msg`。
/// - 反滥用层（request-security-edition）开源快照为空桩；部署版在
///   同一接缝接入阿里云验证码 2.0：proof 经
///   `X-Aliyun-Captcha-Verify-Param`/`-Region` 随 claim 提交。
/// - HTTP 栈对齐官方 readApiJson（apiJson.ts:74-95）：**非 2xx 一律失败**
///   （绝不据非 2xx 体判成功）；领取接口的非 2xx 读取业务信封只为归类
///   ——3007=验证被拒、其余 4xx 带信封=明确拒绝、其余=结果未知（官方
///   readResponseMessage 同款口径）；redirect:error（touch/action）=重
///   定向按传输失败。
///
/// 与 [RelayV2Api] 的关系：不复用其 `_request`——按端点组头的信封语义
/// 不同，且该类文档限定终端两只读调用。4MiB 上限沿用 relay 常量（官方
/// touch 理论极值可超此值，属客户端更严约束）；401 语义复用
/// [RelayV2AuthRequired]。
class MarketingApiClient {
  static const touchPath = '/api/v1/marketing/touch';
  static const touchActionPath = '/api/v1/marketing/touch/action';
  static const claimPath = '/api/v1/zcode-plan/billing/claim';
  static const clientConfigPath = '/api/v1/client/configs';

  /// 拉投放与领取请求上报的客户端版本串（设计定稿）。
  ///
  /// 服务端对营销投放设了客户端版本门槛：上报本应用版本号（`1.0.10-*`）
  /// 拉到 0 条，只有官方桌面客户端的版本串才投放（真机对照实证只认这一个
  /// 请求头）。不上报它，带门槛的投放在手机端完全不可见。领取请求同样
  /// 带它（真机验证成功的请求形态）。
  ///
  /// 维护：取值跟随官方桌面当前版本（4.0.0 真机实证可过，4.1.2 安装包
  /// 契约复核一致并已跟进；4.2.0 线上实测该串被投放与配置端点接受、
  /// 契约零变化——真机发包后复核福利投放与领取）；官方桌面大版本更新
  /// 后复核是否需要跟进，改值有测试钉住。
  static const touchAppVersion = '4.2.0';

  /// 验证码配置端点只接受桌面平台枚举（android 实测 400/code=3001，
  /// 2026-11-27 复测不变），这里只读公开 captcha 配置；领取请求的平台
  /// 仍照实上报。版本串取当前官方桌面版本（3.19.0 / 4.0.0 / 4.1.2 / 4.2.0
  /// 实测下发同一份 captcha 配置）。
  static const verificationConfigAppVersion = '4.2.0';
  static const verificationConfigPlatform = 'win32-x64';

  /// 官方端点来源（官方 `HTTP-Referer` 取值=端点 origin）。
  static const endpointOrigin = 'https://zcode.z.ai';

  /// 官方投放 deliveries 上限（marketingTouch.ts :153 z.array.max(32)——
  /// 超限整个信封非法，不截断）。
  static const maxDeliveries = 32;

  /// 官方 claim 终态错误码（MarketingTouchProvider.tsx:275）。
  static const terminalClaimCodes = {1001, 1002, 1003, 1004, 1005};

  /// 服务端失败文案截断（审查中-7：无长度契约，防撑爆卡面/SnackBar）。
  static const maxMessageLength = 300;

  /// 服务端业务码：本次验证码 proof 被拒（真机裸发与失效 proof 实测均
  /// 为 HTTP 400+该码）。
  static const captchaRejectedCode = 3007;

  final Uri origin;
  final Future<String?> Function() jwtProvider;

  /// 本机设备标识（官方 X-Device-Mid，UUID）——由调用方持久化生成后注入。
  final String deviceMid;

  /// 界面语言（官方 X-Client-Language，须为真实界面语言）。
  final String locale;

  /// 本应用版本号：只用于领取请求的 `User-Agent: ZCodePocket/<版本>`；
  /// `X-ZCode-App-Version` 上报的是 [touchAppVersion]。
  final String appVersion;

  /// 平台标识，照实上报系统名（`android`／`ios`；不伪称架构）。
  final String platform;

  /// 操作系统名（`Platform.operatingSystem`）与系统版本串——领取请求的
  /// `X-Os-Category`／`X-Os-Version`／`X-Title` 取值，照实上报。
  final String osName;
  final String osVersion;

  /// 设备 IANA 时区——领取请求的 `X-Client-Timezone`（取不到报 unknown）。
  final String clientTimezone;

  final Duration timeout;
  final void Function(String line)? onLog;

  io.HttpClient? _httpClient;
  io.HttpClient get _client =>
      _httpClient ??= (io.HttpClient()..connectionTimeout = timeout);

  /// 投放查询序号（官方 bootRequestSeq 语义：进程启动内单调递增——
  /// 模块级而非实例级；控制器每次拉取新建客户端实例，实例级会让 seq
  /// 恒归零失去防抖意义）。
  static int _touchSeq = 0;

  /// 请求号发生器（官方每个请求都带 `x-request-id`，UUID v4 形态）。
  static final Random _requestIdRandom = Random.secure();

  MarketingApiClient({
    required this.origin,
    required this.jwtProvider,
    required this.deviceMid,
    this.locale = 'zh-CN',
    this.appVersion = '0.0.0',
    this.platform = 'android',
    this.osName = 'android',
    this.osVersion = 'unknown',
    this.clientTimezone = 'unknown',
    this.timeout = const Duration(seconds: 15),
    this.onLog,
  });

  void close() {
    _httpClient?.close(force: true);
    _httpClient = null;
  }

  /// 拉取当前账号的营销投放快照。
  ///
  /// 抛 [RelayV2AuthRequired]（401/JWT 缺失）或 [MarketingUnavailable]；
  /// 单条坏投放只静默丢弃（官方同款），信封级缺失走协议哨兵后抛错。
  Future<MarketingTouchSnapshot> touch() async {
    final seq = _touchSeq++;
    final envelope = await _request('GET', touchPath, query: {'seq': '$seq'});
    final data = envelope['data'];
    if (envelope['code'] != 0 || data is! Map) {
      noteProtocolDrift('marketing.touch', envelope, ['code', 'data']);
      throw MarketingUnavailable(
        'touch 信封非 code=0/data 对象',
        retryable: envelope['code'] == 0,
      );
    }
    noteProtocolDrift('marketing.touch', data, const [
      'server_time',
      'language',
      'deliveries',
    ], onLog: onLog == null ? null : (line) => onLog?.call(line));
    final serverTime = data['server_time'];
    final rawDeliveries = data['deliveries'];
    // marketing-diag-1：真机无卡取证——成功路径也打响应摘要（原始
    // deliveries 截断 800 字符；无 PII，campaign/plan id 属服务端数据）。
    // ignore: avoid_print
    print(
      '[marketing] touch seq=$seq lang=${data['language']} '
      'deliveries=${rawDeliveries is List ? rawDeliveries.length : '非List'} '
      'raw=${_clip(rawDeliveries)}',
    );
    if (serverTime is! num || rawDeliveries is! List) {
      throw const MarketingUnavailable(
        'touch data 缺 server_time/deliveries',
        retryable: false,
      );
    }
    // 官方 z.array().max(32)：超限=整个信封非法（不静默截断——协议
    // 漂移信号必须上浮，审查）。
    if (rawDeliveries.length > maxDeliveries) {
      throw MarketingUnavailable(
        'touch deliveries ${rawDeliveries.length} 超官方上限 $maxDeliveries',
        retryable: false,
      );
    }
    // 官方 server_time 为秒（parseMarketingTouchResponse ×1000）。
    final deliveries = <MarketingDelivery>[];
    final positions = <String>{};
    var dropped = 0;
    for (final raw in rawDeliveries) {
      final parsed = _parseDelivery(raw);
      if (parsed == null) {
        dropped++;
        // ignore: avoid_print
        print('[marketing] 投放被拒收：${_clip(raw)}');
        continue;
      }
      // 官方按 resource_position 去重只留首条（positions Set）。
      if (!positions.add(parsed.position)) {
        dropped++;
        continue;
      }
      deliveries.add(parsed);
    }
    // ignore: avoid_print
    print('[marketing] touch 解析完成 保留=${deliveries.length} 丢弃=$dropped');
    return MarketingTouchSnapshot(
      serverTimeMs: (serverTime * 1000).round(),
      language: '${data['language'] ?? ''}',
      deliveries: deliveries,
    );
  }

  /// 读取部署版阿里云验证码配置。无效/关闭配置一律失败关闭，不能退回
  /// 裸 claim（部署版真机已实证裸请求返回 400/code=3007）。
  Future<MarketingCaptchaConfig> captchaConfig() async {
    final envelope = await _request(
      'GET',
      clientConfigPath,
      query: const {
        'app_version': verificationConfigAppVersion,
        'platform': verificationConfigPlatform,
      },
    );
    final data = envelope['data'];
    final configs = data is Map ? data['configs'] : null;
    final raw = configs is Map ? configs['captcha'] : null;
    if (envelope['code'] != 0 || raw is! Map || raw['enabled'] != true) {
      throw const MarketingUnavailable('captcha 配置缺失或未启用', retryable: false);
    }
    String read(String key) => '${raw[key] ?? ''}'.trim();
    final region = read('region');
    final prefix = read('prefix');
    final sceneId = read('sceneId');
    final valid = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
    if (!valid.hasMatch(region) ||
        !valid.hasMatch(prefix) ||
        !valid.hasMatch(sceneId)) {
      throw const MarketingUnavailable('captcha 配置字段无效', retryable: false);
    }
    return MarketingCaptchaConfig(
      region: region,
      prefix: prefix,
      sceneId: sceneId,
    );
  }

  /// 领取套餐。语义（审查 / + 本批 captcha 适配）：
  /// - 成功只在 2xx 且 code=0/data.plan 在场时成立；非 2xx 一律失败。
  ///   3007 抛 [MarketingCaptchaRejected] 供重新验证；其余 4xx 带业务
  ///   信封抛 [MarketingClaimRejected]（服务端明确拒绝，文案透传）；
  ///   其余非 2xx 抛 [MarketingUnavailable]，控制器按「结果未知」处理；
  /// - 发送前 JWT 缺失抛 [RelayV2AuthRequired]（→authRequired 引导重登）；
  /// - 已发出后收到 401 抛 [MarketingUnavailable]（→uncertain，官方口径：
  ///   submitted 后一切异常按 uncertain）。
  ///
  /// 请求头=真机 2026-11-27 验证成功的形态：验证头之外，还带齐官方客户端
  /// 每个请求都附带的来源信息（见 [_request] 的领取分支）——只带版本/平台
  /// 两个业务头的请求会被服务端以 3001 参数错误拒绝。
  Future<MarketingClaimResult> claim(
    String planId, {
    required String captchaVerifyParam,
    String? captchaRegion,
  }) async {
    final verifyParam = captchaVerifyParam.trim();
    if (verifyParam.isEmpty) {
      throw ArgumentError.value(
        captchaVerifyParam,
        'captchaVerifyParam',
        'claim 必须携带本次阿里云验证 proof',
      );
    }
    // 发送前凭据预检（区分 401 分类：缺失=authRequired、已发出=uncertain）。
    final jwt = await jwtProvider();
    if (jwt == null || jwt.isEmpty) throw const RelayV2AuthRequired();
    final region = captchaRegion?.trim() ?? '';
    final envelope = await _request(
      'POST',
      claimPath,
      body: {'plan_id': planId},
      extraHeaders: {
        'X-Aliyun-Captcha-Verify-Param': verifyParam,
        if (region.isNotEmpty) 'X-Aliyun-Captcha-Verify-Region': region,
      },
      onAuthRequired: () =>
          const MarketingUnavailable('claim 收到 401（已提交，结果未知）', retryable: true),
    );
    // 官方：code 缺失不推断成功；数字字符串需归一（"1001"/"0"）；
    // 整值 double（JSON 50.0）按整数接受（审查）。
    final rawCode = envelope['code'];
    final int code;
    if (rawCode is int) {
      code = rawCode;
    } else if (rawCode is num && rawCode == rawCode.roundToDouble()) {
      code = rawCode.toInt();
    } else if (rawCode is String && RegExp(r'^\d+$').hasMatch(rawCode)) {
      code = int.parse(rawCode);
    } else {
      noteProtocolDrift('marketing.claim', envelope, const [
        'code',
      ], onLog: onLog == null ? null : (line) => onLog?.call(line));
      code = -1;
    }
    final data = envelope['data'];
    final dataMap = data is Map ? data : null;
    final plan = dataMap?['plan'];
    final planMap = plan is Map ? plan : null;
    if (code != 0 || planMap == null) {
      return MarketingClaimResult(
        success: false,
        code: code,
        // 失败文案在 data.message（服务端已翻译）；缺失由 UI 本地兜底；
        // 无长度契约→截断（审查中-7）。
        message: _clipMessage(dataMap?['message']),
        terminal: terminalClaimCodes.contains(code),
        entitlements: const [],
      );
    }
    final entitlements = <MarketingClaimEntitlement>[];
    final rawEnt = planMap['entitlements'];
    if (rawEnt is List) {
      for (final e in rawEnt) {
        if (e is! Map) continue;
        final id = '${e['entitlement_id'] ?? ''}'.trim();
        if (id.isEmpty) continue;
        entitlements.add(
          MarketingClaimEntitlement(id, '${e['show_name'] ?? ''}'.trim()),
        );
      }
    }
    return MarketingClaimResult(
      success: true,
      code: code,
      message: _clipMessage(envelope['msg']),
      terminal: false,
      entitlements: entitlements,
    );
  }

  /// 行为上报（confirm/cancel）。非 0 视为失败——调用方 fire-and-forget，
  /// 失败仅记录，不影响领取结果。
  Future<void> reportAction(String campaignId, {required bool confirm}) async {
    final envelope = await _request(
      'POST',
      touchActionPath,
      body: {
        'campaign_id': campaignId,
        'action_type': confirm ? 'confirm' : 'cancel',
      },
    );
    if (envelope['code'] != 0) {
      throw MarketingUnavailable(
        'action 上报 code=${envelope['code']}',
        retryable: true,
      );
    }
  }

  /// 诊断打点截断（原始投放 JSON 片段）。
  static String _clip(dynamic raw) {
    final text = raw.toString();
    return text.length > 800 ? text.substring(0, 800) : text;
  }

  static String _clipMessage(dynamic raw) {
    if (raw is! String) return '';
    final trimmed = raw.trim();
    if (trimmed.length <= maxMessageLength) return trimmed;
    return '${trimmed.substring(0, maxMessageLength)}…';
  }

  Future<dynamic> _request(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
    Map<String, String>? extraHeaders,
    MarketingUnavailable Function()? onAuthRequired,
  }) async {
    final jwt = await jwtProvider();
    if (jwt == null || jwt.isEmpty) throw const RelayV2AuthRequired();
    final client = _client;
    io.HttpClientRequest? req;
    try {
      final target = query == null
          ? origin.replace(path: path)
          : origin.replace(path: path, queryParameters: query);
      req = await client.openUrl(method, target);
      if (jwt.isNotEmpty) {
        req.headers.set(io.HttpHeaders.authorizationHeader, 'Bearer $jwt');
      }
      if (body != null) {
        req.headers.set(io.HttpHeaders.contentTypeHeader, 'application/json');
      }
      // 按端点组头（审查 对齐官方）：
      // - touch：Device-Mid/Client-Language/App-Version
      //   （marketingTouchService.ts:42-47）；版本串=[touchAppVersion]。
      // - action：同上，但版本串仍是本应用版本号——该端点是否受版本门槛
      //   影响未实证，且卡面文案承诺「本会话内不再提醒」，不把关闭扩大成
      //   服务端级取消。
      // - client/configs：仅 Authorization 与查询参数（官方 :858-863）。
      // - claim：来源头见 [_setClaimSourceHeaders]。
      if (path == claimPath) {
        _setClaimSourceHeaders(req);
      } else if (path != clientConfigPath) {
        req.headers.set('X-Device-Mid', deviceMid);
        req.headers.set('X-Client-Language', locale);
        req.headers.set(
          'X-ZCode-App-Version',
          path == touchPath ? touchAppVersion : appVersion,
        );
      }
      extraHeaders?.forEach(req.headers.set);
      // 官方 touch/action redirect:"error"（:59/:80）→ 不跟随；claim
      // 官方默认跟随，本实现统一不跟随——claim 的 3xx 归 uncertain
      // （审查 ：语义等同「不可确认结果」，决策记录 留痕）。
      req.followRedirects = false;
      if (body != null) req.write(jsonEncode(body));
      final res = await req.close().timeout(timeout);
      if (res.statusCode == 401) {
        unawaited(res.drain<void>().catchError((_) {}));
        if (onAuthRequired != null) throw onAuthRequired();
        throw const RelayV2AuthRequired();
      }
      // 非 2xx 永远失败，即使体里带 code=0 也绝不进入成功路径。领取接口
      // 读取业务信封只为归类（官方 readResponseMessage 同款口径——非 ok
      // 时读出 error/message/msg 再抛）：code=3007=验证被拒可重新验证；
      // 其余 4xx 带信封=服务端明确拒绝（文案透传）；3xx/5xx/408/401/体
      // 不可读=结果未知。
      if (res.statusCode < 200 || res.statusCode >= 300) {
        if (path == claimPath) {
          final decoded = await _readClaimErrorBody(req, res, path);
          if (decoded != null) {
            final rejected = _claimRejection(res.statusCode, decoded);
            if (rejected != null) throw rejected;
          }
        } else {
          unawaited(res.drain<void>().catchError((_) {}));
        }
        throw MarketingUnavailable(
          'HTTP $path 状态 ${res.statusCode}',
          retryable: true,
        );
      }
      return await _readJsonObject(req, res, path);
    } on TimeoutException {
      req?.abort();
      throw MarketingUnavailable('HTTP $path 超时', retryable: true);
    } on io.SocketException catch (e) {
      throw MarketingUnavailable('HTTP $path 网络不可达: $e', retryable: true);
    } on io.HttpException catch (e) {
      throw MarketingUnavailable('HTTP $path 传输失败: $e', retryable: true);
    }
  }

  /// 领取请求的来源头——真机 2026-11-27 验证成功的形态。
  ///
  /// 官方客户端的 API 出口会给每个请求注入一组来源信息（nodeApiClient.ts
  /// 的 withZCodeEndpointHeaders → zcode-source-headers.ts）。本应用照实上报
  /// 自己的身份：平台、系统、系统版本、时区、语言、设备号都是本机真值，
  /// `User-Agent` 与 `X-Title` 是本应用名；版本串与 Referer 跟随官方客户端
  /// 取值（[touchAppVersion]／[endpointOrigin]）——实测只带版本/平台两个
  /// 业务头时服务端回 3001 参数错误。
  void _setClaimSourceHeaders(io.HttpClientRequest req) {
    final os = sanitizeMarketingHeaderValue(osName);
    req.headers.set(
      'User-Agent',
      'ZCodePocket/${sanitizeMarketingHeaderValue(appVersion)}',
    );
    req.headers.set('HTTP-Referer', endpointOrigin);
    req.headers.set('X-Title', 'ZCodePocket@$os');
    req.headers.set('X-ZCode-App-Version', touchAppVersion);
    req.headers.set('X-Platform', sanitizeMarketingHeaderValue(platform));
    req.headers.set('X-Client-Language', locale);
    req.headers.set(
      'X-Client-Timezone',
      sanitizeMarketingHeaderValue(clientTimezone),
    );
    req.headers.set('X-Os-Category', os);
    req.headers.set('X-Os-Version', sanitizeMarketingHeaderValue(osVersion));
    req.headers.set('X-Device-Mid', deviceMid);
    req.headers.set('x-request-id', _newRequestId());
  }

  static String _newRequestId() {
    final bytes = List<int>.generate(16, (_) => _requestIdRandom.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  /// 领取非 2xx 的业务信封读取（best-effort）：体超时/超限/非 JSON 一律
  /// 返回 null（归结果未知），不把「读不到原因」升级成别的失败形态。
  Future<Map?> _readClaimErrorBody(
    io.HttpClientRequest req,
    io.HttpClientResponse res,
    String path,
  ) async {
    try {
      return await _readJsonObject(req, res, path);
    } on MarketingUnavailable {
      return null;
    }
  }

  /// 领取非 2xx 的业务信封归类；null=不构成「服务端明确拒绝」（3xx/5xx/
  /// 408——请求是否送达不可知，调用方按结果未知处理）。
  static MarketingClaimRejected? _claimRejection(int status, Map decoded) {
    if (status < 400 || status >= 500 || status == 408) return null;
    final rawCode = decoded['code'];
    final int code;
    if (rawCode is int) {
      code = rawCode;
    } else if (rawCode is num && rawCode == rawCode.roundToDouble()) {
      code = rawCode.toInt();
    } else if (rawCode is String && RegExp(r'^\d+$').hasMatch(rawCode)) {
      code = int.parse(rawCode);
    } else {
      code = -1;
    }
    final data = decoded['data'];
    final message = _clipMessage(
      data is Map && data['message'] is String
          ? data['message']
          : decoded['msg'] ??
                decoded['message'] ??
                decoded['error'] ??
                decoded['detail'],
    );
    if (code == captchaRejectedCode) {
      return MarketingCaptchaRejected(message, httpStatus: status);
    }
    return MarketingClaimRejected(
      httpStatus: status,
      code: code,
      message: message,
    );
  }

  /// 有界 JSON 体读取（成功响应与 claim 非 2xx 归类共用）。
  /// body 收集整体限时，回完头后停 body 不得把 claiming 永久锁住。
  Future<Map> _readJsonObject(
    io.HttpClientRequest req,
    io.HttpClientResponse res,
    String path,
  ) async {
    final bodyBytes = BytesBuilder(copy: false);
    try {
      await (() async {
        await for (final chunk in res) {
          bodyBytes.add(chunk);
          if (bodyBytes.length > relayV2MaxHttpResponseBytes) {
            throw MarketingUnavailable(
              'HTTP $path 响应体超 '
              '${relayV2MaxHttpResponseBytes ~/ (1024 * 1024)}MiB 上限',
              retryable: false,
            );
          }
        }
      })().timeout(timeout);
    } on TimeoutException {
      req.abort();
      throw MarketingUnavailable('HTTP $path 响应体超时', retryable: true);
    }
    final text = utf8.decode(bodyBytes.takeBytes(), allowMalformed: true);
    if (text.isEmpty) {
      throw MarketingUnavailable('HTTP $path 空响应体', retryable: false);
    }
    final dynamic decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw MarketingUnavailable('HTTP $path 响应非合法 JSON', retryable: false);
    }
    if (decoded is! Map) {
      throw MarketingUnavailable('HTTP $path 响应非 JSON 对象', retryable: false);
    }
    return decoded;
  }
}

/// 营销接口不可用（网络/服务端）。`retryable=false` 表示重试无意义
/// （体超限/空响应/超限 deliveries 等）；claim 语境下任何失败都可能已
/// 送达服务端，由控制器按「结果未知」处理（见 [MarketingApiClient.claim]）。
class MarketingUnavailable implements Exception {
  final String message;
  final bool retryable;
  const MarketingUnavailable(this.message, {this.retryable = true});
  @override
  String toString() => 'MarketingUnavailable($message, retryable=$retryable)';
}

/// 领取请求被服务端明确拒绝（4xx 且读到业务信封）。请求未成功；
/// [code] 为服务端业务码（读不到为 -1），[message] 为服务端文案（可空）。
class MarketingClaimRejected extends MarketingUnavailable {
  final int httpStatus;
  final int code;
  const MarketingClaimRejected({
    required this.httpStatus,
    required this.code,
    required String message,
  }) : super(message, retryable: true);
}

/// 服务端明确拒绝本次验证码 proof（4xx/code=3007）。请求未成功；
/// 用户可重新取得一份新 proof，客户端不得自动重放旧 proof。
class MarketingCaptchaRejected extends MarketingClaimRejected {
  // httpStatus 需要默认值（历史夹具与 3007 的常见形态均为 400），super
  // 参数不能带默认值，故显式转发。
  // ignore: use_super_parameters
  const MarketingCaptchaRejected(
    String message, {
    int httpStatus = 400,
  }) : super(
         httpStatus: httpStatus,
         code: MarketingApiClient.captchaRejectedCode,
         message: message,
       );
}

/// 阿里云验证码 2.0 的运行时配置（只含公开 SDK 参数，不含账号凭据）。
class MarketingCaptchaConfig {
  final String region;
  final String prefix;
  final String sceneId;
  const MarketingCaptchaConfig({
    required this.region,
    required this.prefix,
    required this.sceneId,
  });
}

/// 一次验证产生的一次性证明。不得写入日志或跨次领取复用。
class MarketingCaptchaProof {
  final String verifyParam;
  final String region;
  const MarketingCaptchaProof({
    required this.verifyParam,
    required this.region,
  });
}

/// 领取结果：code=0 且 data.plan 在场=成功；terminal=官方终态码
/// （1001-1005，重试无意义）；message 为服务端已翻译文案（≤300 字符，
/// 可能为空，UI 需本地兜底）。
class MarketingClaimResult {
  final bool success;
  final int code;
  final String message;
  final bool terminal;
  final List<MarketingClaimEntitlement> entitlements;
  const MarketingClaimResult({
    required this.success,
    required this.code,
    required this.message,
    required this.terminal,
    required this.entitlements,
  });
}

class MarketingClaimEntitlement {
  final String entitlementId;
  final String showName;
  const MarketingClaimEntitlement(this.entitlementId, this.showName);
}

/// 一条营销投放的手机侧投影（v1 只保留领取动作所需的字段）。
///
/// 官方 banner/popup 双形态在此收敛：position 保留原值仅供诊断；图片
/// 资产（banner.background / popup.hero 的 image 变体）统一为
/// [image]/[darkImage]，video/bundle 变体不取（文字卡兜底）。
///
/// [buttonText] 与 [claimPlanId] **取自同一个 claim 按钮**（审查 ：
/// 官方每按钮自带 text+action，跨按钮拼接会出现「文案说了解详情、
/// 点击却领取」）——claim 按钮文本为空时 buttonText=null（UI 用本地
/// 回退文案并可翻译，服务端文案保持原文）。
class MarketingDelivery {
  final String campaignId;
  final int priority;
  final String position; // 'banner' | 'popup'
  final String? title; // popup.title（plaintext）；banner 无结构化标题
  final String? description; // popup.description（plaintext）
  final MarketingAsset? image;
  final MarketingAsset? darkImage;
  final String? buttonText; // claim 按钮自身的纯文本（空=缺失）
  final String? claimPlanId; // claim 按钮的 plan_id
  const MarketingDelivery({
    required this.campaignId,
    required this.priority,
    required this.position,
    this.title,
    this.description,
    this.image,
    this.darkImage,
    this.buttonText,
    this.claimPlanId,
  });

  /// 是否可作为领取卡展示（v1 范围=带 claim 按钮的投放）。
  bool get claimable => claimPlanId != null && claimPlanId!.isNotEmpty;
}

class MarketingAsset {
  final Uri src;
  final String sha256;
  const MarketingAsset(this.src, this.sha256);
}

class MarketingTouchSnapshot {
  /// 服务端时间（毫秒；官方 server_time 为秒，解析时已 ×1000）。
  final int serverTimeMs;
  final String language;
  final List<MarketingDelivery> deliveries;
  const MarketingTouchSnapshot({
    required this.serverTimeMs,
    required this.language,
    required this.deliveries,
  });
}

/// 解析单条投放；不合法返回 null（官方 safeParse 丢弃语义）。
/// 校验口径对齐 marketingTouch.ts 的 zod（审查 M2/M3// 收紧）：
/// - campaign_id 1-128、priority 0-100（整值 double 归一为 int）；
/// - banner：≤2 按钮且 close ≤1 且**非 close ≤1**（官方 refine :136-140）、
/// background 放宽为可缺省（官方必填；文字卡兜底属有意放宽，决策记录 留痕）；
/// - popup：title/description/buttons(≤4) 必在场；
/// - 按钮动作 claim_zcode_plan 须带 plan_id；action.type 必须是官方五类
///   之一（close/open_url/claim_zcode_plan/navigate/copy_text），否则整条
///   丢弃（防未知动作静默执行领取语义）；
/// - text.content 必须是 String 且 ≤20000；
/// - asset src ≤4096、禁 userinfo、host 非空（官方 :6-18）。
MarketingDelivery? _parseDelivery(dynamic raw) {
  if (raw is! Map) return null;
  final campaignId = '${raw['campaign_id'] ?? ''}'.trim();
  if (campaignId.isEmpty || campaignId.length > 128) return null;
  final priority = _asInt(raw['priority']);
  if (priority == null || priority < 0 || priority > 100) return null;
  final position = '${raw['resource_position'] ?? ''}';
  final Map? shape;
  switch (position) {
    case 'banner':
      shape = raw['banner'] is Map ? raw['banner'] as Map : null;
    case 'popup':
      shape = raw['popup'] is Map ? raw['popup'] as Map : null;
    default:
      return null;
  }
  if (shape == null) return null;

  final rawButtons = shape['buttons'];
  if (rawButtons is! List ||
      rawButtons.length > (position == 'banner' ? 2 : 4)) {
    return null;
  }
  String? buttonText;
  String? claimPlanId;
  var closeButtons = 0;
  var nonCloseButtons = 0;
  for (final b in rawButtons) {
    if (b is! Map) return null;
    final action = b['action'];
    final type = action is Map ? '${action['type']}' : '';
    final text = b['text'];
    // 官方按钮 text 对象必在场（close 也一样，:80-86）。
    if (text is! Map) return null;
    final content = text['content'];
    if (content is! String || content.length > 20000) return null;
    if (type == 'close') {
      closeButtons++;
      if (closeButtons > 1) return null;
      continue;
    }
    nonCloseButtons++;
    // 官方 banner refine：非 close 按钮至多 1 个（:136-140）——popup
    // 允许至多 4 个但 v1 单卡只消费 claim 按钮。
    if (position == 'banner' && nonCloseButtons > 1) return null;
    // 未知动作类型整条丢弃（官方 zod 判别联合只认五类）。
    const knownActions = {
      'open_url',
      'claim_zcode_plan',
      'navigate',
      'copy_text',
    };
    if (!knownActions.contains(type)) return null;
    if (type == 'claim_zcode_plan') {
      final args = action!['args'];
      final planId = args is Map ? '${args['plan_id'] ?? ''}'.trim() : '';
      if (planId.isEmpty || planId.length > 128) return null;
      // 文案与动作绑定同一按钮——claim 按钮自己的 text。
      final trimmed = content.trim();
      buttonText = trimmed.isEmpty ? null : trimmed;
      claimPlanId = planId;
    }
  }

  String? title;
  String? description;
  if (position == 'popup') {
    final t = shape['title'];
    final d = shape['description'];
    if (t is! Map || d is! Map) return null;
    // 官方 zod：content 必须 String——非字符串/非 Map 整条拒收（不是
    // 降级为缺失）。
    final tContent = t['content'];
    final dContent = d['content'];
    if (tContent is! String || dContent is! String) return null;
    title = _plainText(t);
    description = _plainText(d);
  }
  final visual = position == 'banner' ? shape['background'] : shape['hero'];
  MarketingAsset? image;
  MarketingAsset? darkImage;
  if (visual is Map && visual['type'] == 'image') {
    final img = visual['image'];
    if (img is Map) {
      image = _parseAsset(img['default']);
      darkImage = _parseAsset(img['dark']);
    }
  }
  return MarketingDelivery(
    campaignId: campaignId,
    priority: priority,
    position: position,
    title: title,
    description: description,
    image: image,
    darkImage: darkImage,
    buttonText: buttonText,
    claimPlanId: claimPlanId,
  );
}

/// 请求头取值归一：只允许可打印 ASCII（官方 normalizeZCodeSourceHeaderValue
/// 同款口径——系统版本串可能带非 ASCII，Dart HTTP 客户端对非法头值直接
/// 抛错会让领取失败），空值回 unknown，超长截断到 128。
String sanitizeMarketingHeaderValue(String raw) {
  final cleaned = raw.replaceAll(RegExp(r'[^\x20-\x7e]'), '').trim();
  if (cleaned.isEmpty) return 'unknown';
  return cleaned.length > 128 ? cleaned.substring(0, 128) : cleaned;
}

/// JSON 整数值宽容归一：int 直取；整值 double（50.0）取整（审查 ——
/// Go/Python 序列化端常见形态，官方 z.number().int() 接受）。
int? _asInt(dynamic raw) {
  if (raw is int) return raw;
  if (raw is num && raw == raw.roundToDouble()) return raw.toInt();
  return null;
}

/// plaintext 文本投影：html/markdown 原文保留（UI 按纯文本渲染），
/// 超长截断（官方上限 20000 字符）。
String? _plainText(Map text) {
  final content = text['content'];
  if (content is! String || content.isEmpty) return null;
  return content.length > 20000 ? content.substring(0, 20000) : content;
}

MarketingAsset? _parseAsset(dynamic raw) {
  if (raw is! Map) return null;
  final srcRaw = raw['src'];
  if (srcRaw is! String || srcRaw.isEmpty || srcRaw.length > 4096) {
    return null;
  }
  final src = Uri.tryParse(srcRaw);
  if (src == null ||
      !(src.scheme == 'https' || src.scheme == 'http') ||
      src.userInfo.isNotEmpty ||
      src.host.isEmpty) {
    return null;
  }
  final sha = '${raw['sha256'] ?? ''}';
  if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(sha)) return null;
  return MarketingAsset(src, sha);
}
