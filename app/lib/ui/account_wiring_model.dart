import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/painting.dart' show Color;

import '../core/l10n.dart';
import '../core/theme.dart';
import '../state/account_store.dart';
import '../state/desktop_target.dart';
import '../state/link_phase.dart';
import '../transport/z_transport.dart';

/// 账号↔电脑独立双列关系连线图的纯模型（account-wiring-6）：
/// 左列＝独立账号列表、右列＝独立物理电脑列表（按机器码去重并含同账号云端
/// 在线待连电脑）、中间＝连线槽（支持跨行引导与多线出口防扎堆）。
///
/// 双轴正交视觉语义：
/// - 轴 1（颜色）＝ 是否当前激活（激活＝高亮智谱蓝，非当前＝暗淡中性色）
/// - 轴 2（线型）＝ 是否实际连通（已连通＝实线，未连通／可连接＝虚线）
/// - 特殊跨行引导：电脑端换号时，实机实际在线的新账号向该电脑拉琥珀虚线。

const double kWireRowHeight = 66;
const double kWireAccountHeight = 80;
const double kWireCardGap = 8;

class WiringMetrics {
  const WiringMetrics({required this.accountWidth, required this.gutter});
  final double accountWidth;
  final double gutter;
}

/// 窄屏（折叠态外屏）与宽屏（展开态／平板）两档列宽。
WiringMetrics wiringMetricsFor(double width) => width >= 600
    ? const WiringMetrics(accountWidth: 184, gutter: 88)
    : const WiringMetrics(accountWidth: 116, gutter: 56);

/// 「当前账号」必须跟随当前电脑档案的账号归属；lastUsed 只作旧档案或
/// 空状态的兜底。
String? wiringActiveAccountId(
  DeviceProfile? activeProfile, {
  String? fallbackAccountId,
}) {
  if (activeProfile is AccountV2Profile) {
    return activeProfile.accountId ?? fallbackAccountId;
  }
  return fallbackAccountId;
}

/// 账号显示名与顶栏 / 设备列表 / 改绑文案统一口径：备注名优先，回退短标
/// （消除同平台无备注账号重名撞车）。
String wiringAccountName(StoredAccount account) {
  final name = account.displayName.trim();
  return name.isEmpty ? tr('未知账号') : name;
}

/// 连线状态（相位＋这台电脑此刻在哪儿的合成，含云端在线发现态）。
enum WireState {
  /// 此刻已配对连通。
  connected,

  /// 正在连／重连中。
  connecting,

  /// 等待电脑上线，且没查到电脑在别处。
  waiting,

  /// 电脑端换了账号：这台电脑实际在另一个已登录账号下在线。
  moved,

  /// 同账号换了身份（桌面重新注册），点一下接上。
  reregistered,

  /// 同机器码有多个在线连接，需用户选。
  ambiguous,

  /// 已在本机配对且电脑端在线、手机此刻未连着它——点按即连。
  reachable,

  /// 云端同账号 `online == true` 新发现的电脑（本机尚未建档）。
  discovered,

  /// 所有已登录账号下都不在线。
  offline,

  /// 没在连，也没查到下落（清单没取到／档案没有机器码）。
  unknown,

  /// 档案失效，需重扫。
  invalid,

  kicked,
  error,
}

WireState wireStateOf({
  required LinkPhase phase,
  DesktopTarget? location,
  bool reconnecting = false,
}) {
  if (phase == LinkPhase.online) return WireState.connected;
  // 主动点击重连／加入时的即时态：即使 overview 缓存仍为 offline 也不覆盖。
  if (reconnecting) return WireState.connecting;
  final located = switch (location?.kind) {
    DesktopTargetKind.movedToAccount => WireState.moved,
    DesktopTargetKind.reregistered => WireState.reregistered,
    DesktopTargetKind.ambiguous => WireState.ambiguous,
    DesktopTargetKind.offline => WireState.offline,
    DesktopTargetKind.onlineBound => WireState.reachable,
    _ => null,
  };
  return switch (phase) {
    LinkPhase.online => WireState.connected,
    LinkPhase.connecting || LinkPhase.reconnecting => WireState.connecting,
    LinkPhase.waitingDesktop => switch (location?.kind) {
      DesktopTargetKind.movedToAccount => WireState.moved,
      DesktopTargetKind.reregistered => WireState.reregistered,
      DesktopTargetKind.ambiguous => WireState.ambiguous,
      DesktopTargetKind.offline => WireState.offline,
      _ => WireState.waiting,
    },
    LinkPhase.offline => located ?? WireState.unknown,
    LinkPhase.invalid => WireState.invalid,
    LinkPhase.kicked => WireState.kicked,
    LinkPhase.error => WireState.error,
  };
}

