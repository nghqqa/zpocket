import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/ui/conversation_page.dart';

class _MenuSub implements ConversationSubscription {
  @override
  final String sessionId = 't1';
  @override
  final ConversationState state = ConversationState();
  @override
  bool get hasLiveFrames => true;
  @override
  String? get subscriptionId => 'sub-t1';
  @override
  bool get isDisposed => false;
  @override
  String get topic => 'conversation/t1';
  @override
  Future<void> dispose() async {}

  void seed() {
    state.applySeed(ConversationSeed(
      rows: const [
        {'rowId': 1, 'kind': 'assistantText', 'text': '示例内容'},
      ],
      logEpoch: 'e1',
      seq: 1,
      firstRowId: 1,
      totalCount: 1,
      snapshot: const {
        'control': {'phase': 'completedSuccess'},
      },
    ));
  }
}

class _MenuApp extends AppState {
  final sub = _MenuSub();
  bool pinned = false;
  int pinCalls = 0;
  bool? lastPinned;
  int archiveCalls = 0;
  int unarchiveCalls = 0;

  @override
  bool get loaded => true;
  @override
  Future<ConversationSubscription> ensureConversation(String sessionId,
      {Object? seedCacheEntry}) async {
    sub.seed();
    return sub;
  }

  @override
  Future<dynamic> archiveTask(String taskId) async {
    archiveCalls++;
  }

  @override
  Future<dynamic> unarchiveTask(String taskId) async {
    unarchiveCalls++;
  }

  @override
  List<Map<String, dynamic>> get workspaceTasks => [
        {
          'taskId': 't1',
          'title': '示例任务',
          'pinned': pinned,
          'workspacePath': 'D:/示例项目',
        },
      ];

  @override
  Future<dynamic> setTaskPinned(String taskId, bool value) async {
    pinCalls++;
    lastPinned = value;
    pinned = value;
    notifyListeners();
  }
}

void main() {
  testWidgets('会话右上菜单：置顶/取消置顶按当前状态显示并执行', (tester) async {
    final app = _MenuApp();
    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: const MaterialApp(
          home: ConversationPage(sessionId: 't1', title: '示例任务'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    Future<void> openMenu() async {
      await tester.tap(find.byKey(const ValueKey('task-menu')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    await openMenu();
    expect(find.text('置顶'), findsOneWidget);
    await tester.tap(find.text('置顶'));
    await tester.pump();
    expect(app.pinCalls, 1);
    expect(app.lastPinned, isTrue);

    await openMenu();
    expect(find.text('取消置顶'), findsOneWidget);
  });

  testWidgets('会话菜单：置顶与归档成功后可撤销（桌面端 4.x 会话操作撤销对位）',
      (tester) async {
    final app = _MenuApp();
    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: const MaterialApp(
          home: ConversationPage(sessionId: 't1', title: '示例任务'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    Future<void> openMenu() async {
      await tester.tap(find.byKey(const ValueKey('task-menu')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    // 提示条入场走完计时器才启动；到点后还有一段退场动画。
    Future<void> waitSnackBarOut() async {
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 300));
    }

    // 置顶 → 提示条带「撤销」→ 撤销把原值设回去。
    await openMenu();
    await tester.tap(find.text('置顶'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(app.pinCalls, 1);
    final pinnedBar = tester.widget<SnackBar>(
      find.ancestor(of: find.text('已置顶'), matching: find.byType(SnackBar)),
    );
    expect(
      pinnedBar.persist,
      isFalse,
      reason: '带 action 的 SnackBar 默认永不过期，必须显式关掉',
    );
    await tester.tap(find.text('撤销'));
    await tester.pump();
    expect(app.pinCalls, 2);
    expect(app.lastPinned, isFalse, reason: '撤销 = 设回原值，不是再切换一次');
    expect(app.pinned, isFalse);
    await waitSnackBarOut();

    // 归档 → 提示条带「撤销」→ 撤销走取消归档。
    await openMenu();
    await tester.tap(find.text('归档'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(app.archiveCalls, 1);
    expect(find.text('已归档'), findsOneWidget);
    await tester.tap(find.text('撤销'));
    await tester.pump();
    expect(app.unarchiveCalls, 1);
    expect(tester.takeException(), isNull);
  });
}
