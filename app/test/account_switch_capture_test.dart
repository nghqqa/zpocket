// 真字体渲染采集：电脑端换账号后，在「账号与电脑」里对新账号「设为当前」
// 的画面——动作弹层（中文／英文／英文窄屏大字）、接回成功的提示（含长电脑
// 名）、接不上的失败提示（浅／深／英），以及「设为当前」没接上的三种下文：
// 目标账号的设备清单没取到（浅／360／英／英窄屏大字）、切过去但电脑没开
// （浅／深／英）、该账号下没有能接的电脑（浅）、电脑端还登录在别的账号
// （浅／英／英窄屏大字）。
// 供人工目检（游览管线是方块字，文字需真字体图核对）。
// 字体不可得（CI）时整体跳过采集、依赖真排版的断言一并跳过。
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/desktop_target.dart';
import 'package:zpocket/state/link_phase.dart';
import 'package:zpocket/transport/z_transport.dart';
import 'package:zpocket/ui/settings_accounts_page.dart';

import 'account_wiring_fixture.dart';
import 'real_font_snapshot.dart';

Future<void> _frames(WidgetTester tester, int n) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// 用户报障的原始场景：只有一台电脑，档案绑在主账号；电脑端换登「公司号」
/// 后当前连接卡在等待桌面。
Future<WiringApp> _pump(
  WidgetTester tester, {
  Brightness brightness = Brightness.light,
  String? locale,
  Size size = const Size(375, 806),
  double textScale = 1,
  String computerLabel = '客厅台式机',
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  if (locale != null) {
    L10n.setTestLocale(locale);
    addTearDown(L10n.resetForTest);
  }
  final app = WiringApp();
  await app.seed();
  await app.accountStore.renameAccount('acc-main', '主账号');
  final seeded = app.profiles.firstWhere(
    (p) => p.deviceSid == 'sid-living',
  ) as AccountV2Profile;
  final living = AccountV2Profile(
    deviceSid: seeded.deviceSid,
    deviceMid: seeded.deviceMid,
    accountId: seeded.accountId,
    label: computerLabel,
    addedAt: seeded.addedAt,
  );
  app.profiles = [living];
  app.activeProfile = living;
  app.phases['sid-living'] = LinkPhase.waitingDesktop;
  app.overview = DesktopOverview(
    bySid: {'sid-living': movedTarget},
    complete: true,
    at: DateTime(2026),
  );
  await tester.pumpWidget(
    RepaintBoundary(
      key: realFontShotKey,
      child: AppStateScope(
        app: app,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: reviewTheme(brightness),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const SettingsAccountsPage(),
        ),
      ),
    ),
  );
  await _frames(tester, 12);
  return app;
}

Future<void> _openSheet(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('account-menu-acc-work')));
  await tester.pump();
  await _frames(tester, 5);
  expect(find.byKey(const ValueKey('account-use-acc-work')), findsOneWidget);
}

const enNoListCopy = "Couldn't load devices. Account not switched.";

/// 一段文字实际排成几行（真字体下才有意义）：整段选区的盒子按顶边去重。
int _toastLines(WidgetTester tester, Finder text) {
  final paragraph = tester.renderObject<RenderParagraph>(text);
  final plain = paragraph.text.toPlainText();
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: 0, extentOffset: plain.length),
  );
  return boxes.map((box) => box.top).toSet().length;
}

/// 当前电脑那行状态文字的段落（看它有没有被 maxLines 截断）。
RenderParagraph _statusParagraph(WidgetTester tester) =>
    tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.byKey(const ValueKey('computer-status-sid-living')),
        matching: find.byType(RichText),
      ),
    );

/// 点「设为当前」并模拟注册表改指后的落地态：档案改绑到公司号的新身份、
/// 当前、在线。
Future<void> _switchAndLand(WidgetTester tester, WiringApp app) async {
  await _openSheet(tester);
  await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
  await _frames(tester, 4);
  expect(app.reconnects, 1);
  final old = app.profiles.single as AccountV2Profile;
  final updated = AccountV2Profile(
    deviceSid: movedTarget.deviceSid!,
    deviceMid: old.deviceMid,
    accountId: 'acc-work',
    label: old.label,
    addedAt: old.addedAt,
  );
  app.profiles = [updated];
  app.activeProfile = updated;
  app.phases
    ..remove('sid-living')
    ..[updated.deviceSid] = LinkPhase.online;
  app.overview = DesktopOverview(bySid: {}, complete: true, at: DateTime(2026));
  app.notifyListeners();
  await _frames(tester, 6);
}