enum WireTone { active, warning, danger, neutral }

/// 需要用户动作的三种状态：换账号／换身份／多连接。
bool wireNeedsAction(WireState state) =>
    state == WireState.moved ||
    state == WireState.reregistered ||
    state == WireState.ambiguous;

WireTone wireToneOf(WireState state) => switch (state) {
  WireState.connected ||
  WireState.connecting ||
  WireState.waiting ||
  WireState.reachable ||
  WireState.discovered => WireTone.active,
  WireState.moved ||
  WireState.reregistered ||
  WireState.ambiguous ||
  WireState.invalid => WireTone.warning,
  WireState.kicked || WireState.error => WireTone.danger,
  WireState.offline || WireState.unknown => WireTone.neutral,
};

/// 电脑卡副行状态文案（已翻译；[movedAccountLabel] 为用户内容不翻译）。
String wireStatusText(
  WireState state, {
  String? movedAccountLabel,
  bool isActive = false,
}) => switch (state) {
  WireState.connected => isActive ? tr('在线') : tr('后台在线'),
  WireState.connecting => tr('连接中…'),
  WireState.waiting => tr('等待电脑'),
  WireState.reachable => tr('可连接'),
  WireState.discovered => tr('在线 · 点按连接'),
  WireState.moved => '${tr('电脑端已登录「')}${movedAccountLabel ?? ''}${tr('」')}',
  WireState.reregistered => tr('身份已更新'),
  WireState.ambiguous => tr('多个在线连接'),
  WireState.offline => tr('电脑端不在线'),
  WireState.unknown => tr('未连接'),
  WireState.invalid => tr('凭据失效，需重扫'),
  WireState.kicked => tr('被其他设备接管'),
  WireState.error => tr('连接失败'),
};

@immutable
class WireStyle {
  const WireStyle({
    required this.color,
    required this.width,
    required this.strength,
    this.dashed = false,
  });

  final Color color;
  final double width;
  final int strength;
  final bool dashed;

  @override
  bool operator ==(Object other) =>
      other is WireStyle &&
      other.color == color &&
      other.width == width &&
      other.strength == strength &&
      other.dashed == dashed;

  @override
  int get hashCode => Object.hash(color, width, strength, dashed);
}

/// 双轴正交线型：
/// - 颜色仅表达「是否当前激活」（激活＝高亮智谱蓝，非当前＝暗淡中性灰）；
/// - 线型仅表达「是否实际连通」（connected＝实线，其余未连通＝虚线）。
WireStyle wireStyleOf(
  WireState state,
  AppColors colors, {
  bool isActive = false,
}) {
  final connected = state == WireState.connected;
  if (isActive) {
    return WireStyle(
      color: colors.brandAccent,
      width: 2.8,
      strength: connected ? 5 : 4,
      dashed: !connected,
    );
  }
  return WireStyle(
    color: colors.foregroundSubtlest,
    width: 1.5,
    strength: connected ? 2 : 1,
    dashed: !connected,
  );
}

/// 跨行引导线样式（电脑端换号时，实机实际在线的新账号 → 该电脑）。
WireStyle movedGuidanceWireStyle(AppColors colors) => WireStyle(
  color: colors.warning,
  width: 1.6,
  strength: 3,
  dashed: true,
);

