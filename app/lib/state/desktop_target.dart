import '../transport/relay_v2.dart';
import '../transport/z_transport.dart';

/// 某个已登录账号名下的设备清单（桌面目标解析的输入）。
typedef AccountDeviceList = ({String accountId, List<RelayV2Device> devices});

/// 等待桌面期间按机器码查各账号设备列表得出的结论。
///
/// 背景（2026-11-28 真机）：电脑端退出账号改登另一个后，桌面会重新注册
/// ——同一个 device_mid 换一个新 device_sid（relay-v2-pairing.md §桌面
/// device 生命周期「用户/endpoint 改变 → 注册 → 新 device_sid」），旧 SID
/// 永远留在原账号名下当离线记录。手机档案钉着「旧 SID＋旧账号」，中继
/// 只会回 waiting（不是 AUTH_FAILED），既有的 device-not-owned 引导永远
/// 不触发，首页只剩两条「在恢复」的假话。
enum DesktopTargetKind {
  /// 同一账号下这台机器（同 MID）换了 SID 且唯一在线——桌面重新注册。
  /// 官方语义可直接接上（「最近 MID 在当前列表中恰好只有 1 个在线 SID：
  /// 自动连接这个 SID」）。
  reregistered,

  /// 这台机器只在另一个已登录账号下唯一在线——电脑端换了账号。
  movedToAccount,

  /// 同 MID 有多个在线连接（同账号多开，或多个账号）——需用户选择。
  ambiguous,

  /// 所有已登录账号下这台机器都不在线——电脑端 ZCode 没开。
  offline,

  /// 概览专用（账号与电脑连线图）：目标自己在线——绑定账号下同 SID
  /// 在线，手机此刻没连着它，但点一下就能连。等待态的解析把这一档
  /// 归为「不下结论」（见 [resolveDesktopTarget]）。
  onlineBound,
}

class DesktopTarget {
  const DesktopTarget({
    required this.kind,
    required this.accountIds,
    this.accountId,
    this.accountLabel,
    this.deviceSid,
    this.deviceName,
  });

  final DesktopTargetKind kind;

  /// reregistered／movedToAccount：目标账号；ambiguous：建议打开设备
  /// 列表的账号（解析顺序里第一个有在线连接的）。
  final String? accountId;

  /// 目标账号显示名（备注名优先，回退短标签）。
  final String? accountLabel;

  /// reregistered／movedToAccount：唯一在线的设备 SID。
  final String? deviceSid;

  /// reregistered／movedToAccount：该在线连接上报的电脑名（离线记录无）。
  final String? deviceName;

  /// 这台机器有在线连接的全部账号（按解析顺序）。
  final List<String> accountIds;

  @override
  String toString() =>
      'DesktopTarget(${kind.name}'
      '${accountId == null ? '' : ', account=$accountLabel'}'
      '${deviceSid == null ? '' : ', sid=${deviceSid!.length > 8 ? deviceSid!.substring(0, 8) : deviceSid}'})';
}

/// 桌面目标解析（纯函数供单测）：档案的机器码在各账号设备清单里的下落。
///
/// [lists] 为成功取回的清单；[complete]＝尝试的账号全部成功返回。返回 null
/// 表示不下结论：无机器码（旧档案／二维码缺 mid）、一份清单都没取到、
/// 或目标自身仍在线（中继即将配上的瞬态——这一档只在 [locateDesktopTarget]
/// 里单独给出）。
DesktopTarget? resolveDesktopTarget({
  required AccountV2Profile profile,
  required String boundAccountId,
  required List<AccountDeviceList> lists,
  required bool complete,
  Map<String, String> accountLabels = const {},
}) {
  final target = locateDesktopTarget(
    profile: profile,
    boundAccountId: boundAccountId,
    lists: lists,
    complete: complete,
    accountLabels: accountLabels,
  );
  return target?.kind == DesktopTargetKind.onlineBound ? null : target;
}

/// 概览版解析（账号与电脑连线图给每台电脑定位）：比 [resolveDesktopTarget]
/// 多给「目标自己在线」这一档；查不到仍返回 null。
DesktopTarget? locateDesktopTarget({
  required AccountV2Profile profile,
  required String boundAccountId,
  required List<AccountDeviceList> lists,
  required bool complete,
  Map<String, String> accountLabels = const {},
}) {
  final mid = profile.deviceMid?.trim() ?? '';
  if (mid.isEmpty || lists.isEmpty) return null;
  String? nameOf(RelayV2Device d) {
    final name = (d.meta['name'] as String?)?.trim();
    return name == null || name.isEmpty ? null : name;
  }

  // 目标自身在线：中继马上会配上。
  for (final l in lists) {
    if (l.accountId != boundAccountId) continue;
    for (final d in l.devices) {
      if (d.online && d.deviceSid == profile.deviceSid) {
        return DesktopTarget(
          kind: DesktopTargetKind.onlineBound,
          accountId: boundAccountId,
          accountLabel: accountLabels[boundAccountId],
          deviceSid: d.deviceSid,
          deviceName: nameOf(d),
          accountIds: [boundAccountId],
        );
      }
    }
  }
  final hits = <({String accountId, RelayV2Device device})>[
    for (final l in lists)
      for (final d in l.devices)
        if (d.online && d.deviceMid.trim() == mid) (accountId: l.accountId, device: d),
  ];
  if (hits.isEmpty) {
    if (!complete) return null;
    return const DesktopTarget(
      kind: DesktopTargetKind.offline,
      accountIds: [],
    );
  }
  if (hits.length == 1) {
    final h = hits.single;
    return DesktopTarget(
      kind: h.accountId == boundAccountId
          ? DesktopTargetKind.reregistered
          : DesktopTargetKind.movedToAccount,
      accountId: h.accountId,
      accountLabel: accountLabels[h.accountId],
      deviceSid: h.device.deviceSid,
      deviceName: nameOf(h.device),
      accountIds: [h.accountId],
    );
  }
  final accounts = <String>[];
  for (final h in hits) {
    if (!accounts.contains(h.accountId)) accounts.add(h.accountId);
  }
  return DesktopTarget(
    kind: DesktopTargetKind.ambiguous,
    accountId: accounts.first,
    accountLabel: accountLabels[accounts.first],
    accountIds: accounts,
  );
}

