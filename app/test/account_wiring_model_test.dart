// 账号↔电脑独立双列关系连线图的纯模型回归（account-wiring-6）：
// 独立双列位置稳定性、物理机按 MID 去重、双轴正交线型、云端发现过滤、
// 跨行引导线、多线出口防扎堆、批次 3 多电脑同亮契约与择优激活。
import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/state/account_store.dart';
import 'package:zpocket/state/desktop_target.dart';
import 'package:zpocket/state/link_phase.dart';
import 'package:zpocket/transport/connection_params.dart';
import 'package:zpocket/transport/relay_v2.dart';
import 'package:zpocket/transport/z_transport.dart';
import 'package:zpocket/ui/account_wiring_model.dart';

AccountV2Profile _computer(
  String sid,
  String? accountId, {
  String? mid,
  String? label,
  DateTime? addedAt,
  bool invalid = false,
}) => AccountV2Profile(
  deviceSid: sid,
  deviceMid: mid ?? 'mid-$sid',
  accountId: accountId,
  label: label ?? '电脑-$sid',
  addedAt: addedAt ?? DateTime(2026),
  invalid: invalid,
);

RelayProfile _legacy(String sid) => RelayProfile(
  params: CompanionConnectionParams.parse(
    Uri.parse('https://zcode.z.ai/remote/v4?sid=$sid&hash=h&t=1').toString(),
  )!,
  label: '旧版-$sid',
  addedAt: DateTime(2026),
);

const _accounts = [
  StoredAccount(id: 'acc-a', provider: 'bigmodel'),
  StoredAccount(id: 'acc-b', provider: 'zai', label: '公司号'),
];

RelayV2Device _dev(String sid, String mid, {bool online = true}) =>
    RelayV2Device(deviceSid: sid, deviceMid: mid, online: online);

AccountDeviceList _list(String accountId, List<RelayV2Device> devices) =>
    (accountId: accountId, devices: devices);