/// 电脑卡左端状态圆点颜色（离线改为中性灰，彻底移除紫色 idleTask）。
Color wireDotColor(
  WireState state,
  AppColors colors, {
  bool isActive = false,
}) => switch (state) {
  WireState.connected =>
    isActive ? colors.success : colors.success.withValues(alpha: AppAlpha.strong),
  WireState.reachable ||
  WireState.discovered => colors.linkBlue.withValues(alpha: AppAlpha.strong),
  WireState.connecting || WireState.waiting =>
    isActive
        ? colors.brandAccent
        : colors.linkBlue.withValues(alpha: AppAlpha.strong),
  WireState.moved ||
  WireState.reregistered ||
  WireState.ambiguous ||
  WireState.invalid => colors.warning,
  WireState.kicked || WireState.error => colors.destructive,
  WireState.offline || WireState.unknown => colors.foregroundSubtlest,
};

/// 独立左列账号节点。
@immutable
class WiringAccountNode {
  const WiringAccountNode({
    required this.key,
    required this.accountId,
    required this.title,
    required this.rawTitle,
    required this.hint,
    required this.account,
    required this.orphan,
    required this.isCurrent,
    required this.computerCount,
  });

  /// 稳定键：`acct:<id>` 或 `unbound`。
  final String key;
  final String? accountId;
  final String title;
  final String rawTitle;
  final String hint;
  final StoredAccount? account;
  final bool orphan;
  final bool isCurrent;
  final int computerCount;
}

/// 独立右列物理电脑节点（已配对档案或云端在线发现）。
@immutable
class WiringComputerNode {
  const WiringComputerNode({
    required this.key,
    required this.deviceSid,
    required this.label,
    required this.boundAccountKey,
    required this.boundAccountId,
    required this.profile,
    required this.discovered,
    required this.state,
    required this.location,
    required this.isActive,
  });

  /// 物理去重键：`mid:<mid>`（缺 mid 回退 `sid:<sid>`）。
  final String key;
  final String deviceSid;
  final String label;
  final String boundAccountKey;
  final String? boundAccountId;
  final DeviceProfile? profile;
  final DiscoveredDesktop? discovered;
  final WireState state;
  final DesktopTarget? location;
  final bool isActive;

  bool get isDiscovered => discovered != null;
}

enum WiringEdgeKind { primary, movedGuidance }

@immutable
class WiringEdge {
  const WiringEdge({
    required this.accountIndex,
    required this.computerIndex,
    required this.accountKey,
    required this.computerKey,
    required this.kind,
    required this.style,
    required this.startY,
    required this.endY,
  });

  final int accountIndex;
  final int computerIndex;
  final String accountKey;
  final String computerKey;
  final WiringEdgeKind kind;
  final WireStyle style;
  final double startY;
  final double endY;

  @override
  bool operator ==(Object other) =>
      other is WiringEdge &&
      other.accountIndex == accountIndex &&
      other.computerIndex == computerIndex &&
      other.accountKey == accountKey &&
      other.computerKey == computerKey &&
      other.kind == kind &&
      other.style == style &&
      other.startY == startY &&
      other.endY == endY;

  @override
  int get hashCode => Object.hash(
    accountIndex,
    computerIndex,
    accountKey,
    computerKey,
    kind,
    style,
    startY,
    endY,
  );
}

class WiringGraphGeometry {
  const WiringGraphGeometry({
    required this.accountTops,
    required this.accountCenters,
    required this.computerTops,
    required this.computerCenters,
    required this.totalHeight,
  });

  final List<double> accountTops;
  final List<double> accountCenters;
  final List<double> computerTops;
  final List<double> computerCenters;
  final double totalHeight;
}

class WiringGraph {
  const WiringGraph({
    required this.accounts,
    required this.computers,
    required this.edges,
    required this.geometry,
  });

  final List<WiringAccountNode> accounts;
  final List<WiringComputerNode> computers;
  final List<WiringEdge> edges;
  final WiringGraphGeometry geometry;
}

class _RawAccount {
  const _RawAccount({
    required this.key,
    required this.accountId,
    required this.rawTitle,
    required this.hint,
    required this.account,
    required this.orphan,
  });

