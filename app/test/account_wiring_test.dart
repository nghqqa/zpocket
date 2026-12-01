// 账号↔电脑独立双列关系连线图的页面旅程（account-wiring-6）：
// 一键切换后台在线电脑、当前离线即时重连、位置稳定不跳位、择优激活、
// 同平台无备注不重名、云端在线发现建档、改绑引导边、2×2 图例与首页提示。
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/desktop_target.dart';
import 'package:zpocket/state/link_phase.dart';
import 'package:zpocket/transport/z_transport.dart';
import 'package:zpocket/ui/account_wiring_model.dart';
import 'package:zpocket/ui/device_list_page.dart';
import 'package:zpocket/ui/pairing_page.dart';
import 'package:zpocket/ui/settings_accounts_page.dart';
import 'package:zpocket/ui/settings_conversation_page.dart';

import 'account_wiring_fixture.dart';

void main() {
  tearDown(L10n.resetForTest);

  testWidgets('后台保活在线电脑：直接点击一键切为当前，⋮ 菜单也提供切换动作', (tester) async {
    final app = WiringApp();
    await app.seed();
    app.phases['sid-office'] = LinkPhase.online;
    await pumpWiringPage(tester, app: app, theme: buildAppTheme());

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('computer-sid-office')),
        matching: find.text('后台在线'),
      ),
      findsOneWidget,
    );

    // ⋮ 弹层不再缺失切换入口。
    await tester.tap(find.byKey(const ValueKey('computer-menu-sid-office')));
    await pumpSheet(tester);
    expect(find.byKey(const ValueKey('computer-connect')), findsOneWidget);
    expect(find.text('切换到这台电脑'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await pumpSheet(tester);

    // 直接点按卡片一步切换。
    await tester.tap(find.byKey(const ValueKey('computer-sid-office')));
    await pumpSheet(tester);
    expect(app.activates, 1);
    expect(app.lastActivated?.deviceSid, 'sid-office');
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('computer-sid-office')),
        matching: find.text('当前'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('非当前在线与当前离线同框：颜色只跟当前走，暗淡线不抢焦点', (tester) async {
    final app = WiringApp();
    await app.seed();
    await app.accountStore.setLastUsed('acc-main');
    final office = app.profiles.firstWhere((p) => p.deviceSid == 'sid-office');
    app.activeProfile = office;
    app.phases['sid-home'] = LinkPhase.online;
    app.phases['sid-office'] = LinkPhase.offline;
    app.overview = DesktopOverview(
      bySid: const {
        'sid-office': DesktopTarget(
          kind: DesktopTargetKind.offline,
          accountIds: [],
        ),
      },
      complete: true,
      at: DateTime(2026),
    );
    await pumpWiringPage(tester, app: app, theme: buildAppTheme());

    final paint = tester.widget<CustomPaint>(
      find.byWidgetPredicate(
        (w) =>
            w is CustomPaint &&
            w.painter.runtimeType.toString() == '_WiresPainter',
      ),
    );
    final edges = (paint.painter as dynamic).edges as List<WiringEdge>;
    final colors = AppThemeSpec.light.colors;
    final homeEdge = edges.firstWhere((e) => e.computerKey == 'mid:mid-sid-home');
    final officeEdge = edges.firstWhere((e) => e.computerKey == 'mid:mid-sid-office');

    expect(officeEdge.style.color, colors.brandAccent);
    expect(officeEdge.style.dashed, isTrue);
    expect(homeEdge.style.color, colors.foregroundSubtlest,
        reason: '非当前在线电脑只用暗淡中性灰实线，绝不抢当前目标的智谱蓝');
    expect(homeEdge.style.dashed, isFalse);
  });

  testWidgets('当前离线点按重连：立刻显示「连接中…」并触发重查刷新', (tester) async {
    final app = WiringApp();
    await app.seed();
    app.activateKeepsPhase = true;
    final office = app.profiles.firstWhere((p) => p.deviceSid == 'sid-office');
    app.activeProfile = office;
    app.phases['sid-office'] = LinkPhase.offline;
    final pendingRefresh = Completer<DesktopOverview>();
    var first = true;
    app.overviewLoader = (force) async {
      if (first) {
        first = false;
        return DesktopOverview(
          bySid: const {
            'sid-office': DesktopTarget(
              kind: DesktopTargetKind.offline,
              accountIds: [],
            ),
          },
          complete: true,
          at: DateTime(2026),
        );
      }
      return pendingRefresh.future;
    };
    await pumpWiringPage(tester, app: app, theme: buildAppTheme());

    await tester.tap(find.byKey(const ValueKey('computer-sid-office')));
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('computer-sid-office')),
        matching: find.text('连接中…'),
      ),
      findsOneWidget,
      reason: '点击离线电脑后立即进入连接中即时态，不再静态冻结在「电脑端不在线」',
    );
    expect(app.activates, 1);
    expect(app.rechecks, 1);

    pendingRefresh.complete(
      DesktopOverview(
        bySid: const {
          'sid-office': DesktopTarget(
            kind: DesktopTargetKind.offline,
            accountIds: [],
          ),
        },
        complete: true,
        at: DateTime(2026),
      ),
    );
    await pumpSheet(tester);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('computer-sid-office')),
        matching: find.text('电脑端不在线'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('切换当前账号/电脑位置稳定不跳位，且多电脑优先选在线那台', (tester) async {
    final app = WiringApp();
    await app.seed();
    // acc-work 名下挂两台电脑：第 1 台离线，第 2 台在线。
    final workOffline = AccountV2Profile(
      deviceSid: 'sid-work-off',
      deviceMid: 'mid-work-off',
      accountId: 'acc-work',
      label: '公司离线机',
      addedAt: DateTime(2026, 1, 1),
    );
    final workOnline = AccountV2Profile(
      deviceSid: 'sid-work-on',
      deviceMid: 'mid-work-on',
      accountId: 'acc-work',
      label: '公司在线机',
      addedAt: DateTime(2026, 1, 2),
    );
    app.profiles = [
      app.profiles.firstWhere((p) => p.deviceSid == 'sid-home'),
      workOffline,
      workOnline,
    ];
    app.phases['sid-work-on'] = LinkPhase.online;
    await pumpWiringPage(tester, app: app);

    final mainTopBefore = tester.getRect(find.byKey(const ValueKey('account-acc-main'))).top;
    final workTopBefore = tester.getRect(find.byKey(const ValueKey('account-acc-work'))).top;
    final homeTopBefore = tester.getRect(find.byKey(const ValueKey('computer-sid-home'))).top;
    final workOnTopBefore = tester.getRect(find.byKey(const ValueKey('computer-sid-work-on'))).top;

    await tester.tap(find.byKey(const ValueKey('account-menu-acc-work')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await pumpSheet(tester);

    expect(
      app.lastActivated?.deviceSid,
      'sid-work-on',
      reason: '同账号多电脑设为当前时优先选中在线那台，而非盲选首台离线',
    );
    expect(
      tester.getRect(find.byKey(const ValueKey('account-acc-main'))).top,
      moreOrLessEquals(mainTopBefore, epsilon: 0.5),
    );
    expect(
      tester.getRect(find.byKey(const ValueKey('account-acc-work'))).top,
      moreOrLessEquals(workTopBefore, epsilon: 0.5),
    );
    expect(
      tester.getRect(find.byKey(const ValueKey('computer-sid-home'))).top,
      moreOrLessEquals(homeTopBefore, epsilon: 0.5),
    );
    expect(
      tester.getRect(find.byKey(const ValueKey('computer-sid-work-on'))).top,
      moreOrLessEquals(workOnTopBefore, epsilon: 0.5),
    );
  });

  testWidgets('两个无备注同平台账号在连线图中显示名互异（复用 displayName）', (tester) async {
    final app = WiringApp();
    await app.accountStore.save(jwt: wiringJwt('1111aaaa'), provider: 'bigmodel');
    await app.accountStore.save(jwt: wiringJwt('2222bbbb'), provider: 'bigmodel');
    await pumpWiringPage(tester, app: app);

    expect(find.text('bigmodel'), findsNothing);
    expect(find.text('bi·1111'), findsOneWidget);
    expect(find.text('bi·2222'), findsOneWidget);
  });

  testWidgets('云端新发现的在线电脑：虚线卡展示「在线 · 点按连接」，点按直接建档并支持改绑确认', (tester) async {
    final app = WiringApp();
    await app.seed();
    app.overview = DesktopOverview(
      bySid: const {},
      discoveredOnline: const [
        DiscoveredDesktop(
          accountId: 'acc-work',
          deviceSid: 'sid-cloud',
          deviceMid: 'mid-cloud',
          deviceName: '云端Mac',
          platform: 'darwin',
        ),
      ],
      complete: true,
      at: DateTime(2026),
    );
    app.throwRebindOnAdd = true;
    await pumpWiringPage(tester, app: app);

    expect(find.byKey(const ValueKey('discovered-sid-cloud')), findsOneWidget);
    expect(find.text('在线 · 点按连接'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('discovered-sid-cloud')));
    await pumpSheet(tester);
    expect(find.text('改绑这台电脑的账号？'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('account-rebind-ok')));
    await pumpSheet(tester);

    expect(app.addedProfiles, hasLength(2));
    expect(app.addedProfiles.last.forceRebind, isTrue);
    expect(app.addedProfiles.last.accountId, 'acc-work');
    expect(find.byKey(const ValueKey('computer-sid-cloud')), findsOneWidget);
  });

  testWidgets('电脑端换了账号：行点按→弹层首项「改绑到「公司号」并连接」→改指到目标', (tester) async {
    final app = await pumpWiringPage(tester);
    expect(find.text('电脑端已登录「公司号」'), findsOneWidget);
    expect(find.text('2 台电脑'), findsOneWidget);
    expect(find.byKey(const ValueKey('wiring-legend')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('computer-sid-living')));
    await pumpSheet(tester);
    expect(find.text('改绑到「公司号」并连接'), findsOneWidget);
    expect(find.byKey(const ValueKey('computer-connect')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('computer-reconnect')));
    await pumpSheet(tester);
    expect(app.reconnects, 1);
    expect(app.lastReconnect?.$1.deviceSid, 'sid-living');
    expect(app.lastReconnect?.$2.deviceSid, 'sid-living-new');
    expect(app.lastReconnect?.$2.accountId, 'acc-work');
    expect(app.forcedOverviewCalls, greaterThanOrEqualTo(1));
  });

  testWidgets('当前且在线的电脑：直接点按弹重命名与移除，不给重复连接项', (tester) async {
    await pumpWiringPage(tester);
    await tester.tap(find.byKey(const ValueKey('computer-sid-home')));
    await pumpSheet(tester);
    expect(find.byKey(const ValueKey('computer-connect')), findsNothing);
    expect(find.byKey(const ValueKey('computer-reconnect')), findsNothing);
    expect(find.text('重命名'), findsOneWidget);
    expect(find.text('移除电脑'), findsOneWidget);
  });

  testWidgets('无电脑账号留在左列，不塞右列假卡；弹层可设为当前/查在线设备/进配对页', (tester) async {
    final app = await pumpWiringPage(tester);
    expect(find.byKey(const ValueKey('account-acc-spare')), findsOneWidget);
    expect(find.text('暂无电脑 ›'), findsOneWidget);
    expect(find.byKey(const ValueKey('account-add-computer-acc-spare')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('account-menu-acc-spare')));
    await pumpSheet(tester);
    expect(find.byKey(const ValueKey('account-use-acc-spare')), findsOneWidget);
    expect(find.byKey(const ValueKey('account-devices-acc-spare')), findsOneWidget);
    expect(find.byKey(const ValueKey('account-connect-acc-spare')), findsOneWidget);

    // 设为当前（无电脑）：写 lastUsed 且明确提示。
    await tester.tap(find.byKey(const ValueKey('account-use-acc-spare')));
    await pumpSheet(tester);
    expect(await app.accountStore.lastUsedAccountId, 'acc-spare');
    expect(find.text('已切换当前账号（该账号下暂无电脑）'), findsOneWidget);

    // 点「扫码 / 链接添加电脑」进 PairingPage(accountId: acc-spare) 且次按钮文案内置。
    await tester.tap(find.byKey(const ValueKey('account-menu-acc-spare')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-connect-acc-spare')));
    await pumpSheet(tester);
    final page = tester.widget<PairingPage>(find.byType(PairingPage));
    expect(page.accountId, 'acc-spare');
    expect(find.text('从该账号在线设备选择'), findsOneWidget);
  });

  testWidgets('空账号弹层「查看该账号在线设备」直达 DeviceListPage', (tester) async {
    await pumpWiringPage(tester);
    await tester.tap(find.byKey(const ValueKey('account-menu-acc-spare')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-devices-acc-spare')));
    await pumpSheet(tester);
    final page = tester.widget<DeviceListPage>(find.byType(DeviceListPage));
    expect(page.accountId, 'acc-spare');
  });

  testWidgets('≥2 台电脑时底部显示首页多电脑提示，随 showOtherComputers 联动并直达设置页', (tester) async {
    final app = WiringApp();
    await app.seed();
    await pumpWiringPage(tester, app: app);

    expect(find.byKey(const ValueKey('wiring-home-multi-hint')), findsOneWidget);
    expect(find.textContaining('当前首页仅展示「家里」任务'), findsOneWidget);

    await app.uiPrefs.setShowOtherComputers(true);
    await tester.pump();
    expect(find.textContaining('当前首页实时汇总本账号下在线电脑'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('wiring-home-multi-hint')));
    await pumpSheet(tester);
    expect(find.byType(SettingsConversationPage), findsOneWidget);
  });

  testWidgets('图例 5 项与画布 2×2 线样端点严格一致，卡内离线圆点不含紫色 idleTask', (tester) async {
    await pumpWiringPage(tester, theme: buildAppTheme(), wrapBoundary: true);
    await tester.tap(find.byKey(const ValueKey('wiring-legend-toggle')));
    await tester.pump();

    expect(find.text('当前已连通'), findsOneWidget);
    expect(find.text('当前未连通'), findsOneWidget);
    expect(find.text('非当前已连通'), findsOneWidget);
    expect(find.text('非当前未连通'), findsOneWidget);
    expect(find.text('换账号（点按改绑）'), findsOneWidget);

    final colors = AppThemeSpec.light.colors;
    final legend = tester.getRect(find.byKey(const ValueKey('wiring-legend')));
    final legendColors = await _colorsIn(tester, legend);
    expect(_hasColor(legendColors, colors.brandAccent), isTrue);
    expect(_hasColor(legendColors, colors.warning), isTrue);
    expect(_hasColor(legendColors, colors.idleTask), isFalse, reason: '图例不得使用紫色');

    final officeColors = await _colorsIn(
      tester,
      tester.getRect(find.byKey(const ValueKey('computer-sid-office'))),
    );
    expect(_hasColor(officeColors, colors.idleTask), isFalse, reason: '离线圆点禁止再使用紫色');

    final homeColors = await _colorsIn(
      tester,
      tester.getRect(find.byKey(const ValueKey('computer-sid-home'))),
    );
    expect(_hasColor(homeColors, colors.success), isTrue, reason: '当前在线电脑卡内仍显示绿点');
  });

  testWidgets('账号卡固定同高且左右缘齐平，连线槽右缘紧贴电脑卡左缘', (tester) async {
    await pumpWiringPage(tester);
    final lefts = <double>{};
    final rights = <double>{};
    for (final id in ['acc-main', 'acc-work', 'acc-spare']) {
      final rect = tester.getRect(find.byKey(ValueKey('account-$id')));
      lefts.add(rect.left);
      rights.add(rect.right);
      expect(rect.height, kWireAccountHeight);
    }
    expect(lefts, hasLength(1));
    expect(rights, hasLength(1));

    final painter = find.byWidgetPredicate(
      (w) =>
          w is CustomPaint &&
          w.painter.runtimeType.toString() == '_WiresPainter',
    );
    final wireRight = tester.getRect(painter).right;
    for (final sid in ['sid-home', 'sid-living', 'sid-office']) {
      expect(
        tester.getRect(find.byKey(ValueKey('computer-$sid'))).left,
        moreOrLessEquals(wireRight, epsilon: 0.5),
      );
    }
  });

  testWidgets('清单不全：表头提示状态可能不准；点刷新强制重查', (tester) async {
    final app = WiringApp();
    await app.seed();
    app.overview = DesktopOverview(
      bySid: const {},
      complete: false,
      at: DateTime(2026),
    );
    await pumpWiringPage(tester, app: app);
    expect(find.text('部分账号的设备清单没取到，在线状态可能不准'), findsOneWidget);
    expect(find.text('在线'), findsOneWidget);
    expect(find.text('未连接'), findsNWidgets(2));

    final before = app.forcedOverviewCalls;
    await tester.tap(find.byKey(const ValueKey('wiring-refresh')));
    await pumpSheet(tester);
    expect(app.forcedOverviewCalls, before + 1);
  });

  testWidgets('账号已删除的兜底组', (tester) async {
    await pumpWiringPage(tester, withOrphan: true);
    expect(find.text('已删除账号'), findsOneWidget);
    expect(find.text('重新登录后可连接'), findsOneWidget);
    expect(find.byKey(const ValueKey('computer-sid-old')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('account-menu-acc-gone')));
    await pumpSheet(tester);
    expect(find.text('删除账号'), findsNothing);
  });

  testWidgets('空态：没有账号时给引导，不画图', (tester) async {
    final emptyApp = WiringApp();
    await tester.pumpWidget(
      AppStateScope(
        app: emptyApp,
        child: const MaterialApp(home: SettingsAccountsPage()),
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('还没有账号。添加账号后，这里会显示每个账号连着哪些电脑。'), findsOneWidget);
    expect(find.byKey(const ValueKey('account-add')), findsOneWidget);
    expect(find.byKey(const ValueKey('wiring-scan-add-computer')), findsOneWidget);
    expect(find.byKey(const ValueKey('wiring-refresh')), findsNothing);
  });

  testWidgets('英文：全部新文案进词表，账号名与电脑名保持原文', (tester) async {
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    addTearDown(() => L10n.collectMissing = false);
    final app = WiringApp();
    await app.seed();
    app.phases['sid-office'] = LinkPhase.online;
    app.overview = DesktopOverview(
      bySid: const {'sid-living': movedTarget},
      discoveredOnline: const [
        DiscoveredDesktop(
          accountId: 'acc-work',
          deviceSid: 'sid-cloud',
          deviceMid: 'mid-cloud',
          deviceName: 'StudioMac',
        ),
      ],
      complete: true,
      at: DateTime(2026),
    );
    await pumpWiringPage(tester, app: app);
    await tester.tap(find.byKey(const ValueKey('wiring-legend-toggle')));
    await tester.pump();

    expect(find.text('Accounts & computers'), findsOneWidget);
    expect(find.text('Background online'), findsOneWidget);
    expect(find.text('Online · tap to connect'), findsOneWidget);
    expect(find.text('Desktop signed in as "公司号"'), findsOneWidget);
    expect(find.text('Current · online'), findsOneWidget);
    expect(find.text('Other · not connected'), findsOneWidget);
    expect(find.text('Scan to add computer'), findsOneWidget);
    expect(
      L10n.missingTranslations,
      isEmpty,
      reason: '英文未命中：${L10n.missingTranslations.join(' | ')}',
    );
  });

  testWidgets('360 窄屏当前电脑长名字不与「当前」同排争宽（不截断）', (tester) async {
    final app = WiringApp();
    await app.seed();
    final cloud = AccountV2Profile(
      deviceSid: 'sid-cloud',
      deviceMid: 'mid-cloud',
      accountId: 'acc-work',
      label: '云端主机',
      addedAt: DateTime(2026, 2, 1),
    );
    app.profiles = [...app.profiles, cloud];
    app.activeProfile = cloud;
    app.phases['sid-cloud'] = LinkPhase.online;
    await pumpWiringPage(tester, app: app, size: const Size(360, 720));

    final titleCenter = tester.getCenter(find.text('云端主机'));
    final currentFinder = find.descendant(
      of: find.byKey(const ValueKey('computer-sid-cloud')),
      matching: find.text('当前'),
    );
    expect(currentFinder, findsOneWidget);
    expect(
      tester.getCenter(currentFinder).dy,
      greaterThan(titleCenter.dy),
      reason: '当前标签落在副行与状态同列，第一行全宽留给电脑名，4–5 字不再被截断',
    );
  });

  testWidgets('320 宽＋1.3× 字号：改绑状态独占第二行，连线图不溢出', (tester) async {
    await pumpWiringPage(tester, size: const Size(320, 806), textScale: 1.3);
    expect(tester.takeException(), isNull);
    expect(find.text('电脑端已登录「公司号」'), findsOneWidget);
    final name = tester.getCenter(find.text('客厅台式机'));
    final status = tester.getCenter(
      find.byKey(const ValueKey('computer-status-sid-living')),
    );
    expect(status.dy, greaterThan(name.dy));
  });
}

Future<ByteData> _shot(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('wiring-shot')),
  );
  final image = (await tester.runAsync(() => boundary.toImage(pixelRatio: 2)))!;
  return (await tester.runAsync(() => image.toByteData()))!;
}

Color _pixel(ByteData data, int width, int x, int y) {
  final i = (y * width + x) * 4;
  return Color.fromARGB(
    255,
    data.getUint8(i),
    data.getUint8(i + 1),
    data.getUint8(i + 2),
  );
}

Future<Set<Color>> _colorsIn(WidgetTester tester, Rect rect) async {
  final data = await _shot(tester);
  final out = <Color>{};
  for (var y = (rect.top * 2).ceil(); y < (rect.bottom * 2).floor(); y++) {
    for (var x = (rect.left * 2).ceil(); x < (rect.right * 2).floor(); x++) {
      out.add(_pixel(data, 750, x, y));
    }
  }
  return out;
}

int _distance(Color a, Color b) =>
    (a.red - b.red).abs() + (a.green - b.green).abs() + (a.blue - b.blue).abs();

bool _hasColor(Set<Color> seen, Color target) =>
    seen.any((c) => _distance(c, target) <= 12);