void main() {
  group('buildWiringGraph 独立双列与几何', () {
    test('独立双列：左右各自紧凑排列，无电脑账号留在左列不占右列假卡', () {
      final graph = buildWiringGraph(
        accounts: _accounts,
        currentAccountId: 'acc-a',
        profiles: [
          _computer('sid-b1', 'acc-b', mid: 'mid-b1'),
          _computer('sid-a1', 'acc-a', mid: 'mid-a1'),
          _computer('sid-a2', 'acc-a', mid: 'mid-a2'),
        ],
        activeComputerSids: {'sid-a1'},
        phaseOf: (p) => p.deviceSid == 'sid-a1' ? LinkPhase.online : LinkPhase.offline,
        colors: AppThemeSpec.light.colors,
      );
      expect(graph.accounts.map((a) => a.key), ['acct:acc-a', 'acct:acc-b']);
      expect(graph.accounts[0].computerCount, 2);
      expect(graph.accounts[1].computerCount, 1);
      // 初始按账号顺序相邻排布降低交叉：a1, a2 排在 b1 前。
      expect(
        graph.computers.map((c) => c.deviceSid),
        ['sid-a1', 'sid-a2', 'sid-b1'],
      );
      expect(graph.geometry.accountTops, [0.0, kWireAccountHeight + kWireCardGap]);
      final expectedRightTop = (kWireAccountHeight - kWireRowHeight) / 2;
      expect(graph.geometry.computerTops[0], expectedRightTop);
      expect(
        graph.geometry.computerTops[1],
        expectedRightTop + kWireRowHeight + kWireCardGap,
      );

      // 无电脑账号不塞右列假卡。
      final withEmpty = buildWiringGraph(
        accounts: _accounts,
        currentAccountId: 'acc-a',
        profiles: [_computer('sid-a1', 'acc-a', mid: 'mid-a1')],
        activeComputerSids: {'sid-a1'},
        phaseOf: (_) => LinkPhase.offline,
        colors: AppThemeSpec.light.colors,
      );
      expect(withEmpty.accounts, hasLength(2));
      expect(withEmpty.accounts[1].computerCount, 0);
      expect(withEmpty.computers, hasLength(1));
      expect(withEmpty.edges, hasLength(1));
    });

    test('物理电脑按 deviceMid 去重（同机器不会出现两张电脑卡）', () {
      final graph = buildWiringGraph(
        accounts: _accounts,
        currentAccountId: 'acc-a',
        profiles: [
          _computer('sid-old', 'acc-a', mid: 'mid-same', label: '旧家里', addedAt: DateTime(2026, 1, 1)),
          _computer('sid-new', 'acc-b', mid: 'mid-same', label: '新家里', addedAt: DateTime(2026, 1, 2)),
        ],
        activeComputerSids: {'sid-new'},
        phaseOf: (p) => p.deviceSid == 'sid-new' ? LinkPhase.online : LinkPhase.offline,
        colors: AppThemeSpec.light.colors,
      );
      expect(graph.computers, hasLength(1));
      expect(graph.computers.single.deviceSid, 'sid-new');
      expect(graph.computers.single.key, 'mid:mid-same');
    });

    test('稳定顺序记忆：切换当前账号/电脑与相位时卡片位置不跳位', () {
      final profiles = [
        _computer('sid-b1', 'acc-b', mid: 'mid-b1'),
        _computer('sid-a1', 'acc-a', mid: 'mid-a1'),
      ];
      final initial = buildWiringGraph(
        accounts: _accounts,
        currentAccountId: 'acc-a',
        profiles: profiles,
        activeComputerSids: {'sid-a1'},
        phaseOf: (p) => p.deviceSid == 'sid-a1' ? LinkPhase.online : LinkPhase.offline,
        colors: AppThemeSpec.light.colors,
      );
      final stableAcc = initial.accounts.map((a) => a.key).toList();
      final stableComp = initial.computers.map((c) => c.key).toList();

      // 模拟切换当前账号为 acc-b、活跃电脑为 sid-b1，且输入 accounts 逆序。
      final switched = buildWiringGraph(
        accounts: _accounts.reversed.toList(),
        currentAccountId: 'acc-b',
        profiles: profiles,
        activeComputerSids: {'sid-b1'},
        phaseOf: (p) => p.deviceSid == 'sid-b1' ? LinkPhase.online : LinkPhase.offline,
        colors: AppThemeSpec.light.colors,
        stableAccountKeys: stableAcc,
        stableComputerKeys: stableComp,
      );
      expect(switched.accounts.map((a) => a.key).toList(), stableAcc);
      expect(switched.computers.map((c) => c.key).toList(), stableComp);
      expect(switched.accounts[1].isCurrent, isTrue);
      expect(switched.computers[1].isActive, isTrue);
    });

    test('movedToAccount 生成跨行琥珀引导边，云端在线设备渲染为 discovered 节点', () {
      final graph = buildWiringGraph(
        accounts: _accounts,
        currentAccountId: 'acc-a',
        profiles: [
          _computer('sid-a1', 'acc-a', mid: 'mid-a1'),
          _computer('sid-a2', 'acc-a', mid: 'mid-a2'),
        ],
        activeComputerSids: {'sid-a1'},
        phaseOf: (p) =>
            p.deviceSid == 'sid-a1' ? LinkPhase.online : LinkPhase.waitingDesktop,
        colors: AppThemeSpec.light.colors,
        overview: DesktopOverview(
          bySid: const {
            'sid-a2': DesktopTarget(
              kind: DesktopTargetKind.movedToAccount,
              accountId: 'acc-b',
              accountLabel: '公司号',
              deviceSid: 'sid-a2-new',
              accountIds: ['acc-b'],
            ),
          },
          discoveredOnline: const [
            DiscoveredDesktop(
              accountId: 'acc-b',
              deviceSid: 'sid-cloud',
              deviceMid: 'mid-cloud',
              deviceName: '云端主机',
            ),
          ],
          complete: true,
          at: DateTime(2026),
        ),
      );
      expect(graph.computers.map((c) => c.deviceSid), ['sid-a1', 'sid-a2', 'sid-cloud']);
      expect(graph.computers.last.state, WireState.discovered);
      expect(graph.computers.last.isDiscovered, isTrue);

      final guidanceEdges =
          graph.edges.where((e) => e.kind == WiringEdgeKind.movedGuidance).toList();
      expect(guidanceEdges, hasLength(1));
      expect(guidanceEdges.single.accountKey, 'acct:acc-b');
      expect(guidanceEdges.single.computerKey, 'mid:mid-a2');
      expect(guidanceEdges.single.style.color, AppThemeSpec.light.colors.warning);
      expect(guidanceEdges.single.style.dashed, isTrue);
    });

    test('多线出口防扎堆：同账号发出 N>=2 条边时 startY 对称错开且按目标排序', () {
      final graph = buildWiringGraph(
        accounts: _accounts,
        currentAccountId: 'acc-a',
        profiles: [
          _computer('sid-a1', 'acc-a', mid: 'mid-1'),
          _computer('sid-a2', 'acc-a', mid: 'mid-2'),
          _computer('sid-a3', 'acc-a', mid: 'mid-3'),
        ],
        activeComputerSids: {'sid-a1'},
        phaseOf: (_) => LinkPhase.offline,
        colors: AppThemeSpec.light.colors,
      );
      expect(graph.edges, hasLength(3));
      final ys = graph.edges.map((e) => e.startY).toList();
      expect(ys.toSet(), hasLength(3), reason: '三条出口不得重叠在同一个像素点');
      expect(ys[0], lessThan(ys[1]));
      expect(ys[1], lessThan(ys[2]));
    });

    test('批次 3 预留契约：activeComputerSids 传入多台电脑时多条连线与多张卡同步高亮智谱蓝', () {
      final colors = AppThemeSpec.light.colors;
      final graph = buildWiringGraph(
        accounts: _accounts,
        currentAccountId: 'acc-a',
        profiles: [
          _computer('sid-a1', 'acc-a', mid: 'mid-1'),
          _computer('sid-a2', 'acc-a', mid: 'mid-2'),
          _computer('sid-a3', 'acc-a', mid: 'mid-3'),
        ],
        activeComputerSids: {'sid-a1', 'sid-a2'},
        phaseOf: (p) => p.deviceSid == 'sid-a3' ? LinkPhase.offline : LinkPhase.online,
        colors: colors,
      );
      expect(graph.computers[0].isActive, isTrue);
      expect(graph.computers[1].isActive, isTrue);
      expect(graph.computers[2].isActive, isFalse);

      expect(graph.edges[0].style.color, colors.brandAccent);
      expect(graph.edges[0].style.dashed, isFalse);
      expect(graph.edges[1].style.color, colors.brandAccent);
      expect(graph.edges[1].style.dashed, isFalse);
      expect(graph.edges[2].style.color, colors.foregroundSubtlest);
      expect(graph.edges[2].style.dashed, isTrue);
    });

    test('未绑定账号、已删除账号兜底组与短说法边界', () {
      final graph = buildWiringGraph(
        accounts: _accounts,
        currentAccountId: null,
        profiles: [
          _computer('sid-gone', 'acc-gone', mid: 'mid-gone'),
          _computer('sid-x', null, mid: 'mid-x'),
          _legacy('sid-v1'),
        ],
        activeComputerSids: const {},
        phaseOf: (_) => LinkPhase.offline,
        colors: AppThemeSpec.light.colors,
      );
      final orphans = graph.accounts.where((a) => a.orphan).toList();
      expect(orphans.map((o) => o.key), ['acct:acc-gone', 'unbound']);
      for (final group in orphans) {
        expect(group.rawTitle.length, lessThanOrEqualTo(5));
        expect(group.hint.length, lessThanOrEqualTo(8));
      }
    });

    test('窄屏/宽屏两档列宽', () {
      expect(wiringMetricsFor(360).accountWidth, 116);
      expect(wiringMetricsFor(360).gutter, 56);
      expect(wiringMetricsFor(800).accountWidth, 184);
      expect(wiringMetricsFor(800).gutter, 88);
    });
  });

  group('当前账号、显示名统一与择优切换', () {
    test('wiringActiveAccountId 跟随 activeProfile，lastUsed 仅兜底', () {
      expect(
        wiringActiveAccountId(
          _computer('sid-a', 'acc-a'),
          fallbackAccountId: 'acc-b',
        ),
        'acc-a',
      );
      expect(wiringActiveAccountId(null, fallbackAccountId: 'acc-b'), 'acc-b');
      expect(
        wiringActiveAccountId(
          _computer('sid-legacy', null),
          fallbackAccountId: 'acc-b',
        ),
        'acc-b',
      );
    });

    test('两个无备注同平台账号显示名互异（复用 StoredAccount.displayName）', () {
      const a1 = StoredAccount(id: '1111aaaa', provider: 'bigmodel');
      const a2 = StoredAccount(id: '2222bbbb', provider: 'bigmodel');
      expect(wiringAccountName(a1), a1.displayName);
      expect(wiringAccountName(a2), a2.displayName);
      expect(wiringAccountName(a1), isNot(wiringAccountName(a2)));
    });

    test('planAccountSwitch：多电脑时优先选已在线/可连接而非首台离线', () {
      final p1 = _computer('sid-off', 'acc-a', mid: 'm1');
      final p2 = _computer('sid-reach', 'acc-a', mid: 'm2');
      final p3 = _computer('sid-on', 'acc-a', mid: 'm3');
      final overview = DesktopOverview(
        bySid: const {
          'sid-off': DesktopTarget(kind: DesktopTargetKind.offline, accountIds: []),
          'sid-reach': DesktopTarget(
            kind: DesktopTargetKind.onlineBound,
            accountId: 'acc-a',
            deviceSid: 'sid-reach',
            accountIds: ['acc-a'],
          ),
        },
        complete: true,
        at: DateTime(2026),
      );
      WiringSwitchPlan plan(
        List<AccountV2Profile> profiles,
        LinkPhase Function(DeviceProfile) phaseOf,
      ) => planAccountSwitch(
        accountId: 'acc-a',
        profiles: profiles,
        phaseOf: phaseOf,
        overview: overview,
      );

      final reach = plan([p1, p2], (_) => LinkPhase.offline);
      expect(reach.kind, WiringSwitchKind.activate);
      expect(reach.profile?.deviceSid, 'sid-reach');

      final online = plan([
        p1, p2,
        p3,
      ], (p) => p.deviceSid == 'sid-on' ? LinkPhase.online : LinkPhase.offline);
      expect(online.kind, WiringSwitchKind.activate);
      expect(online.profile?.deviceSid, 'sid-on');
    });

    test('planAccountSwitch：当前这台电脑就换到了该账号——改绑接回它，而不是激活名下别的电脑', () {
      // 电脑端从 acc-a 换到 acc-b：当前电脑的档案仍绑在 acc-a、卡在等待桌面。
      final active = _computer('sid-main', 'acc-a', mid: 'm-main');
      final other = _computer('sid-on', 'acc-b', mid: 'm-on');
      final overview = DesktopOverview(
        bySid: const {
          'sid-main': DesktopTarget(
            kind: DesktopTargetKind.movedToAccount,
            accountId: 'acc-b',
            deviceSid: 'sid-main-new',
            accountIds: ['acc-b'],
          ),
        },
        complete: true,
        at: DateTime(2026),
      );

      final plan = planAccountSwitch(
        accountId: 'acc-b',
        profiles: [active, other],
        phaseOf: (p) => p.deviceSid == 'sid-on'
            ? LinkPhase.online
            : LinkPhase.waitingDesktop,
        overview: overview,
        activeSid: 'sid-main',
      );

      expect(plan.kind, WiringSwitchKind.retarget);
      expect(plan.profile?.deviceSid, 'sid-main');
      expect(plan.target?.deviceSid, 'sid-main-new');
      expect(plan.target?.accountId, 'acc-b');

      // 换号的不是当前这台（当前电脑健在）：名下已在线的电脑照常优先。
      final notActive = planAccountSwitch(
        accountId: 'acc-b',
        profiles: [active, other],
        phaseOf: (p) =>
            p.deviceSid == 'sid-on' ? LinkPhase.online : LinkPhase.waitingDesktop,
        overview: overview,
        activeSid: 'sid-on',
      );
      expect(notActive.kind, WiringSwitchKind.activate);
      expect(notActive.profile?.deviceSid, 'sid-on');
    });

    test('planAccountSwitch：账号名下没有已绑定电脑时，接住换到该账号的那台', () {
      // 名下零档案——旧实现在这里回「暂无电脑」，但那台电脑明明已登录该账号。
      final home = _computer('sid-home', 'acc-a', mid: 'm-home');
      final living = _computer('sid-living', 'acc-a', mid: 'm-living');
      final overview = DesktopOverview(
        bySid: const {
          'sid-living': DesktopTarget(
            kind: DesktopTargetKind.movedToAccount,
            accountId: 'acc-b',
            deviceSid: 'sid-living-new',
            accountIds: ['acc-b'],
          ),
        },
        complete: true,
        at: DateTime(2026),
      );

      final plan = planAccountSwitch(
        accountId: 'acc-b',
        profiles: [home, living],
        phaseOf: (p) => p.deviceSid == 'sid-home'
            ? LinkPhase.online
            : LinkPhase.waitingDesktop,
        overview: overview,
        activeSid: 'sid-home',
      );

      expect(plan.kind, WiringSwitchKind.retarget);
      expect(plan.profile?.deviceSid, 'sid-living');
      expect(plan.target?.accountId, 'acc-b');
    });

    test('planAccountSwitch：名下只有离线电脑时，云端在线新电脑优先', () {
      final off = _computer('sid-off', 'acc-a', mid: 'm-off');
      final overview = DesktopOverview(
        bySid: const {
          'sid-off': DesktopTarget(
            kind: DesktopTargetKind.offline,
            accountIds: [],
          ),
        },
        discoveredOnline: const [
          DiscoveredDesktop(
            accountId: 'acc-a',
            deviceSid: 'sid-cloud',
            deviceMid: 'm-cloud',
          ),
        ],
        complete: true,
        at: DateTime(2026),
      );

      final plan = planAccountSwitch(
        accountId: 'acc-a',
        profiles: [off],
        phaseOf: (_) => LinkPhase.offline,
        overview: overview,
      );

      expect(plan.kind, WiringSwitchKind.discover);
      expect(plan.discovered?.deviceSid, 'sid-cloud');
    });

    test('planAccountSwitch：换到别的账号的电脑不算候选；确实没有电脑才是 none', () {
      // 绑在 acc-a 的这台已经换到 acc-b 去了——激活它只会一直等。
      final movedAway = _computer('sid-away', 'acc-a', mid: 'm-away');
      final overview = DesktopOverview(
        bySid: const {
          'sid-away': DesktopTarget(
            kind: DesktopTargetKind.movedToAccount,
            accountId: 'acc-b',
            deviceSid: 'sid-away-new',
            accountIds: ['acc-b'],
          ),
        },
        complete: true,
        at: DateTime(2026),
      );

      final plan = planAccountSwitch(
        accountId: 'acc-a',
        profiles: [movedAway],
        phaseOf: (_) => LinkPhase.waitingDesktop,
        overview: overview,
      );

      expect(plan.kind, WiringSwitchKind.none);
    });

    test('planAccountSwitch：同账号换身份走改指；同机器码多连接留给设备列表挑', () {
      final re = _computer('sid-re', 'acc-a', mid: 'm-re');
      final amb = _computer('sid-amb', 'acc-b', mid: 'm-amb');
      final overview = DesktopOverview(
        bySid: const {
          'sid-re': DesktopTarget(
            kind: DesktopTargetKind.reregistered,
            accountId: 'acc-a',
            deviceSid: 'sid-re-new',
            accountIds: ['acc-a'],
          ),
          'sid-amb': DesktopTarget(
            kind: DesktopTargetKind.ambiguous,
            accountIds: ['acc-a', 'acc-b'],
          ),
        },
        complete: true,
        at: DateTime(2026),
      );

      final rePlan = planAccountSwitch(
        accountId: 'acc-a',
        profiles: [re, amb],
        phaseOf: (_) => LinkPhase.waitingDesktop,
        overview: overview,
      );
      expect(rePlan.kind, WiringSwitchKind.retarget);
      expect(rePlan.target?.deviceSid, 'sid-re-new');

      final ambPlan = planAccountSwitch(
        accountId: 'acc-b',
        profiles: [re, amb],
        phaseOf: (_) => LinkPhase.waitingDesktop,
        overview: overview,
      );
      expect(ambPlan.kind, WiringSwitchKind.choose);
      expect(ambPlan.profile?.deviceSid, 'sid-amb');
    });

    test('planAccountSwitch：绑在别的账号、已换号且同机器码多连接的目标含该账号——去设备列表挑，不落 none',
        () {
      // 这台电脑在右列写着「多个在线连接」，其中一个连接就在目标账号下——
      // 规则③此前只认 movedToAccount，落到 none（提示「暂无电脑」）。
      final away = _computer('sid-amb', 'acc-a', mid: 'm-amb');
      final overview = DesktopOverview(
        bySid: const {
          'sid-amb': DesktopTarget(
            kind: DesktopTargetKind.ambiguous,
            accountIds: ['acc-a', 'acc-b'],
          ),
        },
        complete: true,
        at: DateTime(2026),
      );

      final plan = planAccountSwitch(
        accountId: 'acc-b',
        profiles: [away],
        phaseOf: (_) => LinkPhase.waitingDesktop,
        overview: overview,
      );

      expect(plan.kind, WiringSwitchKind.choose);
      expect(plan.profile?.deviceSid, 'sid-amb');
    });
  });

  group('状态分类与双轴正交线型', () {
    const moved = DesktopTarget(
      kind: DesktopTargetKind.movedToAccount,
      accountId: 'acc-b',
      accountIds: ['acc-b'],
    );
    const online = DesktopTarget(
      kind: DesktopTargetKind.onlineBound,
      accountId: 'acc-b',
      accountIds: ['acc-b'],
    );
    const offline = DesktopTarget(
      kind: DesktopTargetKind.offline,
      accountIds: [],
    );

    test('主动重连态不被缓存 offline 覆盖，且在线恒最高优先', () {
      expect(
        wireStateOf(phase: LinkPhase.online, location: offline, reconnecting: true),
        WireState.connected,
      );
      expect(
        wireStateOf(phase: LinkPhase.offline, location: offline, reconnecting: true),
        WireState.connecting,
      );
      expect(
        wireStateOf(phase: LinkPhase.waitingDesktop, location: offline, reconnecting: true),
        WireState.connecting,
      );
      expect(
        wireStateOf(phase: LinkPhase.waitingDesktop, location: moved),
        WireState.moved,
      );
      expect(
        wireStateOf(phase: LinkPhase.waitingDesktop, location: online),
        WireState.waiting,
      );
      expect(
        wireStateOf(phase: LinkPhase.offline, location: online),
        WireState.reachable,
      );
    });

    test('双轴正交线型：颜色仅表达是否当前、线型仅表达是否连通', () {
      final colors = AppThemeSpec.light.colors;
      for (final s in WireState.values) {
        final activeStyle = wireStyleOf(s, colors, isActive: true);
        expect(activeStyle.color, colors.brandAccent);
        expect(activeStyle.width, moreOrLessEquals(2.8));
        expect(activeStyle.dashed, s != WireState.connected);

        final inactiveStyle = wireStyleOf(s, colors, isActive: false);
        expect(inactiveStyle.color, colors.foregroundSubtlest);
        expect(inactiveStyle.width, moreOrLessEquals(1.5));
        expect(inactiveStyle.dashed, s != WireState.connected);
      }
      expect(
        wireDotColor(WireState.offline, colors),
        colors.foregroundSubtlest,
        reason: '离线圆点改为中性灰，不再使用紫色 idleTask',
      );
    });

    test('文案与概览/等待态解析分界', () {
      expect(wireStatusText(WireState.connected, isActive: true), '在线');
      expect(wireStatusText(WireState.connected, isActive: false), '后台在线');
      expect(wireStatusText(WireState.discovered), '在线 · 点按连接');
      expect(
        wireStatusText(WireState.moved, movedAccountLabel: '公司号'),
        '电脑端已登录「公司号」',
      );
      final profile = _computer('sid-old', 'acc-a', mid: 'mid-home');
      final lists = [
        _list('acc-a', [_dev('sid-old', 'mid-home')]),
      ];
      expect(
        locateDesktopTarget(
          profile: profile,
          boundAccountId: 'acc-a',
          lists: lists,
          complete: true,
        )?.kind,
        DesktopTargetKind.onlineBound,
      );
      expect(
        resolveDesktopTarget(
          profile: profile,
          boundAccountId: 'acc-a',
          lists: lists,
          complete: true,
        ),
        isNull,
      );
    });

    test('非当前线样在深浅双主题下对比度不低于 2.5:1', () {
      for (final colors in [
        AppThemeSpec.light.colors,
        AppThemeSpec.dark.colors,
      ]) {
        for (final state in [WireState.offline, WireState.unknown, WireState.connected]) {
          final ink = Color.alphaBlend(
            wireStyleOf(state, colors, isActive: false).color,
            colors.background,
          );
          expect(
            _contrast(ink, colors.background),
            greaterThanOrEqualTo(2.5),
            reason: '$state（底色 ${colors.background}）',
          );
        }
      }
    });
  });
}

double _contrast(Color a, Color b) {
  double channel(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  double luminance(Color c) =>
      0.2126 * channel(c.red / 255) +
      0.7152 * channel(c.green / 255) +
      0.0722 * channel(c.blue / 255);
  final la = luminance(a);
  final lb = luminance(b);
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}