  final String key;
  final String? accountId;
  final String rawTitle;
  final String hint;
  final StoredAccount? account;
  final bool orphan;
}

class _RawComputer {
  const _RawComputer({
    required this.physicalKey,
    required this.deviceSid,
    required this.label,
    required this.boundAccountKey,
    required this.boundAccountId,
    required this.profile,
    required this.discovered,
    required this.state,
    required this.location,
    required this.isActive,
    required this.order,
  });

  final String physicalKey;
  final String deviceSid;
  final String label;
  final String boundAccountKey;
  final String? boundAccountId;
  final DeviceProfile? profile;
  final DiscoveredDesktop? discovered;
  final WireState state;
  final DesktopTarget? location;
  final bool isActive;
  final int order;

  bool get isDiscovered => discovered != null;
}

class _DraftEdge {
  const _DraftEdge({
    required this.accountIndex,
    required this.computerIndex,
    required this.accountKey,
    required this.computerKey,
    required this.kind,
    required this.style,
  });

  final int accountIndex;
  final int computerIndex;
  final String accountKey;
  final String computerKey;
  final WiringEdgeKind kind;
  final WireStyle style;
}

int _profileDedupeRank(
  DeviceProfile p,
  Set<String> activeComputerSids,
  LinkPhase Function(DeviceProfile) phaseOf,
) {
  if (activeComputerSids.contains(p.deviceSid)) return 3;
  if (phaseOf(p) == LinkPhase.online) return 2;
  if (!p.invalid) return 1;
  return 0;
}