/// 账号下云端在线但尚未在本机配对的电脑（account-wiring-6，2026-12-01）：
/// 对齐官方网页端发现范围——只收 `online == true` 的在线电脑，离线历史
/// 设备绝不进入发现列表。
class DiscoveredDesktop {
  const DiscoveredDesktop({
    required this.accountId,
    required this.deviceSid,
    required this.deviceMid,
    this.deviceName,
    this.platform,
  });

  final String accountId;
  final String deviceSid;
  final String deviceMid;
  final String? deviceName;
  final String? platform;

  String get displayName {
    final name = deviceName?.trim() ?? '';
    if (name.isNotEmpty) return name;
    final mid = deviceMid.trim();
    if (mid.isNotEmpty) return mid;
    return deviceSid;
  }

  @override
  bool operator ==(Object other) =>
      other is DiscoveredDesktop &&
      other.accountId == accountId &&
      other.deviceSid == deviceSid &&
      other.deviceMid == deviceMid &&
      other.deviceName == deviceName &&
      other.platform == platform;

  @override
  int get hashCode =>
      Object.hash(accountId, deviceSid, deviceMid, deviceName, platform);
}

/// 从各账号设备清单中提取同账号下在线且未在本机配对的新电脑。
///
/// 硬规则：`online == false` 的未配对历史记录全部丢弃，绝不暴露；
/// 已配对机器（按 `deviceSid` 或非空 `deviceMid`）不重复进入发现列表。
List<DiscoveredDesktop> discoverOnlineDesktops({
  required List<AccountDeviceList> lists,
  required List<DeviceProfile> profiles,
}) {
  final pairedSids = <String>{};
  final pairedMids = <String>{};
  for (final p in profiles.whereType<AccountV2Profile>()) {
    if (p.invalid) continue;
    final sid = p.deviceSid.trim();
    if (sid.isNotEmpty) pairedSids.add(sid);
    final mid = (p.deviceMid ?? '').trim();
    if (mid.isNotEmpty) pairedMids.add(mid);
  }
  final out = <DiscoveredDesktop>[];
  final seenMachines = <String>{};
  for (final l in lists) {
    for (final d in l.devices) {
      if (!d.online) continue;
      final sid = d.deviceSid.trim();
      if (sid.isEmpty || pairedSids.contains(sid)) continue;
      final mid = d.deviceMid.trim();
      if (mid.isNotEmpty && pairedMids.contains(mid)) continue;
      final machineKey = mid.isNotEmpty ? 'mid:$mid' : 'sid:$sid';
      if (!seenMachines.add(machineKey)) continue;
      final rawName = (d.meta['name'] as String?)?.trim() ?? '';
      final rawPlatform = (d.meta['platform'] as String?)?.trim() ?? '';
      out.add(
        DiscoveredDesktop(
          accountId: l.accountId,
          deviceSid: sid,
          deviceMid: mid,
          deviceName: rawName.isEmpty ? null : rawName,
          platform: rawPlatform.isEmpty ? null : rawPlatform,
        ),
      );
    }
  }
  return out;
}

/// 「账号与电脑」连线图的概览：各账号设备清单一次取齐后，给每台电脑
/// 各自定位（键＝档案 deviceSid）并汇总同账号在线待连电脑。[complete]＝
/// 所有账号的清单都取到了；false 时缺的账号只能当「查不到」，界面提示
/// 状态可能不准。缺的是哪几个账号见 [missingAccountIds]——「某账号名下
/// 没有电脑」这类结论只对不在其中的账号成立。
class DesktopOverview {
  const DesktopOverview({
    required this.bySid,
    required this.complete,
    required this.at,
    this.discoveredOnline = const [],
    this.missingAccountIds = const {},
  });

  final Map<String, DesktopTarget> bySid;
  final List<DiscoveredDesktop> discoveredOnline;

  /// 清单没取到的账号。它们名下的电脑在 [bySid]／[discoveredOnline] 里一律
  /// 查不到，不能据此说「名下没有电脑」或「已换到别的账号」。
  final Set<String> missingAccountIds;
  final bool complete;
  final DateTime at;
}
