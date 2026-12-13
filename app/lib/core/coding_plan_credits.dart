import '../transport/channel_client.dart' show Channels;
import '../transport/companion_client.dart' show BridgeSession;
import 'payload_guard.dart';

/// 加油包只读数据（官方桌面 4.2.0 `usage-stats.getCodingPlanCredits`）。
///
/// 手机只走桌面桥 RPC，不接触平台登录 token，也不直连业务接口。灰度由
/// 桌面端 `client-config.getSnapshot` 判定；旧桌面没有这两个方法时整个
/// 功能静默缺席，不展示错误、不刷错误请求。
const Set<String> _individualProviderIds = {
  'account:zai-individual-coding-plan',
  'account:bigmodel-individual-coding-plan',
};

bool isIndividualCodingPlanProvider(String? providerId) =>
    _individualProviderIds.contains(providerId);

/// 官方 Coding Plan provider id 中的家族；非官方／派生 id 返回 null。
String? codingPlanFamilyOf(String? providerId) {
  if (providerId == null) return null;
  for (final family in const ['bigmodel', 'zai', 'zai_cn']) {
    if (providerId.startsWith('account:$family-')) return family;
  }
  return null;
}

/// 非空才算「账号有有效的个人套餐」，与官方 useV4SessionQuotaBanner
/// 的 enabled 判定一致。
bool codingPlanCreditsEligible(Map<String, dynamic>? snapshot) {
  if (snapshot == null) return false;
  if (snapshot['authenticated'] != true) return false;
  if ('${snapshot['unavailableReason'] ?? ''}'.isNotEmpty) return false;
  final context = snapshot['context'];
  if (context is Map && '${context['scope']}' == 'team') return false;
  final subscription = snapshot['subscription'];
  final details = subscription is Map ? subscription['details'] : null;
  return details is List && details.isNotEmpty;
}

/// 每次进入页面强制刷新配置；读取失败一律视为关闭，不沿用旧开关。
Future<bool> codingPlanCreditsRolloutEnabled(
  BridgeSession bridge,
  String family,
) async {
  try {
    final res = await bridge.channels.call(
      Channels.clientConfig,
      'getSnapshot',
      [
        {'forceRefresh': true},
      ],
      timeout: const Duration(seconds: 12),
    ).timeout(const Duration(seconds: 12));
    if (res is! Map) return false;
    final packs = res['codingPlanBoosterPack'];
    return packs is Map && packs[family] == true;
  } catch (_) {
    // 旧桌面没有 client-config 服务／方法时同样落到关闭，不在 UI 报协议错误。
    return false;
  }
}

/// 余量查询失败返回 null。灰度关闭、账号不符合、换号期间都不出卡片。
Future<Map<String, dynamic>?> readCodingPlanCredits(
  BridgeSession bridge, {
  required String preferredProviderId,
  required Map<String, dynamic> accountAccess,
  required Map<String, dynamic>? entitlement,
}) async {
  if (!isIndividualCodingPlanProvider(preferredProviderId) ||
      !codingPlanCreditsEligible(entitlement)) {
    return null;
  }
  final family = codingPlanFamilyOf(preferredProviderId);
  if (family == null) return null;
  if (!await codingPlanCreditsRolloutEnabled(bridge, family)) return null;
  try {
    final res = await bridge.channels.call(
      Channels.usageStats,
      'getCodingPlanCredits',
      [
        {
          'preferredProviderId': preferredProviderId,
          'accountAccess': accountAccess,
        },
      ],
      timeout: const Duration(seconds: 20),
    ).timeout(const Duration(seconds: 12));
    return res is Map ? res.cast<String, dynamic>() : null;
  } catch (_) {
    return null;
  }
}

/// balance 的剩余百分比是 0..100 的剩余，不是已用。packageCount=0 也是
/// 一种已知余额（用于会话耗尽横幅「可加购／等待重置」文案）。
({double? remainingPercent, int packageCount, Object? nearestExpireTime})?
    codingPlanCreditsBalance(Map<String, dynamic>? credits) {
  final balance = credits?['balance'];
  if (balance is! Map) return null;
  final count = intOf(balance['packageCount']);
  if (count == null || count < 0) return null;
  final percent = numOf(balance['remainingPercent']);
  if (count > 0 && percent == null) return null;
  return (
    remainingPercent: percent?.clamp(0.0, 100.0).toDouble(),
    packageCount: count,
    nearestExpireTime: balance['nearestExpireTime'],
  );
}

bool codingPlanCreditsBalanceKnown(Map<String, dynamic>? credits) =>
    codingPlanCreditsBalance(credits) != null;

bool hasUsableCodingPlanCredits(Map<String, dynamic>? credits) {
  final balance = codingPlanCreditsBalance(credits);
  return balance != null &&
      balance.packageCount > 0 &&
      (balance.remainingPercent ?? 0) > 0;
}

/// 到期时间可能是 epoch 毫秒／秒或 ISO 字符串；不可解析时不显示，不抛错。
String? codingPlanCreditsExpiryText(Object? raw) {
  if (raw == null) return null;
  if (raw is String && raw.trim().isEmpty) return null;
  DateTime? time;
  if (raw is num) {
    final ms = raw > 100000000000 ? raw.toInt() : (raw * 1000).toInt();
    if (ms < 0 || ms > 8640000000000000) return null;
    time = DateTime.fromMillisecondsSinceEpoch(ms);
  } else if (raw is String) {
    time = DateTime.tryParse(raw);
  }
  if (time == null) return null;
  final local = time.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}