void main() {
  // main() 函数体先于 setUpAll 执行——「字体是否加载」必须在 setUpAll 之后再取。
  var loaded = false;
  setUpAll(() async {
    await loadRealFonts();
    loaded = realFontsLoaded;
  });

  testWidgets('采集：对新账号「设为当前」的动作弹层', (tester) async {
    await _pump(tester);
    await _openSheet(tester);
    expect(find.text('电脑端已登录「公司号」'), findsOneWidget);
    // 按钮写明会接哪台（弹层背后公司号卡片写着「暂无电脑」）。
    expect(find.text('设为当前并连接「客厅台式机」'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // 中文 375：标＋状态两行放得下，标留在副行（界面零变化）。
    expect(find.text('当前'), findsOneWidget);
    if (loaded) {
      expect(_statusParagraph(tester).didExceedMaxLines, isFalse);
    }
    await snapWithRealFonts(tester, 'accountswitch-sheet-light');
  });

  testWidgets('采集：动作弹层（英文）——换号警示不再被「Current」挤到截断', (
    tester,
  ) async {
    await _pump(tester, locale: 'en-US');
    await _openSheet(tester);
    expect(find.text('Set current & connect to "客厅台式机"'), findsOneWidget);
    expect(find.text('Current'), findsNothing, reason: '放不下时「当前」标让位');
    expect(tester.takeException(), isNull);
    // 方块字下每字符都是 12px 方块，与真排版无关——只在真字体下断言。
    if (loaded) {
      final p = _statusParagraph(tester);
      expect(p.didExceedMaxLines, isFalse, reason: '英文 375 宽：两行放得下');
      expect(
        p.text.toPlainText(),
        'Desktop signed in as "公司号"',
        reason: '账号名完整在场',
      );
    }
    await snapWithRealFonts(tester, 'accountswitch-sheet-en-light');
  });

  testWidgets('采集：动作弹层（英文 320 宽＋1.3× 字号，只留档不断言）', (
    tester,
  ) async {
    await _pump(
      tester,
      locale: 'en-US',
      size: const Size(320, 640),
      textScale: 1.3,
    );
    await _openSheet(tester);
    expect(tester.takeException(), isNull);
    if (loaded) {
      debugPrint(
        'PROBE en-320x13 statusDidExceedMaxLines='
        '${_statusParagraph(tester).didExceedMaxLines}',
      );
    }
    await snapWithRealFonts(tester, 'accountswitch-sheet-en-320x13-light');
  });

  testWidgets('采集：接回成功的提示与改绑后的连线图', (tester) async {
    final app = await _pump(tester);
    await _switchAndLand(tester, app);
    expect(
      find.text('已切换到「公司号」，正在连接…'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(tester, 'accountswitch-snack-light');
  });

  testWidgets('采集：当前电脑换号警示（浅色连线图，对比度处置后）', (tester) async {
    await _pump(tester);
    expect(find.text('电脑端已登录「公司号」'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(tester, 'accountswitch-page-light');
  });

  testWidgets('采集：当前电脑换号警示（深色连线图）', (tester) async {
    await _pump(tester, brightness: Brightness.dark);
    expect(find.text('电脑端已登录「公司号」'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(tester, 'accountswitch-page-dark');
  });

  testWidgets('采集：接回成功的提示（英文 320 宽＋长电脑名）', (tester) async {
    const label = '客厅台式机（客厅里那台名字很长的电脑）Long Desktop Name';
    final app = await _pump(
      tester,
      locale: 'en-US',
      size: const Size(320, 640),
      computerLabel: label,
    );
    await _switchAndLand(tester, app);
    expect(
      find.text('Switched to "公司号", connecting…'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(tester, 'accountswitch-snack-en-320-light');
  });

  testWidgets('采集：目标账号的设备清单没取到（带「重试」）', (tester) async {
    final app = await _pump(tester);
    app.overview = DesktopOverview(
      bySid: const {},
      complete: false,
      missingAccountIds: const {'acc-work'},
      at: DateTime(2026),
    );
    await _openSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await _frames(tester, 8);
    expect(find.text('设备清单没取到，未切换账号'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(tester.takeException(), isNull);
    if (loaded) {
      // 真字体下才有意义：这句在 375 宽曾断行后第二行只剩一个「号」。
      expect(_toastLines(tester, find.text('设备清单没取到，未切换账号')), 1);
    }
    await snapWithRealFonts(tester, 'accountswitch-nolist-light');
  });

  testWidgets('采集：设备清单没取到的提示（中文 360 宽）', (tester) async {
    final app = await _pump(tester, size: const Size(360, 780));
    app.overview = DesktopOverview(
      bySid: const {},
      complete: false,
      missingAccountIds: const {'acc-work'},
      at: DateTime(2026),
    );
    await _openSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await _frames(tester, 8);
    expect(find.text('设备清单没取到，未切换账号'), findsOneWidget);
    expect(tester.takeException(), isNull);
    if (loaded) {
      expect(_toastLines(tester, find.text('设备清单没取到，未切换账号')), 1);
    }
    await snapWithRealFonts(tester, 'accountswitch-nolist-360-light');
  });

  testWidgets('采集：设备清单没取到的提示（英文）', (tester) async {
    final app = await _pump(tester, locale: 'en-US');
    app.overview = DesktopOverview(
      bySid: const {},
      complete: false,
      missingAccountIds: const {'acc-work'},
      at: DateTime(2026),
    );
    await _openSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await _frames(tester, 8);
    expect(
      find.text("Couldn't load devices. Account not switched."),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
    expect(tester.takeException(), isNull);
    if (loaded) {
      // 两个短句：375 宽不超过两行（断在句号后），不出现末行孤词。
      expect(_toastLines(tester, find.text(enNoListCopy)), lessThanOrEqualTo(2));
    }
    await snapWithRealFonts(tester, 'accountswitch-nolist-en-light');
  });

  testWidgets('采集：设备清单没取到的提示（英文 320 宽＋1.3× 字号）', (tester) async {
    final app = await _pump(
      tester,
      locale: 'en-US',
      size: const Size(320, 640),
      textScale: 1.3,
    );
    app.overview = DesktopOverview(
      bySid: const {},
      complete: false,
      missingAccountIds: const {'acc-work'},
      at: DateTime(2026),
    );
    await _openSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await _frames(tester, 8);
    expect(
      find.text("Couldn't load devices. Account not switched."),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    if (loaded) {
      // 窄屏大字下三行以内（拆成两个短句前是四行、末行孤词）。
      expect(_toastLines(tester, find.text(enNoListCopy)), lessThanOrEqualTo(3));
    }
    await snapWithRealFonts(tester, 'accountswitch-nolist-en-320x13-light');
  });

  // 切过去了、但电脑没开：切换本身已成，12 秒后补一句下文而不是报失败。
  for (final spec in [
    (tag: 'light', brightness: Brightness.light, locale: null),
    (tag: 'dark', brightness: Brightness.dark, locale: null),
    (tag: 'en-light', brightness: Brightness.light, locale: 'en-US'),
  ]) {
    testWidgets('采集：切过去但电脑没开的提示（${spec.tag}）', (tester) async {
      final app = await _pump(
        tester,
        brightness: spec.brightness,
        locale: spec.locale,
      );
      app.activateKeepsPhase = true;
      app.phases['sid-living-new'] = LinkPhase.waitingDesktop;
      await _openSheet(tester);
      await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
      await _frames(tester, 8);
      await tester.pump(const Duration(seconds: 12));
      await tester.pump();
      await _frames(tester, 3);
      expect(
        find.text(
          spec.locale == null
              ? '已切换当前账号，电脑上线后会自动连接'
              : "Account switched. It'll connect automatically once the computer is online.",
        ),
        findsOneWidget,
      );
      expect(find.text('重试'), findsNothing);
      expect(tester.takeException(), isNull);
      await snapWithRealFonts(tester, 'accountswitch-waiting-${spec.tag}');
    });
  }

  testWidgets('采集：该账号下没有能接的电脑的提示', (tester) async {
    await _pump(tester);
    await tester.tap(find.byKey(const ValueKey('account-menu-acc-spare')));
    await tester.pump();
    await _frames(tester, 5);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-spare')));
    await _frames(tester, 8);
    expect(find.text('该账号下暂无可连接的电脑，请先添加'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(tester, 'accountswitch-nocomputer-light');
  });

  // 反向：电脑端还登录在别的账号，对原账号点「设为当前」——说清去电脑端切回。
  const zhMoved = '电脑端已登录「公司号」，切回后再设为当前';
  const enMoved = 'Desktop signed in as "公司号", switch it back, then try again.';

  Future<WiringApp> pumpMoved(WidgetTester tester, {String? locale, Size? size, double textScale = 1}) async {
    final app = await _pump(
      tester,
      locale: locale,
      size: size ?? const Size(375, 806),
      textScale: textScale,
    );
    // 电脑端换登公司号之后想切回原账号：原账号名下那台电脑此刻在别的账号下。
    app.activeProfile = null;
    await app.accountStore.setLastUsed('acc-work');
    app.notifyListeners();
    await _frames(tester, 6);
    await tester.tap(find.byKey(const ValueKey('account-menu-acc-main')));
    await _frames(tester, 5);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-main')));
    await _frames(tester, 8);
    return app;
  }

  testWidgets('采集：电脑端还登录在别的账号时的提示', (tester) async {
    await pumpMoved(tester);
    expect(find.text(zhMoved), findsOneWidget);
    expect(tester.takeException(), isNull);
    if (loaded) {
      // 十九个字，不带动作的提示条文字区更宽：375 宽单行。
      expect(_toastLines(tester, find.text(zhMoved)), 1);
    }
    await snapWithRealFonts(tester, 'accountswitch-moved-light');
  });

  testWidgets('采集：电脑端还登录在别的账号时的提示（英文）', (tester) async {
    await pumpMoved(tester, locale: 'en-US');
    expect(find.text(enMoved), findsOneWidget);
    expect(tester.takeException(), isNull);
    if (loaded) {
      expect(_toastLines(tester, find.text(enMoved)), lessThanOrEqualTo(2));
    }
    await snapWithRealFonts(tester, 'accountswitch-moved-en-light');
  });

  testWidgets('采集：电脑端还登录在别的账号时的提示（英文 320 宽＋1.3× 字号）', (tester) async {
    await pumpMoved(
      tester,
      locale: 'en-US',
      size: const Size(320, 640),
      textScale: 1.3,
    );
    expect(find.text(enMoved), findsOneWidget);
    expect(tester.takeException(), isNull);
    if (loaded) {
      // 实测两行；留一行余量给字体度量变化。
      expect(_toastLines(tester, find.text(enMoved)), lessThanOrEqualTo(3));
    }
    await snapWithRealFonts(tester, 'accountswitch-moved-en-320x13-light');
  });

  testWidgets('采集：接不上的失败提示（带「重试」）', (tester) async {
    final app = await _pump(tester);
    app.failReconnect = true;
    await _openSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await _frames(tester, 8);
    expect(find.text('切换当前账号失败，请重试'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(tester, 'accountswitch-failed-light');
  });

  testWidgets('采集：失败提示（深色）', (tester) async {
    final app = await _pump(tester, brightness: Brightness.dark);
    app.failReconnect = true;
    await _openSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await _frames(tester, 8);
    expect(find.text('切换当前账号失败，请重试'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(tester, 'accountswitch-failed-dark');
  });

  testWidgets('采集：失败提示（英文）', (tester) async {
    final app = await _pump(tester, locale: 'en-US');
    app.failReconnect = true;
    await _openSheet(tester);
    await tester.tap(find.byKey(const ValueKey('account-use-acc-work')));
    await _frames(tester, 8);
    expect(
      find.text('Could not switch account. Please try again.'),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await snapWithRealFonts(tester, 'accountswitch-failed-en-light');
  });
}
