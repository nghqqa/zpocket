import 'dart:io' show InternetAddress, Platform;

/// 是否运行在 `flutter test` 环境（测试进程固定注入该环境变量）。
final bool runningUnderFlutterTest = Platform.environment.containsKey(
  'FLUTTER_TEST',
);

/// 直连官方服务的客户端（营销投放/福利领取、Start Plan 额度）在未注入假
/// 传输时，默认传输是否允许访问 [origin]：生产环境不受限；测试环境只放行
/// 回环地址（本机假服务），其余一律走零网络路径、按「网络不可达」失败。
///
/// 此前默认直连生产：测试里开启相关功能会带着测试凭据向生产端点发真实
/// 请求（有网机器=打生产；无网机器=异步错误无人接，CI 偶发红）。要测
/// HTTP 语义请注入假传输，或起本机回环服务。
bool directOriginAllowedByDefault(Uri origin) {
  if (!runningUnderFlutterTest) return true;
  final host = origin.host;
  return host == 'localhost' ||
      (InternetAddress.tryParse(host)?.isLoopback ?? false);
}
