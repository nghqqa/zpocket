import '../transport/z_transport.dart';
import 'desktop_target.dart';
import 'link_phase.dart';

/// 同账号在首页并发保活汇总的在线电脑上限（含当前主电脑）。
/// 控制并发 WSS 心跳与目录订阅的耗电边界；其余在线电脑仍可从
/// 电脑列表或连线图即时切换激活。
const int kMaxHomeLiveComputers = 3;

bool _sameAccount(AccountV2Profile profile, String activeAccountId) =>
    (profile.accountId ?? activeAccountId) == activeAccountId;

bool _isOnlineCandidate({
  required DeviceProfile profile,
  required DesktopOverview? overview,
  required LinkPhase Function(DeviceProfile profile) phaseOf,
}) {
  final loc = overview?.bySid[profile.deviceSid];
  if (loc != null) {
    // 设备清单已明确给出结论：仅 onlineBound 允许进汇总池，offline /
    // movedToAccount / reregistered / ambiguous 均不得自动拉起后台连线。
    return loc.kind == DesktopTargetKind.onlineBound;
  }
  return phaseOf(profile) == LinkPhase.online;
}

/// 选出应作为首页实时副栈保持在线的同账号在线电脑档案（不含当前主电脑）。
/// - 严格过滤异账号与离线电脑（零离线连接/零后台轮询）；
/// - [preferredSids] 中仍在线的电脑优先留任，减少频繁切栈抖动；
/// - 与当前主电脑合计最多 [maxTotal] 台（默认 3）。
List<AccountV2Profile> selectHomeLiveSecondaryProfiles({
  required List<DeviceProfile> profiles,
  required String? activeSid,
  required String? activeAccountId,
  required DesktopOverview? overview,
  required LinkPhase Function(DeviceProfile profile) phaseOf,
  Set<String> preferredSids = const {},
  int maxTotal = kMaxHomeLiveComputers,
}) {
  final secondaryCap = activeSid == null ? maxTotal : (maxTotal - 1);
  if (secondaryCap <= 0 || activeAccountId == null || activeAccountId.isEmpty) {
    return const [];
  }
  final candidates = <AccountV2Profile>[];
  for (final profile in profiles) {
    if (profile is! AccountV2Profile || profile.invalid) continue;
    if (profile.deviceSid == activeSid) continue;
    if (!_sameAccount(profile, activeAccountId)) continue;
    if (!_isOnlineCandidate(
      profile: profile,
      overview: overview,
      phaseOf: phaseOf,
    )) {
      continue;
    }
    candidates.add(profile);
  }
  candidates.sort((a, b) {
    final ap = preferredSids.contains(a.deviceSid);
    final bp = preferredSids.contains(b.deviceSid);
    if (ap != bp) return ap ? -1 : 1;
    final ao = phaseOf(a) == LinkPhase.online ? 0 : 1;
    final bo = phaseOf(b) == LinkPhase.online ? 0 : 1;
    if (ao != bo) return ao.compareTo(bo);
    return a.addedAt.compareTo(b.addedAt);
  });
  return candidates.take(secondaryCap).toList(growable: false);
}

/// 计算应在连线图同亮蓝实线并在首页实时呈现的电脑 SID 集合。
/// - 开关关闭 → 仅当前主电脑；
/// - 开关开启 → 当前主电脑 + 同账号真正处于 `online` 的副电脑（总上限 [maxTotal]）。
Set<String> computeHomeLiveActiveSids({
  required bool showOtherComputers,
  required List<DeviceProfile> profiles,
  required DeviceProfile? activeProfile,
  required LinkPhase Function(DeviceProfile profile) phaseOf,
  String? activeAccountId,
  Set<String> preferredSids = const {},
  int maxTotal = kMaxHomeLiveComputers,
}) {
  final activeSid = activeProfile?.deviceSid;
  if (activeSid == null) return const {};
  if (!showOtherComputers) return {activeSid};
  final accountId =
      (activeProfile is AccountV2Profile ? activeProfile.accountId : null) ??
      activeAccountId;
  if (accountId == null || accountId.isEmpty) return {activeSid};

  final out = <String>{activeSid};
  final onlineSecondary = <AccountV2Profile>[
    for (final p in profiles)
      if (p is AccountV2Profile &&
          !p.invalid &&
          p.deviceSid != activeSid &&
          _sameAccount(p, accountId) &&
          phaseOf(p) == LinkPhase.online)
        p,
  ];
  onlineSecondary.sort((a, b) {
    final ap = preferredSids.contains(a.deviceSid);
    final bp = preferredSids.contains(b.deviceSid);
    if (ap != bp) return ap ? -1 : 1;
    return a.addedAt.compareTo(b.addedAt);
  });
  for (final p in onlineSecondary) {
    if (out.length >= maxTotal) break;
    out.add(p.deviceSid);
  }
  return out;
}
