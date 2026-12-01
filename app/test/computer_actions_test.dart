// 账号↔电脑连线图：电脑行弹层里的改名/移除走共用对话框
// （computer_actions.dart，与电脑切换面板同源）——保存改名、取消移除。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'account_wiring_fixture.dart';

void main() {
  testWidgets('电脑改名：弹层→「重命名」→对话框保存→档案标签更新', (tester) async {
    final app = await pumpWiringPage(tester);
    await tester.tap(find.byKey(const ValueKey('computer-sid-home')));
    await pumpSheet(tester);
    await tester.tap(find.text('重命名'));
    await pumpSheet(tester);
    // 输入框预填现名（输入框在对话框里，key 由 computer_actions 提供）。
    await tester.enterText(find.byType(TextField).first, '老家');
    await tester.tap(find.text('保存'));
    await pumpSheet(tester);
    // 夹具的 profiles 字段覆写遮蔽注册表回读（生产无此问题）——改名
    // 落在 store，从 store 回读后同步字段再泵一帧断言 UI。
    app.profiles = await app.store.listProfiles();
    app.notifyListeners();
    await tester.pump();
    expect(app.profiles.firstWhere((p) => p.deviceSid == 'sid-home').label, '老家');
    expect(find.text('老家'), findsOneWidget);
  });

  testWidgets('电脑移除：弹层→「移除电脑」→确认框取消不动档案', (tester) async {
    final app = await pumpWiringPage(tester);
    final before = app.profiles.length;
    await tester.tap(find.byKey(const ValueKey('computer-sid-living')));
    await pumpSheet(tester);
    await tester.tap(find.text('移除电脑'));
    await pumpSheet(tester);
    expect(find.text('删除「客厅台式机」？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await pumpSheet(tester);
    expect(app.profiles.length, before, reason: '取消＝档案不动');
  });
}
