// 子智能体列表弹层自动刷新回归：翻页保留、静默刷新失败不覆盖已加载列表、
// 首载在途不吞 revision 变更、英文提示词表完整性。
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/ui/subagent_list_sheet.dart';

import 'real_font_snapshot.dart';

Map<String, dynamic> _item(
  String id,
  String title, {
  String status = 'success',
  String subagentType = 'general-purpose',
}) => {
  'childSessionId': id,
  'subagentType': subagentType,
  'title': title,
  'status': status,
  'startedAt': 1700000000000,
};

class _FakeSubagentSheetApp extends AppState {
  final ConversationState projection = ConversationState();
  Future<Map<String, dynamic>?> Function(String? endedCursor) onLoad;
  int loadCalls = 0;

  _FakeSubagentSheetApp(this.onLoad);

  @override
  Map<String, ConversationState> get conversationStates => {
    's-rev': projection,
  };

  @override
  LinkPhase get phase => LinkPhase.online;

  @override
  Future<Map<String, dynamic>?> sessionSubagents(
    String sessionId, {
    String? endedCursor,
    int endedLimit = 20,
  }) {
    loadCalls++;
    return onLoad(endedCursor);
  }

  void seedSnapshot(int rev) {
    projection.applyFrame({
      'toSeq': 1,
      'payload': {
        'kind': 'snapshot',
        'snapshot': {
          'logEpoch': 'ep-subagent-sheet',
          'revision': rev,
          'control': {'phase': 'running'},
          'rows': {'firstRowId': 1, 'totalCount': 0, 'window': []},
          'subagents': {'revision': rev, 'running': const []},
        },
      },
    }, onGap: () {});
  }

  void emitRevision(int fromSeq, int toSeq, int rev) {
    projection.applyFrame({
      'fromSeq': fromSeq,
      'toSeq': toSeq,
      'payload': {
        'kind': 'deltas',
        'deltas': [
          {
            'op': 'state.updated',
            'patch': {
              'subagents': {'revision': rev, 'running': const []},
            },
          },
        ],
      },
    }, onGap: () {});
  }
}

Widget _host(AppState app, {ThemeData? theme}) => AppStateScope(
  app: app,
  child: MaterialApp(
    theme: theme ?? buildAppTheme(),
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          key: const ValueKey('open-sheet'),
          onPressed: () => showSubagentListSheet(
            context,
            sessionId: 's-rev',
            openSession: (
              _, {
              required sessionId,
              required title,
              required readOnly,
            }) async {},
          ),
          child: const Text('open'),
        ),
      ),
    ),
  ),
);

