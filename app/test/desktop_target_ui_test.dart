// 桌面目标解析（2026-11-28 真机事故）——顶部连接状态横幅：等待桌面态
// 按解析结论说真话并给动作。缓存条与首页保留见 task_home_view_test.dart。
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/transport/z_transport.dart';
import 'package:zpocket/ui/device_list_page.dart';
import 'package:zpocket/ui/task_center_page.dart';

class _TargetApp extends AppState {
  @override
  LinkPhase get phase => homePhase;
  LinkPhase homePhase = LinkPhase.waitingDesktop;
  @override
  DesktopTarget? get desktopTarget => target;
  DesktopTarget? target;
  @override
  List<DeviceProfile> profiles = const [];

  int reconnects = 0;
  @override
  Future<bool> reconnectDesktopToTarget() async {
    reconnects++;
    return true;
  }
}

const _moved = DesktopTarget(
  kind: DesktopTargetKind.movedToAccount,
  accountId: 'acc-b',
  accountLabel: '公司号',
  deviceSid: 'sid-new',
  accountIds: ['acc-b'],
);

Future<void> _pump(WidgetTester tester, _TargetApp app) async {
  await tester.pumpWidget(
    AppStateScope(app: app, child: const MaterialApp(home: TaskCenterPage())),
  );
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('电脑端换了账号：横幅写明目标账号，点按即改指', (tester) async {
    final app = _TargetApp()..target = _moved;
    await _pump(tester, app);

    expect(find.text('电脑端已切换到账号「公司号」'), findsOneWidget);
    expect(find.text('换账号重连'), findsOneWidget);
    expect(find.text('等待桌面端确认…（ZCode 需保持运行）'), findsNothing,
        reason: '真机上永远等不到的那句话不再出现');

    await tester.tap(find.text('电脑端已切换到账号「公司号」'));
    await tester.pump();
    expect(app.reconnects, 1);
  });

  testWidgets('多个在线连接：横幅给「选择连接」，点按进该账号的设备列表', (tester) async {
    final app = _TargetApp()
      ..target = const DesktopTarget(
        kind: DesktopTargetKind.ambiguous,
        accountId: 'acc-b',
        accountIds: ['acc-b', 'acc-c'],
      );
    await _pump(tester, app);

    expect(find.text('这台电脑有多个在线连接'), findsOneWidget);
    expect(find.text('选择连接'), findsOneWidget);
    await tester.tap(find.text('这台电脑有多个在线连接'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(DeviceListPage), findsOneWidget);
    expect(app.reconnects, 0, reason: '多连接不替用户挑');
  });

  testWidgets('尚无结论：沿用原文案', (tester) async {
    await _pump(tester, _TargetApp());
    expect(find.text('等待桌面端确认…（ZCode 需保持运行）'), findsOneWidget);
    expect(find.text('换账号重连'), findsNothing);
  });

  testWidgets('英文界面：横幅文案进词表，账号名保持原文；宽屏左栏不溢出', (
    tester,
  ) async {
    L10n.setTestLocale('en-US');
    addTearDown(() => L10n.setTestLocale('zh-CN'));
    // 默认 800×600 画布＝双栏：横幅落在 232~320dp 的左栏里（修复前英文
    // 动作文案不限宽，实测把横幅撑溢出 155px、主文案挤成细柱）。
    await _pump(tester, _TargetApp()..target = _moved);

    expect(tester.takeException(), isNull);
    expect(find.text('Desktop switched to “公司号"'), findsOneWidget);
    expect(find.text('Switch account and reconnect'), findsOneWidget);
  });

  testWidgets('英文窄屏：多连接文案与动作', (tester) async {
    await tester.binding.setSurfaceSize(const Size(375, 806));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    L10n.setTestLocale('en-US');
    addTearDown(() => L10n.setTestLocale('zh-CN'));
    await _pump(
      tester,
      _TargetApp()
        ..target = const DesktopTarget(
          kind: DesktopTargetKind.ambiguous,
          accountId: 'acc-b',
          accountIds: ['acc-b'],
        ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Multiple desktop connections'), findsOneWidget);
    expect(find.text('Choose connection'), findsOneWidget);
  });

  testWidgets('宽屏左栏：说明一行放不下时动作下沉，账号名不被折行', (
    tester,
  ) async {
    // 默认 800×600 画布＝双栏，横幅落在约 272dp 的左栏里。修复前说明与
    // 动作硬挤同一行：说明只剩约 150dp，中文按字折行把账号名从中间拆开、
    // 行尾留下孤立的引号（1.0.11 候选 04 走查必修）。
    final app = _TargetApp()..target = _moved;
    await _pump(tester, app);

    final message = find.text('电脑端已切换到账号「公司号」');
    final action = find.text('换账号重连');
    final paragraph = tester.renderObject<RenderParagraph>(message);
    final lineTops = paragraph
        .getBoxesForSelection(
          TextSelection(
            baseOffset: 0,
            extentOffset: paragraph.text.toPlainText().length,
          ),
        )
        .map((box) => box.top.round())
        .toSet();
    expect(lineTops, hasLength(1), reason: '说明独占整幅宽度，账号名整词留在行内');
    expect(
      tester.getTopLeft(action).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(message).dy),
      reason: '动作下沉到说明下一行',
    );
    expect(tester.takeException(), isNull);

    await tester.tap(action);
    await tester.pump();
    expect(app.reconnects, 1, reason: '下沉后的动作仍在整条横幅的点按区内');
  });

  testWidgets('手机宽度：说明一行放得下，维持说明与动作同行', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pump(tester, _TargetApp()..target = _moved);

    final message = find.text('电脑端已切换到账号「公司号」');
    final action = find.text('换账号重连');
    expect(
      tester.getCenter(action).dy,
      moreOrLessEquals(tester.getCenter(message).dy, epsilon: 6),
      reason: '放得下就不改既有形态',
    );
    expect(tester.takeException(), isNull);
  });
}
