// 账号↔电脑连线图：体量病态用例（b）＋电脑切换面板共用对话框旅程。
// account-wiring-1，2026-11-28。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/transport/z_transport.dart';
import 'package:zpocket/ui/profiles_sheet.dart';
import 'package:zpocket/ui/settings_accounts_page.dart';

import 'account_wiring_fixture.dart';

void main() {
  testWidgets('体量：单账号 40 台电脑线性滚动渲染，无溢出无异常（b）', (tester) async {
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final app = WiringApp();
    await app.seed();
    final seeded = [
      ...app.profiles,
      for (var i = 0; i < 37; i++)
        AccountV2Profile(
          deviceSid: 'sid-bulk-$i',
          deviceMid: 'mid-bulk-$i',
          accountId: 'acc-main',
          label: '机房机器 ${i + 1}',
          addedAt: DateTime(2026, 1, 2),
        ),
    ];
    for (final p in seeded.skip(app.profiles.length)) {
      await app.store.upsertProfile(p);
    }
    app.profiles = seeded;
    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: const MaterialApp(home: SettingsAccountsPage()),
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull, reason: '40 台电脑整页无布局异常');
    // 列表线性滚动：滚到最后一台可见（线端点按行号算，随行数线性增长）。
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('computer-sid-bulk-36')),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('机房机器 37'), findsOneWidget);
  });

  testWidgets('电脑切换面板：改名/移除经共用对话框（与连线图同源）', (tester) async {
    final app = WiringApp();
    await app.seed();
    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                key: const ValueKey('open'),
                onPressed: () => showProfilesSheet(context),
                child: const Text('开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open')));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // 改名：面板行 ⋮ 菜单 → 重命名 → 对话框保存。
    await tester.tap(find.byKey(const ValueKey('profiles-menu-sid-home')).first);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.text('重命名').last);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.enterText(find.byType(TextField), '老家');
    await tester.tap(find.text('保存'));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(
      (await app.store.listProfiles())
          .firstWhere((p) => p.deviceSid == 'sid-home')
          .label,
      '老家',
      reason: '面板改名走共用对话框落 store',
    );
    // 夹具字段同步（生产无此问题：AppState.profiles 委托注册表）。
    app.profiles = await app.store.listProfiles();
    app.notifyListeners();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // 移除：取消不动档案。
    await tester.tap(find.byKey(const ValueKey('profiles-menu-sid-home')).first);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.text('删除').last);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('删除「老家」？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(
      (await app.store.listProfiles()).where((p) => p.deviceSid == 'sid-home'),
      hasLength(1),
      reason: '取消＝档案不动',
    );
  });
}