void main() {
  setUpAll(loadRealFonts);

  void setPhoneView(WidgetTester tester, {double height = 1000}) {
    tester.view.physicalSize = Size(375, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  testWidgets('翻页后 revision 触发自动刷新：保留已翻出条目并将首页新条目插至顶部', (
    tester,
  ) async {
    setPhoneView(tester);
    var phase = 0;
    final app = _FakeSubagentSheetApp((cursor) async {
      if (cursor == 'cursor-1') {
        return {
          'revision': 1,
          'childSessionIds': const ['e-3', 'e-4', 'e-5'],
          'running': const [],
          'ended': {
            'total': 5,
            'items': [
              _item('e-3', '已结束三'),
              _item('e-4', '已结束四'),
              _item('e-5', '已结束五'),
            ],
          },
        };
      }
      if (phase == 0) {
        return {
          'revision': 1,
          'childSessionIds': const ['r-1', 'e-1', 'e-2'],
          'running': [_item('r-1', '运行中甲', status: 'running')],
          'ended': {
            'total': 5,
            'nextCursor': 'cursor-1',
            'items': [_item('e-1', '已结束一'), _item('e-2', '已结束二')],
          },
        };
      }
      // 自动重拉仅返回首页：包含 1 条新结束条目 + 1 条已有条目，且带首页游标。
      return {
        'revision': 2,
        'childSessionIds': const ['e-new', 'e-1'],
        'running': const [],
        'ended': {
          'total': 6,
          'nextCursor': 'cursor-page-1',
          'items': [_item('e-new', '新结束条目'), _item('e-1', '已结束一')],
        },
      };
    });
    app.seedSnapshot(1);

    await tester.pumpWidget(_host(app));
    await tester.tap(find.byKey(const ValueKey('open-sheet')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('subagents-load-more')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('subagents-load-more')));
    await tester.pumpAndSettle();

    for (final id in const ['e-1', 'e-2', 'e-3', 'e-4', 'e-5']) {
      expect(find.byKey(ValueKey('subagent-$id')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('subagents-load-more')), findsNothing);

    phase = 1;
    app.emitRevision(1, 2, 2);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    // 5 条旧条目全部保留，新条目插在顶部，总条目数=6，且不重置分页游标。
    expect(find.byType(ListTile), findsNWidgets(6));
    for (final id in const ['e-new', 'e-1', 'e-2', 'e-3', 'e-4', 'e-5']) {
      expect(find.byKey(ValueKey('subagent-$id')), findsOneWidget);
    }
    final newTop = tester.getTopLeft(find.byKey(const ValueKey('subagent-e-new'))).dy;
    final firstOldTop = tester.getTopLeft(find.byKey(const ValueKey('subagent-e-1'))).dy;
    expect(newTop, lessThan(firstOldTop), reason: '新结束条目应前插到已结束列表顶部');
    expect(
      find.byKey(const ValueKey('subagents-load-more')),
      findsNothing,
      reason: '已翻页状态下自动刷新不得重置分页游标',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('后台刷新失败：保留已加载列表并显示紧凑提示，不退化为整页错误，下次成功后提示消失', (
    tester,
  ) async {
    setPhoneView(tester);
    var shouldFail = false;
    final app = _FakeSubagentSheetApp((cursor) async {
      if (shouldFail) {
        throw StateError('网络抖动');
      }
      return {
        'revision': 1,
        'childSessionIds': const ['r-1', 'e-1'],
        'running': [_item('r-1', '运行中任务', status: 'running')],
        'ended': {
          'total': 1,
          'items': [_item('e-1', '已完成任务')],
        },
      };
    });
    app.seedSnapshot(1);

    await tester.pumpWidget(_host(app));
    await tester.tap(find.byKey(const ValueKey('open-sheet')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('subagent-r-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('subagent-e-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('subagent-list-refresh-failed')), findsNothing);

    shouldFail = true;
    app.emitRevision(1, 2, 2);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.byKey(const ValueKey('subagent-r-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('subagent-e-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('subagent-list-refresh-failed')), findsOneWidget);
    expect(find.text('刷新失败，显示的是之前加载的结果'), findsOneWidget);
    expect(find.text('子智能体加载失败'), findsNothing);

    // 下次刷新成功后提示消失。
    shouldFail = false;
    app.emitRevision(2, 3, 3);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byKey(const ValueKey('subagent-list-refresh-failed')), findsNothing);
    expect(find.byKey(const ValueKey('subagent-r-1')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('自动刷新首页与已加载列表无交集：整体换成首页并采用首页游标', (
    tester,
  ) async {
    setPhoneView(tester);
    var phase = 0;
    final app = _FakeSubagentSheetApp((cursor) async {
      if (phase == 0) {
        return {
          'revision': 1,
          'childSessionIds': const ['e-1', 'e-2'],
          'running': const [],
          'ended': {
            'total': 5,
            'nextCursor': 'cursor-old-1',
            'items': [_item('e-1', '旧一'), _item('e-2', '旧一')],
          },
        };
      }
      return {
        'revision': 2,
        'childSessionIds': const ['n-1', 'n-2'],
        'running': const [],
        'ended': {
          'total': 4,
          'nextCursor': 'cursor-new-1',
          'items': [_item('n-1', '新一'), _item('n-2', '新一')],
        },
      };
    });
    app.seedSnapshot(1);

    await tester.pumpWidget(_host(app));
    await tester.tap(find.byKey(const ValueKey('open-sheet')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('subagent-e-1')), findsOneWidget);

    phase = 1;
    app.emitRevision(1, 2, 2);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.byKey(const ValueKey('subagent-n-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('subagent-n-2')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('subagent-e-1')),
      findsNothing,
      reason: '无交集无法证明中间没有漏条，旧列表整体换成首页',
    );
    expect(
      find.byKey(const ValueKey('subagents-load-more')),
      findsOneWidget,
      reason: '采用首页游标，翻页入口按新游标露出',
    );
    expect(find.textContaining('2/4'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('「加载更多」在途时自动刷新换了首页：旧页回包丢弃，不混拼、不盖新游标', (
    tester,
  ) async {
    setPhoneView(tester);
    final moreGate = Completer<Map<String, dynamic>?>();
    var phase = 0;
    final app = _FakeSubagentSheetApp((cursor) async {
      if (cursor == 'cursor-old-1') return moreGate.future;
      if (phase == 0) {
        return {
          'revision': 1,
          'childSessionIds': const ['e-1', 'e-2'],
          'running': const [],
          'ended': {
            'total': 6,
            'nextCursor': 'cursor-old-1',
            'items': [_item('e-1', '旧一'), _item('e-2', '旧一')],
          },
        };
      }
      return {
        'revision': 2,
        'childSessionIds': const ['n-1', 'n-2'],
        'running': const [],
        'ended': {
          'total': 8,
          'nextCursor': 'cursor-new-1',
          'items': [_item('n-1', '新一'), _item('n-2', '新一')],
        },
      };
    });
    app.seedSnapshot(1);

    await tester.pumpWidget(_host(app));
    await tester.tap(find.byKey(const ValueKey('open-sheet')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('subagents-load-more')));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('加载中…'), findsOneWidget, reason: '前置：分页在途');

    phase = 1;
    app.emitRevision(1, 2, 2);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byKey(const ValueKey('subagent-n-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('subagent-e-1')), findsNothing);

    // 旧分页回包到达（带旧列表的尾部游标 null）：属于换下来的列表，丢弃。
    moreGate.complete({
      'revision': 1,
      'childSessionIds': const ['e-3'],
      'running': const [],
      'ended': {'total': 6, 'items': [_item('e-3', '旧一')]},
    });
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('subagent-n-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('subagent-n-2')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('subagent-e-3')),
      findsNothing,
      reason: '旧页条目不得拼到新首页后面',
    );
    expect(
      find.byKey(const ValueKey('subagents-load-more')),
      findsOneWidget,
      reason: '新首页的翻页入口不得被旧游标抹掉',
    );
    expect(find.textContaining('2/8'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('空列表态下后台刷新失败：提示照常显示并可手动重试，不让人误以为没有子智能体', (
    tester,
  ) async {
    setPhoneView(tester);
    var shouldFail = false;
    var items = const <Map<String, dynamic>>[];
    final app = _FakeSubagentSheetApp((cursor) async {
      if (shouldFail) throw StateError('网络抖动');
      return {
        'revision': 1,
        'childSessionIds': const [],
        'running': const [],
        'ended': {'total': items.length, 'items': items},
      };
    });
    app.seedSnapshot(1);

    await tester.pumpWidget(_host(app));
    await tester.tap(find.byKey(const ValueKey('open-sheet')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('subagents-empty')), findsOneWidget);
    expect(find.byKey(const ValueKey('subagent-list-refresh-failed')), findsNothing);

    shouldFail = true;
    app.emitRevision(1, 2, 2);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(
      find.byKey(const ValueKey('subagent-list-refresh-failed')),
      findsOneWidget,
      reason: '空列表态同样要能看到刷新失败——否则「还没有子智能体」被当成最新结果',
    );
    expect(find.text('子智能体加载失败'), findsNothing);

    // 手动重试成功：提示消失，列表显示刷新出来的条目。
    shouldFail = false;
    items = [_item('e-1', '刷新出来的条目')];
    await tester.tap(find.byKey(const ValueKey('subagent-list-refresh-retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('subagent-list-refresh-failed')), findsNothing);
    expect(find.byKey(const ValueKey('subagent-e-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('subagents-empty')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('首载在途收到 revision 变化：首载结束后自动补拉第二次并展示最新数据', (
    tester,
  ) async {
    setPhoneView(tester);
    final firstLoad = Completer<Map<String, dynamic>?>();
    var callIndex = 0;
    final app = _FakeSubagentSheetApp((cursor) {
      callIndex++;
      if (callIndex == 1) {
        return firstLoad.future;
      }
      return Future.value({
        'revision': 2,
        'childSessionIds': const ['c-v2'],
        'running': const [],
        'ended': {
          'total': 1,
          'items': [_item('c-v2', '第二次拉取最新子智能体')],
        },
      });
    });
    app.seedSnapshot(1);

    await tester.pumpWidget(_host(app));
    await tester.tap(find.byKey(const ValueKey('open-sheet')));
    // 推进弹层入场与首帧后回调，使首载进入在途态（加载转圈不能 pumpAndSettle）。
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(app.loadCalls, 1);

    // 首载尚未返回期间，快照 revision 发生变化。
    app.emitRevision(1, 2, 2);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    // 放行首载（返回旧数据）。
    firstLoad.complete({
      'revision': 1,
      'childSessionIds': const ['c-v1'],
      'running': const [],
      'ended': {
        'total': 1,
        'items': [_item('c-v1', '首载旧子智能体')],
      },
    });
    await tester.pumpAndSettle();

    expect(app.loadCalls, 2, reason: '首载在途期间的 revision 变更应触发补拉');
    expect(find.byKey(const ValueKey('subagent-c-v2')), findsOneWidget);
    expect(find.textContaining('第二次拉取最新子智能体'), findsOneWidget);
    expect(find.byKey(const ValueKey('subagent-c-v1')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('英文模式下刷新失败提示正确本地化且无缺词', (tester) async {
    L10n.resetForTest();
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    addTearDown(L10n.resetForTest);
    setPhoneView(tester);

    var shouldFail = false;
    final app = _FakeSubagentSheetApp((cursor) async {
      if (shouldFail) {
        throw StateError('network error');
      }
      return {
        'revision': 1,
        'childSessionIds': const ['e-1'],
        'running': const [],
        'ended': {
          'total': 1,
          'items': [_item('e-1', 'Done Task')],
        },
      };
    });
    app.seedSnapshot(1);

    await tester.pumpWidget(_host(app));
    await tester.tap(find.byKey(const ValueKey('open-sheet')));
    await tester.pumpAndSettle();

    shouldFail = true;
    app.emitRevision(1, 2, 2);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.byKey(const ValueKey('subagent-list-refresh-failed')), findsOneWidget);
    expect(
      find.text('Refresh failed — showing previously loaded results'),
      findsOneWidget,
    );
    expect(find.text('刷新失败，显示的是之前加载的结果'), findsNothing);
    expect(L10n.missingTranslations, isEmpty);
    expect(tester.takeException(), isNull);
  });

  // 真字体渲染采集（人工目检用）：后台刷新失败的紧凑提示行，深浅各一张。
  for (final brightness in Brightness.values) {
    testWidgets('采集：子智能体弹层刷新失败提示（${brightness.name}）', (tester) async {
      setPhoneView(tester);
      var shouldFail = false;
      final app = _FakeSubagentSheetApp((cursor) async {
        if (shouldFail) throw StateError('网络抖动');
        return {
          'revision': 1,
          'childSessionIds': const ['r-1', 'e-1'],
          'running': [_item('r-1', '正在检索代码库', status: 'running')],
          'ended': {
            'total': 1,
            'items': [_item('e-1', '已完成任务')],
          },
        };
      });
      app.seedSnapshot(1);

      await tester.pumpWidget(
        RepaintBoundary(
          key: realFontShotKey,
          child: _host(app, theme: reviewTheme(brightness)),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open-sheet')));
      await tester.pumpAndSettle();

      shouldFail = true;
      app.emitRevision(1, 2, 2);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(
        find.byKey(const ValueKey('subagent-list-refresh-failed')),
        findsOneWidget,
      );
      await snapWithRealFonts(
        tester,
        'review-fix-sheet-refresh-failed-${brightness.name}',
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('采集：空列表态刷新失败提示与重试钮（${brightness.name}）', (tester) async {
      setPhoneView(tester);
      var shouldFail = false;
      final app = _FakeSubagentSheetApp((cursor) async {
        if (shouldFail) throw StateError('网络抖动');
        return {
          'revision': 1,
          'childSessionIds': const [],
          'running': const [],
          'ended': {'total': 0, 'items': const []},
        };
      });
      app.seedSnapshot(1);

      await tester.pumpWidget(
        RepaintBoundary(
          key: realFontShotKey,
          child: _host(app, theme: reviewTheme(brightness)),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open-sheet')));
      await tester.pumpAndSettle();

      shouldFail = true;
      app.emitRevision(1, 2, 2);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(
        find.byKey(const ValueKey('subagent-list-refresh-failed')),
        findsOneWidget,
      );
      await snapWithRealFonts(
        tester,
        'review-fix-sheet-refresh-failed-empty-${brightness.name}',
      );
      await tester.pumpWidget(const SizedBox());
    });
  }
}
