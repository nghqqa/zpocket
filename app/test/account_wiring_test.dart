// 账号↔电脑独立双列关系连线图的页面旅程（account-wiring-6）：
// 一键切换后台在线电脑、当前离线即时重连、位置稳定不跳位、择优激活、
// 同平台无备注不重名、云端在线发现建档、改绑引导边、2×2 图例与首页提示。
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/localized_text.dart' as lt;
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

    // 设为当前（无电脑）：如实引导添加，不再单改当前账号指针——连线图的
    // 「当前账号」与「扫码添加电脑」的默认账号都跟活跃电脑（lastUsed 只做
    // 兜底）走，只写指针会让提示说切了、界面纹丝不动（两套真值）。
    expect(find.text('设为当前'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-spare')));
    await pumpSheet(tester);
    expect(await app.accountStore.lastUsedAccountId, 'acc-work');
    expect(find.text('该账号下暂无可连接的电脑，请先添加'), findsOneWidget);

    // 点「扫码 / 链接添加电脑」进 PairingPage(accountId: acc-spare) 且次按钮文案内置。
    await tester.tap(find.byKey(const ValueKey('account-menu-acc-spare')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-connect-acc-spare')));
    await pumpSheet(tester);
    final page = tester.widget<PairingPage>(find.byType(PairingPage));
    expect(page.accountId, 'acc-spare');
    expect(find.text('从该账号在线设备选择'), findsOneWidget);
  });

  testWidgets('电脑端换账号后：点新账号「设为当前」即改绑并接回当前这台电脑，不再只切指针', (tester) async {
    final app = WiringApp();
    await app.seed();
    // 指针先摆在旧账号：改指成功后要跟着走，「改指成功但账号指针没动」不能被
    // 夹具的默认 lastUsed 掩盖。
    await app.accountStore.setLastUsed('acc-main');
    // 只有一台电脑，档案绑在 acc-main；电脑端换登 acc-work 后当前连接卡在等待桌面。
    final living = app.profiles.firstWhere((p) => p.deviceSid == 'sid-living');
    app.profiles = [living];
    app.activeProfile = living;
    app.phases['sid-living'] = LinkPhase.waitingDesktop;
    await pumpWiringPage(tester, app: app);
    expect(find.text('电脑端已登录「公司号」'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('account-menu-acc-work')));
    await pumpSheet(tester);
    // 按钮写明会接哪台：弹层背后公司号卡片写着「暂无电脑」，不说清楚会以为
    // 只是换个指针。
    expect(find.text('设为当前并连接「客厅台式机」'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await pumpSheet(tester);

    // 改指到公司号名下的新身份，而不是回一句「该账号下暂无电脑」。
    expect(app.reconnects, 1);
    expect(app.lastReconnect?.$1.deviceSid, 'sid-living');
    expect(app.lastReconnect?.$2.accountId, 'acc-work');
    expect(find.text('该账号下暂无可连接的电脑，请先添加'), findsNothing);
    expect(find.text('已切换到「公司号」，正在连接…'), findsOneWidget);
    expect(
      await app.accountStore.lastUsedAccountId,
      'acc-work',
      reason: '改指成功＝当前电脑已是该账号的——账号指针必须一起走（两套真值禁令）',
    );
  });

  testWidgets('反向：电脑端还登录在别的账号时，对原账号「设为当前」说清去电脑端切回', (tester) async {
    final app = WiringApp();
    await app.seed();
    // 电脑端换登公司号之后，用户想切回主账号——但电脑端还登录在公司号：
    // 主账号名下那台电脑此刻在别的账号下在线。电脑明明在，只是不在这个
    // 账号下，「暂无可连接的电脑，请先添加」会让人再去扫一台。
    app.profiles = [app.profiles.firstWhere((p) => p.deviceSid == 'sid-living')];
    app.activeProfile = null;
    await pumpWiringPage(tester, app: app);
    await tester.tap(find.byKey(const ValueKey('account-menu-acc-main')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-main')));
    await pumpSheet(tester);
    expect(find.text('电脑端已登录「公司号」，切回后再设为当前'), findsOneWidget);
    expect(find.text('该账号下暂无可连接的电脑，请先添加'), findsNothing);
    // 没有可切的电脑：指针不动，也不盲改指、不盲激活。
    expect(await app.accountStore.lastUsedAccountId, 'acc-work');
    expect(app.reconnects, 0);
    expect(app.activates, 0);
  });

  testWidgets('反向：名下两台电脑分别换到了两个别的账号，两个账号名都说出来', (tester) async {
    final app = WiringApp();
    await app.seed();
    app.profiles = [
      app.profiles.firstWhere((p) => p.deviceSid == 'sid-living'),
      app.profiles.firstWhere((p) => p.deviceSid == 'sid-home'),
    ];
    app.activeProfile = null;
    // seed 把「家里」标成在线：它此刻也换到了别的账号下，得改回离线，
    // 否则会直接被激活，落不到「没有能接的电脑」这一档。
    app.phases['sid-home'] = LinkPhase.offline;
    app.overview = DesktopOverview(
      bySid: const {
        'sid-living': movedTarget,
        'sid-home': DesktopTarget(
          kind: DesktopTargetKind.movedToAccount,
          accountId: 'acc-spare',
          accountLabel: '测试号',
          deviceSid: 'sid-home-new',
          accountIds: ['acc-spare'],
        ),
      },
      complete: true,
      at: DateTime(2026),
    );
    await pumpWiringPage(tester, app: app);
    await tester.tap(find.byKey(const ValueKey('account-menu-acc-main')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-main')));
    await pumpSheet(tester);
    // 账号名按档案顺序去重（上面赋值的顺序：客厅台式机、家里）。
    expect(
      find.text('电脑端已登录「公司号」「测试号」，切回后再设为当前'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('反向：名下两台电脑都换到了同一个账号，账号名只说一次', (tester) async {
    final app = WiringApp();
    await app.seed();
    app.profiles = [
      app.profiles.firstWhere((p) => p.deviceSid == 'sid-living'),
      app.profiles.firstWhere((p) => p.deviceSid == 'sid-home'),
    ];
    app.activeProfile = null;
    app.phases['sid-home'] = LinkPhase.offline;
    app.overview = DesktopOverview(
      bySid: const {
        'sid-living': movedTarget,
        'sid-home': DesktopTarget(
          kind: DesktopTargetKind.movedToAccount,
          accountId: 'acc-work',
          accountLabel: '公司号',
          accountIds: ['acc-work'],
        ),
      },
      complete: true,
      at: DateTime(2026),
    );
    await pumpWiringPage(tester, app: app);
    await tester.tap(find.byKey(const ValueKey('account-menu-acc-main')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-main')));
    await pumpSheet(tester);
    expect(find.text('电脑端已登录「公司号」，切回后再设为当前'), findsOneWidget);
    expect(app.activates, 0);
  });

  testWidgets('反向：清单里没写那个账号的显示名时不下结论，仍引导添加', (tester) async {
    final app = WiringApp();
    await app.seed();
    app.profiles = [app.profiles.firstWhere((p) => p.deviceSid == 'sid-living')];
    app.activeProfile = null;
    app.overview = DesktopOverview(
      bySid: const {
        'sid-living': DesktopTarget(
          kind: DesktopTargetKind.movedToAccount,
          accountId: 'acc-work',
          accountIds: ['acc-work'],
        ),
      },
      complete: true,
      at: DateTime(2026),
    );
    await pumpWiringPage(tester, app: app);
    await tester.tap(find.byKey(const ValueKey('account-menu-acc-main')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-main')));
    await pumpSheet(tester);
    // 说不出「切回到哪个账号」，就不说——不出一对空括号。
    expect(find.text('该账号下暂无可连接的电脑，请先添加'), findsOneWidget);
    expect(find.textContaining('切回后再设为当前'), findsNothing);
  });

  testWidgets('设为当前时接不上：给出失败提示，不再静默（改指失败／激活抛错）', (tester) async {
    final app = WiringApp();
    await app.seed();
    final living = app.profiles.firstWhere((p) => p.deviceSid == 'sid-living');
    app.profiles = [living];
    app.activeProfile = living;
    app.phases['sid-living'] = LinkPhase.waitingDesktop;
    app.failReconnect = true;
    await pumpWiringPage(tester, app: app);

    await tester.tap(find.byKey(const ValueKey('account-menu-acc-work')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await pumpSheet(tester);
    expect(app.reconnects, 1);
    expect(find.text('切换当前账号失败，请重试'), findsOneWidget);
    expect(find.text('正在连接「'), findsNothing);
    // 带「重试」的提示不能常驻（本 SDK 带 action 默认不过期）：4 秒后自动收起。
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('重试'), findsNothing);

    // 名下有可连接电脑、激活却抛错：旧实现 catch (_) {} 吞掉，界面毫无反应。
    final app2 = WiringApp();
    await app2.seed();
    app2.activateError = StateError('device is being removed');
    await pumpWiringPage(tester, app: app2);
    await tester.tap(find.byKey(const ValueKey('account-menu-acc-work')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await pumpSheet(tester);
    expect(app2.activates, 1);
    expect(find.text('切换当前账号失败，请重试'), findsOneWidget);
  });

  testWidgets('设为当前的失败提示有英文', (tester) async {
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    addTearDown(() => L10n.collectMissing = false);
    final app = WiringApp();
    await app.seed();
    app.activateError = StateError('boom');
    await pumpWiringPage(tester, app: app);
    await tester.tap(find.byKey(const ValueKey('account-menu-acc-work')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await pumpSheet(tester);
    expect(
      find.text('Could not switch account. Please try again.'),
      findsOneWidget,
    );
    expect(L10n.missingTranslations, isEmpty);
  });

  testWidgets('接不上的提示带「重试」：点一下原地重跑，不用回弹层再点一次', (tester) async {
    final app = WiringApp();
    await app.seed();
    final living = app.profiles.firstWhere((p) => p.deviceSid == 'sid-living');
    app.profiles = [living];
    app.activeProfile = living;
    app.phases['sid-living'] = LinkPhase.waitingDesktop;
    app.failReconnect = true;
    await pumpWiringPage(tester, app: app);
    await tester.tap(find.byKey(const ValueKey('account-menu-acc-work')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await pumpSheet(tester);
    expect(find.text('重试'), findsOneWidget);

    app.failReconnect = false;
    await tester.tap(find.text('重试'));
    await pumpSheet(tester);
    expect(app.reconnects, 2);
    expect(find.text('已切换到「公司号」，正在连接…'), findsOneWidget);
    expect(find.text('重试'), findsNothing);
  });


  testWidgets('目标账号的设备清单没取到：不写当前账号指针，提示并可重试', (tester) async {
    final app = WiringApp();
    await app.seed();
    await app.accountStore.setLastUsed('acc-main');
    app.overview = DesktopOverview(
      bySid: const {},
      complete: false,
      missingAccountIds: const {'acc-work'},
      at: DateTime(2026),
    );
    await pumpWiringPage(tester, app: app);

    await tester.tap(find.byKey(const ValueKey('account-menu-acc-work')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await pumpSheet(tester);

    // 看不到目标账号名下的电脑，不等于它名下没有电脑：落 none 会说「暂无
    // 电脑」，而界面与扫码默认账号仍跟活跃电脑走。
    expect(find.text('设备清单没取到，未切换账号'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(await app.accountStore.lastUsedAccountId, 'acc-main');
    expect(app.activates, 0);
    expect(app.reconnects, 0);
  });

  testWidgets('别的账号清单没取到、目标账号的取到了：照常切换', (tester) async {
    final app = WiringApp();
    await app.seed();
    await app.accountStore.setLastUsed('acc-main');
    // 副账号令牌过期是常事：只该挡住切到它，不该让所有账号的「设为当前」
    // 都报「清单没取到」。
    app.overview = DesktopOverview(
      bySid: const {'sid-office': reachableTarget},
      complete: false,
      missingAccountIds: const {'acc-main'},
      at: DateTime(2026),
    );
    await pumpWiringPage(tester, app: app);

    await tester.tap(find.byKey(const ValueKey('account-menu-acc-work')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await pumpSheet(tester);

    expect(find.text('设备清单没取到，未切换账号'), findsNothing);
    expect(find.text('已切换到「公司号」，正在连接…'), findsOneWidget);
    expect(app.activates, 1);
    expect(app.lastActivated?.deviceSid, 'sid-office');
  });

  testWidgets('强制刷新抛异常：不拿旧概览下结论（不改指、不激活）', (tester) async {
    final app = WiringApp();
    await app.seed();
    await app.accountStore.setLastUsed('acc-main');
    // 只有一台电脑，档案绑 acc-main、电脑端已换登 acc-work；旧概览里它标着
    // 「已换到公司号」。刷新失败时若拿旧概览下结论，会按过期目标改绑档案，
    // 然后一直显示「正在连接…」。
    final living = app.profiles.firstWhere((p) => p.deviceSid == 'sid-living');
    app.profiles = [living];
    app.activeProfile = living;
    app.phases['sid-living'] = LinkPhase.waitingDesktop;
    var failOverview = false;
    app.overviewLoader = (force) async {
      if (failOverview) throw StateError('overview boom');
      return DesktopOverview(
        bySid: const {'sid-living': movedTarget},
        complete: true,
        at: DateTime(2026),
      );
    };
    await pumpWiringPage(tester, app: app);
    failOverview = true;

    await tester.tap(find.byKey(const ValueKey('account-menu-acc-work')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await pumpSheet(tester);

    expect(find.text('设备清单没取到，未切换账号'), findsOneWidget);
    expect(app.reconnects, 0);
    expect(app.activates, 0);
    expect(await app.accountStore.lastUsedAccountId, 'acc-main');
  });

  testWidgets('该账号名下只有凭据失效的档案：提示重新扫码，不写指针也不给重试', (tester) async {
    final app = WiringApp();
    await app.seed();
    await app.accountStore.setLastUsed('acc-main');
    app.profiles = [
      ...app.profiles,
      AccountV2Profile(
        deviceSid: 'sid-dead',
        deviceMid: 'mid-dead',
        accountId: 'acc-spare',
        label: '旧电脑',
        addedAt: DateTime(2026, 1, 1),
        invalid: true,
      ),
    ];
    await pumpWiringPage(tester, app: app);

    await tester.tap(find.byKey(const ValueKey('account-menu-acc-spare')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-spare')));
    await pumpSheet(tester);

    expect(find.text('该账号下的电脑凭据已失效，请重新扫码'), findsOneWidget);
    expect(find.text('重试'), findsNothing);
    expect(await app.accountStore.lastUsedAccountId, 'acc-main');
    expect(app.activates, 0);
  });

  testWidgets('「正在连接…」后一直没上线：12 秒补一条失败提示并可重试', (tester) async {
    final app = WiringApp();
    await app.seed();
    // 真实激活对「电脑没开」不抛错——激活后相位一直不转在线。
    app.activateKeepsPhase = true;
    app.phases['sid-office'] = LinkPhase.offline;
    await pumpWiringPage(tester, app: app);

    await tester.tap(find.byKey(const ValueKey('account-menu-acc-work')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await pumpSheet(tester);
    expect(app.activates, 1);
    expect(find.text('已切换到「公司号」，正在连接…'), findsOneWidget);
    expect(find.text('切换当前账号失败，请重试'), findsNothing);

    await tester.pump(const Duration(seconds: 12));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('切换当前账号失败，请重试'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
  });

  testWidgets('「正在连接…」后进入等待电脑：提示上线后自动连接，不报失败', (tester) async {
    final app = WiringApp();
    await app.seed();
    // 只留公司账号那一台电脑，且它没开：激活不抛错，相位停在「等待桌面」，
    // 电脑开机后自动连上。（留着客厅台式机的话，规则③会先改指那台已换号
    // 的电脑，走不到这里。）
    app.profiles = [
      app.profiles.firstWhere((p) => p.deviceSid == 'sid-home'),
      app.profiles.firstWhere((p) => p.deviceSid == 'sid-office'),
    ];
    app.activateKeepsPhase = true;
    app.phases['sid-office'] = LinkPhase.waitingDesktop;
    await pumpWiringPage(tester, app: app);

    await tester.tap(find.byKey(const ValueKey('account-menu-acc-work')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await pumpSheet(tester);
    expect(app.activates, 1);

    await tester.pump(const Duration(seconds: 12));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // 切换本身已成，只是电脑没开：报「失败」并让人重试是误导。
    expect(find.text('已切换当前账号，电脑上线后会自动连接'), findsOneWidget);
    expect(find.text('切换当前账号失败，请重试'), findsNothing);
    expect(find.text('重试'), findsNothing);
  });

  // 三句新说法各起一个用例：同一个 MaterialApp 在同一用例里会被复用，
  // 上一个提示条还挂着，下一个会排队。
  testWidgets('英文：目标账号的清单没取到（长句在 375 宽换行不溢出）', (tester) async {
    L10n.setTestLocale('en-US');
    final app = WiringApp();
    await app.seed();
    app.overview = DesktopOverview(
      bySid: const {},
      complete: false,
      missingAccountIds: const {'acc-work'},
      at: DateTime(2026),
    );
    await pumpWiringPage(tester, app: app);
    await tester.tap(find.byKey(const ValueKey('account-menu-acc-work')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await pumpSheet(tester);
    expect(
      find.text("Couldn't load devices. Account not switched."),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('英文：该账号下没有能接的电脑', (tester) async {
    L10n.setTestLocale('en-US');
    final app = WiringApp();
    await app.seed();
    await pumpWiringPage(tester, app: app);
    await tester.tap(find.byKey(const ValueKey('account-menu-acc-spare')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-spare')));
    await pumpSheet(tester);
    expect(
      find.text('No computer to connect under this account yet. Add one first.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('英文：电脑端还登录在别的账号', (tester) async {
    L10n.setTestLocale('en-US');
    final app = WiringApp();
    await app.seed();
    app.profiles = [app.profiles.firstWhere((p) => p.deviceSid == 'sid-living')];
    app.activeProfile = null;
    await pumpWiringPage(tester, app: app);
    await tester.tap(find.byKey(const ValueKey('account-menu-acc-main')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-main')));
    await pumpSheet(tester);
    expect(
      find.text('Desktop signed in as "公司号", switch it back, then try again.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('英文：切过去了但电脑还没开', (tester) async {
    L10n.setTestLocale('en-US');
    final app = WiringApp();
    await app.seed();
    app.profiles = [
      app.profiles.firstWhere((p) => p.deviceSid == 'sid-home'),
      app.profiles.firstWhere((p) => p.deviceSid == 'sid-office'),
    ];
    app.activateKeepsPhase = true;
    app.phases['sid-office'] = LinkPhase.waitingDesktop;
    await pumpWiringPage(tester, app: app);
    await tester.tap(find.byKey(const ValueKey('account-menu-acc-work')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await pumpSheet(tester);
    await tester.pump(const Duration(seconds: 12));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.text(
        "Account switched. It'll connect automatically once the computer is online.",
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('「正在连接…」后目标在窗口内上线：不补失败提示', (tester) async {
    final app = WiringApp();
    await app.seed();
    app.activateKeepsPhase = true;
    app.phases['sid-office'] = LinkPhase.offline;
    await pumpWiringPage(tester, app: app);

    await tester.tap(find.byKey(const ValueKey('account-menu-acc-work')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await pumpSheet(tester);
    expect(find.text('已切换到「公司号」，正在连接…'), findsOneWidget);

    app.phases['sid-office'] = LinkPhase.online;
    await tester.pump(const Duration(seconds: 13));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('切换当前账号失败，请重试'), findsNothing);
  });

  testWidgets('12 秒观察窗随页面销毁取消：退出后不提示也不抛异常', (tester) async {
    final app = WiringApp();
    await app.seed();
    app.activateKeepsPhase = true;
    app.phases['sid-office'] = LinkPhase.offline;
    await pumpWiringPage(tester, app: app);

    await tester.tap(find.byKey(const ValueKey('account-menu-acc-work')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await pumpSheet(tester);
    expect(find.text('已切换到「公司号」，正在连接…'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 13));
    expect(tester.takeException(), isNull);
    expect(find.text('切换当前账号失败，请重试'), findsNothing);
  });

  testWidgets('页面退出后失败提示的「重试」不再对已销毁页面操作', (tester) async {
    final app = WiringApp();
    await app.seed();
    final living = app.profiles.firstWhere((p) => p.deviceSid == 'sid-living');
    app.profiles = [living];
    app.activeProfile = living;
    app.phases['sid-living'] = LinkPhase.waitingDesktop;
    app.failReconnect = true;
    await pumpWiringPage(tester, app: app);
    await tester.tap(find.byKey(const ValueKey('account-menu-acc-work')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await pumpSheet(tester);
    expect(find.text('切换当前账号失败，请重试'), findsOneWidget);

    // 提示条挂在根级 ScaffoldMessenger 上，页面退出后按钮仍在——按下它不能
    // 在已销毁的 State 上继续跑。
    final retry = tester.widget<SnackBarAction>(find.byType(SnackBarAction));
    await tester.pumpWidget(const SizedBox());
    retry.onPressed();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });


  testWidgets('切换失败的日志只打异常类型，不带可能含设备标识的原始消息', (tester) async {
    final logs = <String>[];
    final original = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null) logs.add(message);
    };
    final app = WiringApp();
    await app.seed();
    app.activateError = StateError('device sid-secret-12345 is gone');
    await pumpWiringPage(tester, app: app);
    await tester.tap(find.byKey(const ValueKey('account-menu-acc-work')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await pumpSheet(tester);

    debugPrint = original;
    expect(
      logs.any((l) => l.contains('[wiring] switch account failed')),
      isTrue,
    );
    expect(
      logs.any((l) => l.contains('sid-secret-12345')),
      isFalse,
      reason: '日志只打异常类型；原始消息可能带设备标识',
    );
  });

  testWidgets('改指等待期：新档案卡也显示「连接中…」', (tester) async {
    final app = WiringApp();
    await app.seed();
    final living = app.profiles.firstWhere((p) => p.deviceSid == 'sid-living');
    app.profiles = [living];
    app.activeProfile = living;
    app.activateKeepsPhase = true;
    app.phases['sid-living'] = LinkPhase.waitingDesktop;
    app.reconnectGate = Completer<void>();
    await pumpWiringPage(tester, app: app);

    await tester.tap(find.byKey(const ValueKey('account-menu-acc-work')));
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await pumpSheet(tester);

    final newCard = find.byKey(const ValueKey('computer-sid-living-new'));
    expect(newCard, findsOneWidget);
    expect(
      find.descendant(of: newCard, matching: find.text('连接中…')),
      findsOneWidget,
      reason: '改指后档案换成新 sid，等待期新卡也要有即时态',
    );
    app.reconnectGate!.complete();
    await pumpSheet(tester);
  });

  testWidgets('「当前」标与状态同排放得下：标留在副行（中文 375，原样）', (tester) async {
    // 标不上第一行，第一行全宽留给电脑名。
    final app = WiringApp();
    await app.seed();
    final living = app.profiles.firstWhere((p) => p.deviceSid == 'sid-living');
    app.profiles = [living];
    app.activeProfile = living;
    app.phases['sid-living'] = LinkPhase.waitingDesktop;
    await pumpWiringPage(tester, app: app);

    final row = find.byKey(const ValueKey('computer-sid-living'));
    final name = find.descendant(of: row, matching: find.text('客厅台式机'));
    final tag = find.descendant(of: row, matching: find.text('当前'));
    final status = find.descendant(
      of: row,
      matching: find.byKey(const ValueKey('computer-status-sid-living')),
    );
    expect(tag, findsOneWidget);
    expect(tester.getCenter(tag).dy, greaterThan(tester.getCenter(name).dy));
    expect(tester.getTopLeft(status).dx, greaterThan(tester.getTopLeft(name).dx),
        reason: '标在副行行首，状态跟在标后');
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: status, matching: find.byType(RichText)),
    );
    expect(paragraph.didExceedMaxLines, isFalse, reason: '中文 375：标＋状态两行放得下');
  });

  testWidgets('「当前」标与状态同排放不下：标让位，整两行留给状态（读屏仍念「当前」）', (tester) async {
    L10n.setTestLocale('en-US');
    addTearDown(L10n.resetForTest);
    final app = WiringApp();
    await app.seed();
    final living = app.profiles.firstWhere((p) => p.deviceSid == 'sid-living');
    app.profiles = [living];
    app.activeProfile = living;
    app.phases['sid-living'] = LinkPhase.waitingDesktop;
    await pumpWiringPage(tester, app: app);

    final row = find.byKey(const ValueKey('computer-sid-living'));
    final name = find.descendant(of: row, matching: find.text('客厅台式机'));
    final status = find.descendant(
      of: row,
      matching: find.byKey(const ValueKey('computer-status-sid-living')),
    );
    // 此前英文下被截成「Current Desktop signed …」，换到哪个账号看不到。
    expect(find.descendant(of: row, matching: find.text('Current')), findsNothing);
    expect(
      tester.getTopLeft(status).dx,
      moreOrLessEquals(tester.getTopLeft(name).dx, epsilon: 0.5),
      reason: '状态从文字列左缘起排，整两行都是它的',
    );
    expect(
      tester.widget<lt.Text>(status).semanticsLabel,
      'Current Desktop signed in as "公司号"',
      reason: '标让位后读屏仍念出「当前」',
    );

    // 对照：放得下时标照旧在场。方块字下每个字符都是 1em 宽，英文 375 宽
    // 连「Online」都量出放不下——给足宽度再看。
    final plain = WiringApp();
    await plain.seed();
    await pumpWiringPage(tester, app: plain, size: const Size(800, 806));
    final home = find.byKey(const ValueKey('computer-sid-home'));
    expect(find.descendant(of: home, matching: find.text('Current')), findsOneWidget);
  });

  testWidgets('警示状态文字落在淡底上也要过 4.5:1（当前卡=品牌蓝淡底，其余=琥珀淡底；浅/深）', (tester) async {
    // 警示字在「当前电脑」卡的品牌蓝淡底上
    // 4.19:1——这条警示写的正是「电脑端登录了哪个账号」，是本次改动要让人看见的信息。
    Future<double> contrastOf(WiringApp app, Brightness brightness) async {
      await pumpWiringPage(tester, app: app, theme: buildAppTheme(brightness));
      final context = tester.element(
        find.byKey(const ValueKey('computer-status-sid-living')),
      );
      final page = Theme.of(context).scaffoldBackgroundColor;
      final ink = tester
          .widget<lt.Text>(
            find.byKey(const ValueKey('computer-status-sid-living')),
          )
          .style!
          .color!;
      final card = tester
          .widget<Material>(
            find
                .descendant(
                  of: find.byKey(const ValueKey('computer-sid-living')),
                  matching: find.byType(Material),
                )
                .first,
          )
          .color!;
      return _wcagRatio(ink, Color.alphaBlend(card, page));
    }

    for (final brightness in [Brightness.light, Brightness.dark]) {
      // 非当前的换号电脑：琥珀淡底卡。
      final other = WiringApp();
      await other.seed();
      expect(await contrastOf(other, brightness), greaterThanOrEqualTo(4.5),
          reason: '$brightness 非当前警示卡');

      // 当前电脑换号：品牌蓝淡底卡。
      final current = WiringApp();
      await current.seed();
      final living = current.profiles.firstWhere(
        (p) => p.deviceSid == 'sid-living',
      );
      current.profiles = [living];
      current.activeProfile = living;
      current.phases['sid-living'] = LinkPhase.waitingDesktop;
      expect(await contrastOf(current, brightness), greaterThanOrEqualTo(4.5),
          reason: '$brightness 当前警示卡');
    }
  });

  testWidgets('账号弹层在 320 宽＋1.3× 字号下可滚动，不溢出', (tester) async {
    L10n.setTestLocale('en-US');
    addTearDown(L10n.resetForTest);
    await pumpWiringPage(
      tester,
      size: const Size(320, 640),
      textScale: 1.3,
    );
    await tester.tap(find.byKey(const ValueKey('account-menu-acc-work')));
    await pumpSheet(tester);
    expect(find.byKey(const ValueKey('account-use-acc-work')), findsOneWidget);
    expect(tester.takeException(), isNull, reason: '弹层内容超高时滚动，而不是溢出');
    // 末项（删除账号）在弹层内可滚到、可点（不是被裁掉）。
    final lastAction = find
        .descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(ListTile),
        )
        .last;
    await tester.ensureVisible(lastAction);
    await pumpSheet(tester);
    expect(lastAction.hitTestable(), findsOneWidget);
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

/// WCAG 相对亮度对比度（与 contrast_guards_test 同算法）。
double _wcagRatio(Color a, Color b) {
  double lum(Color c) {
    double ch(int v) {
      final s = v / 255.0;
      return s <= 0.03928 ? s / 12.92 : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
    }
    final argb = c.toARGB32();
    return 0.2126 * ch((argb >> 16) & 0xFF) +
        0.7152 * ch((argb >> 8) & 0xFF) +
        0.0722 * ch(argb & 0xFF);
  }
  final l1 = lum(a), l2 = lum(b);
  final hi = l1 > l2 ? l1 : l2, lo = l1 > l2 ? l2 : l1;
  return (hi + 0.05) / (lo + 0.05);
}

int _distance(Color a, Color b) =>
    (a.red - b.red).abs() + (a.green - b.green).abs() + (a.blue - b.blue).abs();

bool _hasColor(Set<Color> seen, Color target) =>
    seen.any((c) => _distance(c, target) <= 12);