/// 构建立体关系连线图（左列账号独立、右列物理电脑独立、中间支持跨行连线）。
WiringGraph buildWiringGraph({
  required List<StoredAccount> accounts,
  required String? currentAccountId,
  required List<DeviceProfile> profiles,
  required Set<String> activeComputerSids,
  required LinkPhase Function(DeviceProfile) phaseOf,
  required AppColors colors,
  DesktopOverview? overview,
  List<String> stableAccountKeys = const [],
  List<String> stableComputerKeys = const [],
  Set<String> connectingSids = const {},
}) {
  final accountById = {for (final a in accounts) a.id: a};
  final rawComputersByKey = <String, _RawComputer>{};
  final pairedSids = <String>{};
  final pairedMids = <String>{};
  final orphanAccountIds = <String>{};
  var hasUnbound = false;
  var order = 0;

  for (final p in profiles) {
    final rawId = p is AccountV2Profile ? (p.accountId ?? currentAccountId) : null;
    final accountKey = rawId == null ? 'unbound' : 'acct:$rawId';
    if (rawId == null) {
      hasUnbound = true;
    } else if (!accountById.containsKey(rawId)) {
      orphanAccountIds.add(rawId);
    }
    final mid = p is AccountV2Profile ? (p.deviceMid ?? '').trim() : '';
    final physicalKey = mid.isNotEmpty ? 'mid:$mid' : 'sid:${p.deviceSid}';
    if (!p.invalid) {
      pairedSids.add(p.deviceSid);
      if (mid.isNotEmpty) pairedMids.add(mid);
    }
    final existing = rawComputersByKey[physicalKey];
    if (existing != null && existing.profile != null) {
      final prevRank = _profileDedupeRank(
        existing.profile!,
        activeComputerSids,
        phaseOf,
      );
      final nextRank = _profileDedupeRank(p, activeComputerSids, phaseOf);
      if (nextRank < prevRank ||
          (nextRank == prevRank && !p.addedAt.isAfter(existing.profile!.addedAt))) {
        continue;
      }
    }
    final location = overview?.bySid[p.deviceSid];
    final state = wireStateOf(
      phase: phaseOf(p),
      location: location,
      reconnecting: connectingSids.contains(p.deviceSid),
    );
    rawComputersByKey[physicalKey] = _RawComputer(
      physicalKey: physicalKey,
      deviceSid: p.deviceSid,
      label: p.label,
      boundAccountKey: accountKey,
      boundAccountId: rawId,
      profile: p,
      discovered: null,
      state: state,
      location: location,
      isActive: activeComputerSids.contains(p.deviceSid),
      order: existing?.order ?? order++,
    );
  }

  for (final d in overview?.discoveredOnline ?? const <DiscoveredDesktop>[]) {
    if (!accountById.containsKey(d.accountId)) continue;
    final sid = d.deviceSid.trim();
    if (sid.isEmpty || pairedSids.contains(sid)) continue;
    final mid = d.deviceMid.trim();
    if (mid.isNotEmpty && pairedMids.contains(mid)) continue;
    final physicalKey = mid.isNotEmpty ? 'mid:$mid' : 'sid:$sid';
    final existing = rawComputersByKey[physicalKey];
    if (existing != null &&
        (existing.profile == null || !existing.profile!.invalid)) {
      continue;
    }
    final reconnecting = connectingSids.contains(sid);
    rawComputersByKey[physicalKey] = _RawComputer(
      physicalKey: physicalKey,
      deviceSid: sid,
      label: d.displayName,
      boundAccountKey: 'acct:${d.accountId}',
      boundAccountId: d.accountId,
      profile: null,
      discovered: d,
      state: reconnecting ? WireState.connecting : WireState.discovered,
      location: null,
      isActive: activeComputerSids.contains(sid),
      order: existing?.order ?? order++,
    );
  }

  // 左列账号候选集合：已登录账号 + 有已配对电脑的已删账号 + 未绑定兜底。
  final accountCandidates = <String, _RawAccount>{};
  for (final a in accounts) {
    accountCandidates['acct:${a.id}'] = _RawAccount(
      key: 'acct:${a.id}',
      accountId: a.id,
      rawTitle: '',
      hint: '',
      account: a,
      orphan: false,
    );
  }
  for (final id in orphanAccountIds) {
    accountCandidates['acct:$id'] = _RawAccount(
      key: 'acct:$id',
      accountId: id,
      rawTitle: '已删除账号',
      hint: '重新登录后可连接',
      account: null,
      orphan: true,
    );
  }
  if (hasUnbound) {
    accountCandidates['unbound'] = const _RawAccount(
      key: 'unbound',
      accountId: null,
      rawTitle: '未绑定账号',
      hint: '建议重新添加电脑',
      account: null,
      orphan: true,
    );
  }

  // 保持已有账号位置稳定不跳位；新增账号追加末尾。
  final orderedAccounts = <_RawAccount>[];
  final emittedAccounts = <String>{};
  for (final key in stableAccountKeys) {
    final item = accountCandidates[key];
    if (item != null && emittedAccounts.add(key)) {
      orderedAccounts.add(item);
    }
  }
  for (final entry in accountCandidates.entries) {
    if (emittedAccounts.add(entry.key)) {
      orderedAccounts.add(entry.value);
    }
  }

  final accountIndexByKey = <String, int>{
    for (var i = 0; i < orderedAccounts.length; i++) orderedAccounts[i].key: i,
  };

  // 右列电脑初始降交叉排布：按左列所属账号顺序相邻排布；稳定后锁定位置不跳位。
  final naturalComputers = rawComputersByKey.values.toList()
    ..sort((a, b) {
      final ai = accountIndexByKey[a.boundAccountKey] ?? 1 << 20;
      final bi = accountIndexByKey[b.boundAccountKey] ?? 1 << 20;
      if (ai != bi) return ai.compareTo(bi);
      if (a.isDiscovered != b.isDiscovered) return a.isDiscovered ? 1 : -1;
      return a.order.compareTo(b.order);
    });

  final orderedComputers = <_RawComputer>[];
  if (stableComputerKeys.isEmpty) {
    orderedComputers.addAll(naturalComputers);
  } else {
    final emittedComputers = <String>{};
    for (final key in stableComputerKeys) {
      final item = rawComputersByKey[key];
      if (item != null && emittedComputers.add(key)) {
        orderedComputers.add(item);
      }
    }
    // 新增电脑按所属账号邻近插到同账号最后一台后面，保持既有电脑相对序不动。
    for (final item in naturalComputers) {
      if (!emittedComputers.add(item.physicalKey)) continue;
      final lastSibling = orderedComputers.lastIndexWhere(
        (c) => c.boundAccountKey == item.boundAccountKey,
      );
      if (lastSibling >= 0) {
        orderedComputers.insert(lastSibling + 1, item);
      } else {
        orderedComputers.add(item);
      }
    }
  }

  final primaryCountByAccount = <String, int>{};
  for (final c in orderedComputers) {
    primaryCountByAccount[c.boundAccountKey] =
        (primaryCountByAccount[c.boundAccountKey] ?? 0) + 1;
  }

  final accountNodes = [
    for (final a in orderedAccounts)
      WiringAccountNode(
        key: a.key,
        accountId: a.accountId,
        title: a.account != null ? wiringAccountName(a.account!) : tr(a.rawTitle),
        rawTitle: a.rawTitle,
        hint: a.hint,
        account: a.account,
        orphan: a.orphan,
        isCurrent:
            !a.orphan && a.accountId != null && a.accountId == currentAccountId,
        computerCount: primaryCountByAccount[a.key] ?? 0,
      ),
  ];

  final computerNodes = [
    for (final c in orderedComputers)
      WiringComputerNode(
        key: c.physicalKey,
        deviceSid: c.deviceSid,
        label: c.label,
        boundAccountKey: c.boundAccountKey,
        boundAccountId: c.boundAccountId,
        profile: c.profile,
        discovered: c.discovered,
        state: c.state,
        location: c.location,
        isActive: c.isActive,
      ),
  ];

  final accountTops = [
    for (var i = 0; i < accountNodes.length; i++)
      i * (kWireAccountHeight + kWireCardGap),
  ];
  final accountCenters = [
    for (final t in accountTops) t + kWireAccountHeight / 2,
  ];
  final rightTopOffset =
      (accountNodes.isNotEmpty && computerNodes.isNotEmpty)
      ? (kWireAccountHeight - kWireRowHeight) / 2
      : 0.0;
  final computerTops = [
    for (var j = 0; j < computerNodes.length; j++)
      rightTopOffset + j * (kWireRowHeight + kWireCardGap),
  ];
  final computerCenters = [
    for (final t in computerTops) t + kWireRowHeight / 2,
  ];
  final leftHeight = accountNodes.isEmpty
      ? 0.0
      : accountTops.last + kWireAccountHeight;
  final rightHeight = computerNodes.isEmpty
      ? 0.0
      : computerTops.last + kWireRowHeight;
  final geometry = WiringGraphGeometry(
    accountTops: accountTops,
    accountCenters: accountCenters,
    computerTops: computerTops,
    computerCenters: computerCenters,
    totalHeight: math.max(leftHeight, rightHeight),
  );

  final drafts = <_DraftEdge>[];
  for (var j = 0; j < computerNodes.length; j++) {
    final c = computerNodes[j];
    final boundIndex = accountIndexByKey[c.boundAccountKey];
    if (boundIndex == null) continue;
    drafts.add(
      _DraftEdge(
        accountIndex: boundIndex,
        computerIndex: j,
        accountKey: c.boundAccountKey,
        computerKey: c.key,
        kind: WiringEdgeKind.primary,
        style: wireStyleOf(c.state, colors, isActive: c.isActive),
      ),
    );
    if (c.state == WireState.moved) {
      final targetAccountId = c.location?.accountId;
      if (targetAccountId != null) {
        final targetKey = 'acct:$targetAccountId';
        final targetIndex = accountIndexByKey[targetKey];
        if (targetIndex != null && targetIndex != boundIndex) {
          drafts.add(
            _DraftEdge(
              accountIndex: targetIndex,
              computerIndex: j,
              accountKey: targetKey,
              computerKey: c.key,
              kind: WiringEdgeKind.movedGuidance,
              style: movedGuidanceWireStyle(colors),
            ),
          );
        }
      }
    }
  }

  // 多线出口防扎堆：同账号发出 N≥2 条线时按目标行序沿卡中心对称错开。
  final startYs = List<double>.filled(drafts.length, 0);
  final byAccount = <int, List<int>>{};
  for (var idx = 0; idx < drafts.length; idx++) {
    byAccount.putIfAbsent(drafts[idx].accountIndex, () => []).add(idx);
  }
  for (final entry in byAccount.entries) {
    final indices = entry.value
      ..sort((a, b) {
        final cmp = drafts[a].computerIndex.compareTo(drafts[b].computerIndex);
        if (cmp != 0) return cmp;
        return drafts[a].kind.index.compareTo(drafts[b].kind.index);
      });
    final cy = accountCenters[entry.key];
    if (indices.length == 1) {
      startYs[indices.single] = cy;
    } else {
      final halfSpan = math.min(28.0, (indices.length - 1) * 4.5);
      for (var k = 0; k < indices.length; k++) {
        startYs[indices[k]] =
            cy - halfSpan + (2 * halfSpan * k) / (indices.length - 1);
      }
    }
  }

  // 多线落入同一电脑卡（如原主线 + 换号引导线）时轻微错开防端点撞叠。
  final endYs = List<double>.filled(drafts.length, 0);
  final byComputer = <int, List<int>>{};
  for (var idx = 0; idx < drafts.length; idx++) {
    byComputer.putIfAbsent(drafts[idx].computerIndex, () => []).add(idx);
  }
  for (final entry in byComputer.entries) {
    final indices = entry.value
      ..sort((a, b) {
        final cmp = drafts[a].accountIndex.compareTo(drafts[b].accountIndex);
        if (cmp != 0) return cmp;
        return drafts[a].kind.index.compareTo(drafts[b].kind.index);
      });
    final cy = computerCenters[entry.key];
    if (indices.length == 1) {
      endYs[indices.single] = cy;
    } else {
      final halfSpan = math.min(10.0, (indices.length - 1) * 4.5);
      for (var k = 0; k < indices.length; k++) {
        endYs[indices[k]] =
            cy - halfSpan + (2 * halfSpan * k) / (indices.length - 1);
      }
    }
  }

  final edges = [
    for (var idx = 0; idx < drafts.length; idx++)
      WiringEdge(
        accountIndex: drafts[idx].accountIndex,
        computerIndex: drafts[idx].computerIndex,
        accountKey: drafts[idx].accountKey,
        computerKey: drafts[idx].computerKey,
        kind: drafts[idx].kind,
        style: drafts[idx].style,
        startY: startYs[idx],
        endY: endYs[idx],
      ),
  ];

  return WiringGraph(
    accounts: accountNodes,
    computers: computerNodes,
    edges: edges,
    geometry: geometry,
  );
}

/// 「设为当前」落到哪台电脑、怎么接。
enum WiringSwitchKind {
  /// 电脑端换号／同账号换身份：把档案改指到新目标并连接。
  retarget,

  /// 该账号名下已绑定的电脑：直接激活。
  activate,

  /// 该账号下云端在线、本机尚未建档的电脑：建档并连接。
  discover,

  /// 同机器码有多个在线连接：得去设备列表挑一个。
  choose,

  /// 该账号下没有能接的电脑：如实提示并引导（不改当前账号指针）。
  none,
}

@immutable
class WiringSwitchPlan {
  const WiringSwitchPlan._(
    this.kind, {
    this.profile,
    this.target,
    this.discovered,
  });

  final WiringSwitchKind kind;

  /// retarget／activate／choose 的目标档案。
  final AccountV2Profile? profile;

  /// retarget 的改指目标（另一账号下的同一台机器，或同账号的新 SID）。
  final DesktopTarget? target;

  /// discover 的云端在线电脑。
  final DiscoveredDesktop? discovered;
}

/// 选中某账号「设为当前」时，决定切到哪台电脑：
/// - **当前这台电脑就换到了该账号**（电脑端换号后用户正卡在它上面）→ 改绑
///   接回它，优先于该账号名下任何别的电脑；
/// - 该账号名下已绑定的电脑按可用程度择优：已在线 > 可连接 > 同账号换身份
///   （改指）> 连接中/等待 > 多连接（去设备列表挑）> 其他（避免盲选首台
///   离线电脑）；已换到**别的**账号的不算候选——激活它只会一直等；
/// - 名下没有能直接用的电脑时，接住换到该账号的那台（非当前）或云端在线
///   新电脑——它们此刻就登录在该账号下，比名下的离线电脑有用。
///
/// 此前只看「已绑定在该账号名下」的档案：电脑端换账号后档案还绑在旧账号
/// 上，对新账号「设为当前」只改了指针、活跃电脑仍是连不上的旧绑定，界面
/// 纹丝不动，还回一句「该账号下暂无电脑」。
WiringSwitchPlan planAccountSwitch({
  required String accountId,
  required List<DeviceProfile> profiles,
  required LinkPhase Function(DeviceProfile) phaseOf,
  DesktopOverview? overview,
  String? activeSid,
}) {
  const none = WiringSwitchPlan._(WiringSwitchKind.none);
  final usable = profiles.whereType<AccountV2Profile>().where(
    (p) => !p.invalid,
  );
  DesktopTarget? movedTo(AccountV2Profile p) {
    final t = overview?.bySid[p.deviceSid];
    return t != null &&
            t.kind == DesktopTargetKind.movedToAccount &&
            t.accountId == accountId &&
            (t.deviceSid ?? '').isNotEmpty
        ? t
        : null;
  }

  // ① 当前这台电脑就换到了该账号。
  for (final p in usable) {
    if (p.deviceSid != activeSid) continue;
    final target = movedTo(p);
    if (target != null) {
      return WiringSwitchPlan._(
        WiringSwitchKind.retarget,
        profile: p,
        target: target,
      );
    }
  }

  // ② 名下已绑定的电脑。
  WiringSwitchPlan? best;
  var bestScore = -1.0;
  for (final p in usable.where((p) => p.accountId == accountId)) {
    final target = overview?.bySid[p.deviceSid];
    final WiringSwitchPlan plan;
    double score;
    if (phaseOf(p) == LinkPhase.online) {
      plan = WiringSwitchPlan._(WiringSwitchKind.activate, profile: p);
      score = 4;
    } else if (target?.kind == DesktopTargetKind.movedToAccount) {
      continue;
    } else if (target?.kind == DesktopTargetKind.reregistered) {
      plan = WiringSwitchPlan._(
        WiringSwitchKind.retarget,
        profile: p,
        target: target,
      );
      score = 3;
    } else if (target?.kind == DesktopTargetKind.ambiguous) {
      plan = WiringSwitchPlan._(WiringSwitchKind.choose, profile: p);
      score = 1;
    } else {
      plan = WiringSwitchPlan._(WiringSwitchKind.activate, profile: p);
      score = switch (wireStateOf(phase: phaseOf(p), location: target)) {
        WireState.reachable => 3,
        WireState.connecting || WireState.waiting => 2,
        _ => 0,
      };
  }
    if (score > bestScore) {
      best = plan;
      bestScore = score;
    }
  }
  if (best != null && bestScore >= 2.5) return best;

  // ③ 名下没有能直接用的：换到该账号的电脑（已配对者优先）或云端新电脑。
  for (final p in usable) {
    final target = movedTo(p);
    if (target != null) {
      return WiringSwitchPlan._(
        WiringSwitchKind.retarget,
        profile: p,
        target: target,
      );
}
  }
  // ③b 同机器码多个在线连接、其中一个就在该账号下：这台电脑在右列写着
  // 「多个在线连接」——与规则②同路交给设备列表挑，而不是当作没有电脑。
  for (final p in usable) {
    final target = overview?.bySid[p.deviceSid];
    if (target != null &&
        target.kind == DesktopTargetKind.ambiguous &&
        target.accountIds.contains(accountId)) {
      return WiringSwitchPlan._(WiringSwitchKind.choose, profile: p);
    }
  }
  for (final d in overview?.discoveredOnline ?? const <DiscoveredDesktop>[]) {
    if (d.accountId == accountId) {
      return WiringSwitchPlan._(WiringSwitchKind.discover, discovered: d);
    }
  }
  return best ?? none;
}
