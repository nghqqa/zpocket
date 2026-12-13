// 发布前审查修复回归（会话页）：
// - 编辑重发：复核失败 / 服务端拦截后带着已输入文本回到编辑框；带文件
//   回退的请求超时按「结果未知」提示而不是「编辑失败」；
// - 「最新一轮文件改动」入口在缓存预渲期同样出现；打开弹层前收起键盘；
// - 带附件的新建发送在建出任务后失败/取消：明示空任务仍在；附件上传
//   等待期退页 / 断线快速失败，不空转到超时；
// - 撤销文件改动预检在途时页面卸载：不对失活 context 弹确认框。
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/cache_policy.dart';
import 'package:zpocket/state/draft_store.dart';
import 'package:zpocket/transport/channel_client.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/rpc_frame_transport.dart';
import 'package:zpocket/transport/z_transport.dart' show AccountV2Profile;
import 'package:zpocket/ui/conversation_file_summary_card.dart';
import 'package:zpocket/ui/conversation_message_cells.dart';
import 'package:zpocket/ui/conversation_page.dart';
import 'package:zpocket/ui/voice_input_sheet.dart'
    show debugVoiceRecognitionAvailable;

import 'real_font_snapshot.dart';

base class _FakePlatformFile extends PlatformFile {
  _FakePlatformFile(this.name, [List<int>? content])
    : _bytes = Uint8List.fromList(content ?? const [65, 66, 67]);

  @override
  final String name;
  final Uint8List _bytes;

  @override
  Uri get uri => Uri.file('/tmp/$name');
  @override
  Never get xFile => throw UnimplementedError();
  @override
  int? lengthSync() => _bytes.length;
  @override
  Future<int?> length() async => _bytes.length;
  @override
  Future<Uint8List> readAsBytes() async => _bytes;
  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(_bytes);
}

class _MemDraftStore extends DraftStore {
  _MemDraftStore() : super(Directory.systemTemp);

  @override
  Future<ComposerDraft?> read(DraftIdentity identity) async => null;

  @override
  Future<void> save(ComposerDraft draft) async {}

  @override
  Future<void> delete(DraftIdentity identity, {int? expectedRevision}) async {}

  @override
  Future<void> flush() async {}

  @override
  Future<void> close() async {}
}

class _Bridge implements BridgeSession {
  @override
  Map<String, dynamic>? get projectIntent => null;
  @override
  Map<String, dynamic>? get taskIntent => null;
  @override
  final ValueNotifier<String?> degraded = ValueNotifier(null);
  @override
  final ValueNotifier<int> recovered = ValueNotifier(0);
  @override
  Future<void> waitHealthy({
    Duration timeout = const Duration(seconds: 45),
  }) async {}
  @override
  Map<String, dynamic> get bridge => const {};
  @override
  RpcFrameTransport get transport => throw UnimplementedError();
  @override
  ChannelClient get channels => throw UnimplementedError();
  @override
  String? get workspaceKey => 'ws-fix';
  @override
  String? get initialTaskId => null;
  @override
  ConversationTransport conversation(
    Map<String, dynamic> scope, {
    void Function(String line)? onLog,
  }) => throw UnimplementedError();
  @override
  void dispose() {}
}

class _Transport extends ConversationTransport {
  _Transport({this.uploadGate}) : super(session: _Bridge(), scope: const {});

  Completer<void>? uploadGate;
  int uploadCalls = 0;

  @override
  Future<Map<String, dynamic>> attachmentPut(
    String sessionId, {
    required String fileName,
    required String mime,
    required Uint8List bytes,
    void Function(double progress)? onProgress,
  }) async {
    uploadCalls++;
    onProgress?.call(0.5);
    if (uploadGate != null) await uploadGate!.future;
    onProgress?.call(1.0);
    return {
      'ref': 'att-uploaded-$uploadCalls',
      'fileName': fileName,
      'mime': mime,
      'bytes': bytes.length,
    };
  }
}

class _Sub implements ConversationSubscription {
  @override
  final String sessionId = 's1';
  @override
  final ConversationState state = ConversationState();
  @override
  bool get hasLiveFrames => true;
  @override
  String? get subscriptionId => 'sub-fix';
  @override
  bool get isDisposed => false;
  @override
  String get topic => 'conversation/s1';
  @override
  Future<void> dispose() async {}
}

/// 可编辑、可回退文件的一轮：turnHeader 带文件改动与回退能力位，userInput
/// 带编辑能力位。
void _seedEditableTurn(ConversationState state, {String phase = 'completed'}) {
  state.applySeed(
    ConversationSeed(
      rows: [
        {
          'rowId': 1,
          'kind': 'turnHeader',
          'turnId': 't1',
          'entityId': 'th-1',
          'state': phase == 'running' ? 'running' : 'completedSuccess',
          'createdAt': 1700000000000,
          'fileChanges': {
            'files': 2,
            'additions': 10,
            'deletions': 2,
            'state': 'active',
          },
          'actions': const {'canRewindFiles': true},
        },
        const {
          'rowId': 2,
          'kind': 'userInput',
          'turnId': 't1',
          'entityId': 'msg-1',
          'text': '修改配置文件',
          'createdAt': 1700000000001,
          'actions': {'canEdit': true, 'editDisposition': 'rewind'},
        },
        const {
          'rowId': 3,
          'kind': 'assistantText',
          'turnId': 't1',
          'entityId': 'a-1',
          'state': 'complete',
          'text': '已修改完成',
          'createdAt': 1700000000100,
        },
      ],
      logEpoch: 'e1',
      seq: 3,
      firstRowId: 1,
      totalCount: 3,
      snapshot: {
        'title': '编辑重发测试',
        'control': {'phase': phase},
      },
    ),
  );
}

Map<String, dynamic> _latestHeader() => {
  'rowId': 1,
  'kind': 'turnHeader',
  'turnId': 't1',
  'entityId': 'th-1',
  'state': 'completedSuccess',
  'fileChanges': {
    'files': 2,
    'additions': 14,
    'deletions': 3,
    'state': 'active',
    'version': 2,
  },
  'actions': const {'canRewindFiles': true},
};

Map<String, dynamic> _snapshotWithLatest() => {
  'toSeq': 5,
  'payload': {
    'kind': 'snapshot',
    'snapshot': {
      'logEpoch': 'e1',
      'revision': 5,
      'title': '文件改动审查',
      'control': const {'phase': 'completed'},
      'latestFileChanges': _latestHeader(),
      'goal': {
        'objective': '测试目标',
        'status': 'active',
        'timeUsedSeconds': 1,
      },
      'plan': {
        'items': [
          {'id': 'a', 'content': '实现状态区', 'status': 'inProgress'},
          {'id': 'b', 'content': '验收', 'status': 'pending'},
        ],
      },
      'rows': {
        'firstRowId': 1,
        'totalCount': 2,
        'window': const [
          {
            'rowId': 4,
            'kind': 'userInput',
            'turnId': 't2',
            'entityId': 'u-2',
            'text': '刚才改了什么？',
            'createdAt': 1700000001000,
          },
          {
            'rowId': 5,
            'kind': 'assistantText',
            'turnId': 't2',
            'entityId': 'a-2',
            'state': 'complete',
            'text': '本轮仅为说明，没有再修改代码。',
            'createdAt': 1700000002000,
          },
        ],
      },
    },
  },
};

/// 缓存预渲用的会话缓存条目：与 [_snapshotWithLatest] 同一份文件改动，
/// 订阅快照到达前页面先展示它。
SessionCacheEntry _cacheEntryWithLatest({
  Map<String, dynamic>? contextWindow,
}) => SessionCacheEntry(
  deviceSid: 'dev-fix',
  sessionId: 's1',
  rows: const [
    {
      'rowId': 4,
      'kind': 'userInput',
      'turnId': 't2',
      'entityId': 'u-2',
      'text': '刚才改了什么？',
      'createdAt': 1700000001000,
    },
    {
      'rowId': 5,
      'kind': 'assistantText',
      'turnId': 't2',
      'entityId': 'a-2',
      'state': 'complete',
      'text': '本轮仅为说明，没有再修改代码。',
      'createdAt': 1700000002000,
    },
  ],
  logEpoch: 'e1',
  lastSeq: 5,
  firstRowId: 4,
  totalCount: 2,
  snapshotControl: {
    'title': '文件改动审查',
    'control': const {'phase': 'completed'},
    'latestFileChanges': _latestHeader(),
    if (contextWindow != null)
      'usage': {'contextWindow': contextWindow},
  },
  savedAt: DateTime.now().millisecondsSinceEpoch,
  byteSize: 1024,
);

class _App extends AppState {
  _App({super.draftStore, this.uploadGate}) {
    activeProfile = AccountV2Profile(
      deviceSid: 'dev-fix',
      accountId: 'acc-fix',
      label: '测试电脑',
      addedAt: DateTime.fromMillisecondsSinceEpoch(0),
    );
    _conv = _Transport(uploadGate: uploadGate);
  }

  final sub = _Sub();
  bool online = true;
  LinkPhase? phaseOverride;
  Completer<void>? uploadGate;
  Object? sendError;
  late final _Transport _conv;
  Completer<Map<String, dynamic>?>? rewindPreviewGate;
  SessionCacheEntry? cacheEntry;
  bool seedOnOpen = true;

  final List<String?> createFirstTexts = [];
  final List<({String sessionId, String text, List<Map<String, dynamic>>? attachments})>
  sentPayloads = [];
  final List<({String newText, String? workspaceMode, String? replacementKind})> editCalls = [];
  Future<dynamic> Function(String newText, String? workspaceMode, String? replacementKind)?
  editHandler;

  int get uploadCalls => _conv.uploadCalls;

  @override
  BridgeSession? get bridge => online ? _Bridge() : null;

  @override
  LinkPhase get phase =>
      phaseOverride ?? (online ? LinkPhase.online : LinkPhase.offline);

  @override
  ConversationTransport? get conversation => online ? _conv : null;

  @override
  Map<String, dynamic>? get activeWorkspace => const {
    'workspaceIdentity': 'ws-fix',
    'workspacePath': '/example-workspace',
  };

  @override
  String? get activeProjectId => 'proj-fix';

  @override
  Future<({List<int> bytes, String? mediaType})> attachmentRead(
    String sessionId,
    String ref, {
    Map<String, dynamic>? target,
    int? attachmentIndex,
  }) async => (bytes: const [1, 2, 3, 4], mediaType: 'image/png');

  @override
  Future<SessionCacheEntry?> readSessionCache(String id) async => cacheEntry;

  @override
  Future<ConversationSubscription> ensureConversation(
    String sessionId, {
    Object? seedCacheEntry,
  }) async {
    if (seedOnOpen) _seedEditableTurn(sub.state);
    return sub;
  }

  @override
  Future<String> createSession(
    String? firstText, {
    Map<String, dynamic>? config,
  }) async {
    createFirstTexts.add(firstText);
    return 's-created';
  }

  @override
  Future<dynamic> sendText(
    String sessionId,
    String text, {
    Map<String, dynamic>? modelSelection,
    String? mode,
    bool? planEnabled,
    List<Map<String, dynamic>>? attachments,
    String? heldQueueDisposition,
    List<String>? expectedHeldQueueItemIds,
    String? replayCommandId,
  }) async {
    if (sendError != null) throw sendError!;
    sentPayloads.add((sessionId: sessionId, text: text, attachments: attachments));
    return const {'status': 'accepted'};
  }

  @override
  Future<dynamic> editUserQuery(
    String sessionId,
    Map<String, dynamic> target,
    String newText, {
    String? workspaceMode,
    String? replacementKind,
  }) async {
    editCalls.add((newText: newText, workspaceMode: workspaceMode, replacementKind: replacementKind));
    if (editHandler != null) return editHandler!(newText, workspaceMode, replacementKind);
    return {
      'status': 'accepted',
      'result': {
        'type': 'editUserQuery',
        'disposition': 'rewind',
        'sessionId': sessionId,
        'replacementKind': 'sendText',
      },
    };
  }

  @override
  Future<dynamic> fileRewindPreview(
    String sessionId, {
    required Map<String, dynamic> target,
  }) async {
    final gate = rewindPreviewGate;
    if (gate != null) return gate.future;
    return {
      'canApply': true,
      'safeFiles': const [],
      'unsafeFiles': const [],
      'ignoredFiles': const [],
    };
  }
}

Widget _host(
  _App app,
  String? sessionId, {
  String title = '审查修复测试',
  Brightness brightness = Brightness.light,
  bool shot = false,
}) {
  final child = AppStateScope(
    app: app,
    child: MaterialApp(
      key: ValueKey('${identityHashCode(app)}-${sessionId ?? 'draft'}-$title'),
      theme: reviewTheme(brightness),
      home: ConversationPage(sessionId: sessionId, title: title),
    ),
  );
  return shot ? RepaintBoundary(key: realFontShotKey, child: child) : child;
}

Future<void> _pump(WidgetTester tester, [int times = 10, int ms = 100]) async {
  for (var i = 0; i < times; i++) {
    await tester.pump(Duration(milliseconds: ms));
  }
}

Future<void> _openEditDialog(WidgetTester tester) async {
  final bubbleRect = tester.getRect(find.byType(UserBubble));
  await tester.longPressAt(Offset(bubbleRect.right - 4, bubbleRect.top + 4));
  await tester.pumpAndSettle();
  await tester.tap(find.text('编辑并重发'));
  await tester.pumpAndSettle();
}

Future<void> _pickAttachment(WidgetTester tester) async {
  ConversationPage.debugPickFiles = () async => [
    _FakePlatformFile('note.txt', [1, 2, 3]),
  ];
  await tester.tap(find.byKey(const ValueKey('add-trigger')));
  await _pump(tester, 6, 50);
  await tester.tap(find.byKey(const ValueKey('add-attachment')));
  await _pump(tester, 8, 50);
}

const _runningFrame = {
  'fromSeq': 3,
  'toSeq': 4,
  'payload': {
    'kind': 'deltas',
    'deltas': [
      {
        'op': 'state.updated',
        'patch': {
          'control': {'phase': 'running'},
        },
      },
    ],
  },
};

void main() {
  setUpAll(loadRealFonts);
  setUp(() {
    debugVoiceRecognitionAvailable = false;
  });
  tearDown(() {
    ConversationPage.debugPickFiles = null;
    debugVoiceRecognitionAvailable = null;
  });

  Future<void> setSize(WidgetTester tester) async {
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  /// 走到「编辑框已输入新文本 + 勾选回退 + 重发 → 二次确认框在场」。
  Future<_App> setUpRewindConfirm(
    WidgetTester tester, {
    bool shot = false,
    Brightness brightness = Brightness.light,
  }) async {
    final app = _App();
    await tester.pumpWidget(
      _host(app, 's1', title: '编辑重发测试', shot: shot, brightness: brightness),
    );
    await _pump(tester, 12);
    await _openEditDialog(tester);
    await tester.enterText(find.byType(TextField).last, '改后的提问');
    await tester.tap(find.byKey(const ValueKey('edit-rewind-files-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重发'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('edit-rewind-confirm-dialog')),
      findsOneWidget,
    );
    return app;
  }

  testWidgets('复核失败（会话转运行）：带着已输入文本回到编辑框，回退开关不再提供', (
    tester,
  ) async {
    await setSize(tester);
    final app = _App();
    await tester.pumpWidget(
      _host(app, 's1', title: '编辑重发测试', shot: true),
    );
    await _pump(tester, 12);
    await _openEditDialog(tester);
    await tester.enterText(find.byType(TextField).last, '改后的提问');
    await tester.tap(find.byKey(const ValueKey('edit-rewind-files-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重发'));
    await tester.pumpAndSettle();

    app.sub.state.applyFrame(_runningFrame, onGap: () {});
    await tester.tap(find.byKey(const ValueKey('edit-rewind-confirm-ok')));
    await tester.pumpAndSettle();

    expect(find.text('会话状态已变化，无法回退文件改动'), findsOneWidget);
    expect(app.editCalls, isEmpty, reason: '运行态下绝不下发回退');
    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller!.text,
      '改后的提问',
      reason: '用户已输入的替换文本不得丢失',
    );
    expect(
      find.byKey(const ValueKey('edit-rewind-files-toggle')),
      findsNothing,
      reason: '目标轮已不可回退，开关不再提供',
    );
    await snapWithRealFonts(tester, 'review-fix-edit-reopened-light');

    await tester.tap(find.text('重发'));
    await tester.pumpAndSettle();
    expect(app.editCalls, hasLength(1));
    expect(app.editCalls.single.newText, '改后的提问');
    expect(app.editCalls.single.workspaceMode, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('服务端拦截回退后点取消：保持编辑态（文本回编辑框），可改选不带回退重发', (
    tester,
  ) async {
    await setSize(tester);
    final app = await setUpRewindConfirm(tester);
    app.editHandler = (newText, mode, replacementKind) async => {
      'status': 'accepted',
      'result': {
        'type': 'editUserQuery',
        'disposition': mode == 'rewind' ? 'blocked' : 'rewind',
        'reasonCode': 'guard.workspaceRewindUnsafeFiles',
        'preview': {
          'canApply': false,
          'safeFiles': const [],
          'unsafeFiles': const [
            {'path': 'lib/app.dart'},
          ],
          'ignoredFiles': const [],
        },
      },
    };
    await tester.tap(find.byKey(const ValueKey('edit-rewind-confirm-ok')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('edit-rewind-blocked-dialog')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('edit-rewind-blocked-cancel')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller!.text,
      '改后的提问',
      reason: '拦截提示框点取消=保持编辑态',
    );
    expect(
      find.byKey(const ValueKey('edit-rewind-files-toggle')),
      findsNothing,
    );

    await tester.tap(find.text('重发'));
    await tester.pumpAndSettle();
    expect(app.editCalls, hasLength(2));
    expect(app.editCalls.last.workspaceMode, isNull);
    expect(app.editCalls.last.newText, '改后的提问');
    expect(tester.takeException(), isNull);
  });

  testWidgets('带文件回退的编辑请求超时：按「结果未知」提示核对，不报「编辑失败」', (
    tester,
  ) async {
    await setSize(tester);
    final app = await setUpRewindConfirm(
      tester,
      shot: true,
      brightness: Brightness.dark,
    );
    app.editHandler = (newText, mode, replacementKind) async =>
        throw TimeoutException('editUserQuery timed out');

    await tester.tap(find.byKey(const ValueKey('edit-rewind-confirm-ok')));
    await tester.pumpAndSettle();

    expect(
      find.text('结果未知：无法确认编辑是否已生效，请核对会话与文件'),
      findsOneWidget,
    );
    expect(find.textContaining('编辑失败：'), findsNothing);
    await snapWithRealFonts(tester, 'review-fix-edit-result-unknown-dark');
    expect(tester.takeException(), isNull);
  });

  testWidgets('带文件回退的编辑响应帧丢失：同样按「结果未知」提示核对', (tester) async {
    await setSize(tester);
    final app = await setUpRewindConfirm(tester);
    app.editHandler = (newText, mode, replacementKind) async =>
        throw StateError('response frame lost (relay seq gap)');

    await tester.tap(find.byKey(const ValueKey('edit-rewind-confirm-ok')));
    await tester.pumpAndSettle();

    expect(
      find.text('结果未知：无法确认编辑是否已生效，请核对会话与文件'),
      findsOneWidget,
      reason: '响应帧丢失≠未生效，与超时同口径',
    );
    expect(find.textContaining('编辑失败：'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('拦截回退后改选「保留文件并重发」超时：按普通编辑失败提示，不误导核对文件', (
    tester,
  ) async {
    await setSize(tester);
    final app = await setUpRewindConfirm(tester);
    app.editHandler = (newText, mode, replacementKind) async {
      if (mode == 'rewind') {
        return {
          'status': 'accepted',
          'result': {
            'type': 'editUserQuery',
            'disposition': 'blocked',
            'reasonCode': 'guard.workspaceRewindUnsafeFiles',
            'preview': {
              'canApply': false,
              'safeFiles': const [],
              'unsafeFiles': const [
                {'path': 'lib/app.dart'},
              ],
              'ignoredFiles': const [],
            },
          },
        };
      }
      throw TimeoutException('editUserQuery timed out');
    };

    await tester.tap(find.byKey(const ValueKey('edit-rewind-confirm-ok')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('edit-rewind-blocked-dialog')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('edit-rewind-blocked-preserve')));
    await tester.pumpAndSettle();

    expect(app.editCalls, hasLength(2));
    expect(app.editCalls.last.workspaceMode, isNull);
    expect(
      find.textContaining('编辑失败：'),
      findsOneWidget,
      reason: '不带回退的请求失败文案维持普通编辑口径',
    );
    expect(
      find.textContaining('结果未知'),
      findsNothing,
      reason: '文件未被改动，不得提示用户核对文件',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('回退确认框点取消：回到编辑框并保留文本，回退开关照旧可选', (
    tester,
  ) async {
    await setSize(tester);
    final app = await setUpRewindConfirm(
      tester,
      shot: true,
      brightness: Brightness.light,
    );

    await tester.tap(find.byKey(const ValueKey('edit-rewind-confirm-cancel')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('edit-rewind-confirm-dialog')),
      findsNothing,
    );
    expect(app.editCalls, isEmpty, reason: '取消确认不得下发');
    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller!.text,
      '改后的提问',
      reason: '只是取消本次回退确认，编辑文本不得丢失',
    );
    expect(
      find.byKey(const ValueKey('edit-rewind-files-toggle')),
      findsOneWidget,
      reason: '回退开关照旧可选（可改选不带回退重发）',
    );
    await snapWithRealFonts(tester, 'review-fix-edit-confirm-cancel-light');

    // 改选不带回退直接重发：正常发出。
    await tester.tap(find.text('重发'));
    await tester.pumpAndSettle();
    expect(app.editCalls, hasLength(1));
    expect(app.editCalls.single.workspaceMode, isNull);
    expect(app.editCalls.single.newText, '改后的提问');
    expect(tester.takeException(), isNull);
  });

  testWidgets('「最新一轮文件改动」入口在缓存预渲期同样出现', (tester) async {
    await setSize(tester);
    final app = _App()
      ..seedOnOpen = false
      ..cacheEntry = _cacheEntryWithLatest();
    await tester.pumpWidget(_host(app, 's1', title: '文件改动审查'));
    await _pump(tester, 12);

    expect(
      find.byKey(const ValueKey('latest-file-changes-entry')),
      findsOneWidget,
      reason: '订阅快照到达前（缓存预渲）入口不得闪没',
    );
  });

  testWidgets('缓存预渲期点上下文胶囊：详情卡与胶囊同源，不退成 0/0', (
    tester,
  ) async {
    await setSize(tester);
    final app = _App()
      ..seedOnOpen = false
      ..cacheEntry = _cacheEntryWithLatest(
        contextWindow: const {
          'usedTokens': 259000,
          'maxTokens': 500000,
          'breakdown': [
            {'source': 'messages', 'chars': 100},
          ],
        },
      );
    await tester.pumpWidget(_host(app, 's1', title: '文件改动审查'));
    await _pump(tester, 12);

    expect(find.text('52%'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('context-usage-entry')));
    await _pump(tester, 8);

    expect(
      find.textContaining('52%'),
      findsNWidgets(2),
      reason: '胶囊与详情卡必须同读缓存 52%，不能一个 52%、一个 0%',
    );
    expect(find.text('消息'), findsOneWidget, reason: '缓存 breakdown 同步入卡');
    expect(tester.takeException(), isNull);
  });

  testWidgets('开关用量详情卡保留胶囊行 ScrollPosition 与横滑偏移', (tester) async {
    await setSize(tester);
    tester.view.physicalSize = const Size(320, 806);
    final app = _App()..seedOnOpen = false;
    await tester.pumpWidget(_host(app, 's1', title: '文件改动审查'));
    app.sub.state.applyFrame(_snapshotWithLatest(), onGap: () {});
    await _pump(tester, 12);

    final scroll = find.byKey(const ValueKey('status-capsules-scroll'));
    final scrollable = find.descendant(
      of: scroll,
      matching: find.byType(Scrollable),
    );
    final before = tester.state<ScrollableState>(scrollable);
    await tester.drag(scroll, const Offset(-120, 0));
    await tester.pump();
    expect(before.position.maxScrollExtent, greaterThan(0));
    expect(before.position.pixels, greaterThan(0));
    final offset = before.position.pixels;

    await tester.tap(find.byKey(const ValueKey('status-dot')));
    await _pump(tester, 8);
    final opened = tester.state<ScrollableState>(scrollable);
    expect(opened, same(before), reason: '详情卡 Builder 不得顶替胶囊 Builder');
    expect(opened.position, same(before.position));
    expect(opened.position.pixels, moreOrLessEquals(offset));

    await tester.tap(find.byKey(const ValueKey('status-dot')));
    await _pump(tester, 8);
    final closed = tester.state<ScrollableState>(scrollable);
    expect(closed, same(before));
    expect(closed.position.pixels, moreOrLessEquals(offset));
    expect(tester.takeException(), isNull);
  });

  testWidgets('缓存预渲期点开「最新一轮文件改动」：弹层跟随缓存不落空态，快照到达后切到实时态', (
    tester,
  ) async {
    await setSize(tester);
    final app = _App()
      ..seedOnOpen = false
      ..cacheEntry = _cacheEntryWithLatest();
    await tester.pumpWidget(_host(app, 's1', title: '文件改动审查'));
    await _pump(tester, 12);
    expect(
      find.byKey(const ValueKey('latest-file-changes-entry')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('latest-file-changes-entry')));
    // 缓存预渲期页面仍有加载动效，不能 pumpAndSettle。
    await _pump(tester, 8);

    expect(find.text('最新一轮文件改动'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('latest-file-changes-sheet-empty')),
      findsNothing,
      reason: '入口条展示的是缓存预渲，点开的弹层必须跟随同一份',
    );
    int sheetFileCount() => (tester
            .widget<FileSummaryCard>(find.byType(FileSummaryCard))
            .fileChanges!['files'] as num)
        .toInt();
    expect(sheetFileCount(), 2, reason: '快照到达前显示缓存里的改动');

    // 实时快照到达（改动数已变）：弹层切到实时态。
    final live = _snapshotWithLatest();
    final liveSnapshot = (live['payload'] as Map)['snapshot'] as Map;
    final liveHeader = liveSnapshot['latestFileChanges'] as Map;
    (liveHeader['fileChanges'] as Map)['files'] = 3;
    app.sub.state.applyFrame(live, onGap: () {});
    await _pump(tester, 6);
    expect(
      find.byKey(const ValueKey('latest-file-changes-sheet-empty')),
      findsNothing,
    );
    expect(sheetFileCount(), 3, reason: '实时态就绪后弹层跟随实时态');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('键盘弹起时打开「最新一轮文件改动」弹层：先收起键盘，弹层不被键盘盖住', (
    tester,
  ) async {
    await setSize(tester);
    final app = _App()..seedOnOpen = false;
    await tester.pumpWidget(_host(app, 's1', title: '文件改动审查'));
    app.sub.state.applyFrame(_snapshotWithLatest(), onGap: () {});
    await _pump(tester, 12);
    expect(
      find.byKey(const ValueKey('latest-file-changes-entry')),
      findsOneWidget,
    );

    await tester.tap(find.byType(EditableText).first);
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue, reason: '前置：键盘已弹起');

    await tester.tap(find.byKey(const ValueKey('latest-file-changes-entry')));
    await tester.pumpAndSettle();
    expect(find.text('最新一轮文件改动'), findsOneWidget);
    expect(
      tester.testTextInput.isVisible,
      isFalse,
      reason: '打开弹层前应收起键盘',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('带附件的新建发送在建出任务后失败：错误条明示空任务仍在', (tester) async {
    await setSize(tester);
    final app = _App(draftStore: _MemDraftStore())
      ..sendError = StateError('网络中断');
    await tester.pumpWidget(_host(app, null, shot: true));
    await _pump(tester, 8, 50);
    await _pickAttachment(tester);
    await tester.tap(find.byKey(const ValueKey('send-button')));
    await _pump(tester, 12, 50);

    expect(app.createFirstTexts, hasLength(1), reason: '上传前已建出空任务');
    expect(app.sentPayloads, isEmpty);
    expect(
      find.textContaining('新任务已创建，可重试或删除'),
      findsOneWidget,
      reason: '失败后空任务仍在，须向用户明示去留',
    );
    await snapWithRealFonts(tester, 'review-fix-empty-task-hint-light');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('带附件的新建发送被取消：提示里同样明示空任务仍在', (tester) async {
    await setSize(tester);
    final app = _App(draftStore: _MemDraftStore())
      ..sendError = const SendCancelled();
    await tester.pumpWidget(_host(app, null));
    await _pump(tester, 8, 50);
    await _pickAttachment(tester);
    await tester.tap(find.byKey(const ValueKey('send-button')));
    await _pump(tester, 12, 50);

    expect(app.createFirstTexts, hasLength(1));
    expect(
      find.textContaining('已取消发送'),
      findsOneWidget,
    );
    expect(find.textContaining('新任务已创建，可重试或删除'), findsOneWidget);
  });

  testWidgets('附件上传等待期断线：快速失败并保留附件，不空转到超时', (tester) async {
    await setSize(tester);
    final gate = Completer<void>();
    final app = _App(draftStore: _MemDraftStore(), uploadGate: gate);
    await tester.pumpWidget(_host(app, 's1'));
    await _pump(tester, 8, 50);
    await _pickAttachment(tester);
    await tester.tap(find.byKey(const ValueKey('send-button')));
    for (var i = 0; i < 20 && app.uploadCalls == 0; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(app.uploadCalls, 1, reason: '前置：上传在途');

    app.online = false;
    app.notifyListeners();
    await _pump(tester, 10, 200);

    expect(
      find.textContaining('当前未连接电脑，暂无法发送附件'),
      findsOneWidget,
    );
    expect(app.sentPayloads, isEmpty);
    gate.complete();
    await _pump(tester, 4, 50);
  });

  testWidgets('附件上传等待期退页：等待立即结束，不留空转定时器', (tester) async {
    await setSize(tester);
    final gate = Completer<void>();
    final app = _App(draftStore: _MemDraftStore(), uploadGate: gate);
    await tester.pumpWidget(_host(app, 's1'));
    await _pump(tester, 8, 50);
    await _pickAttachment(tester);
    await tester.tap(find.byKey(const ValueKey('send-button')));
    for (var i = 0; i < 20 && app.uploadCalls == 0; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(app.uploadCalls, 1, reason: '前置：上传在途');

    await tester.pumpWidget(const SizedBox());
    await _pump(tester, 6, 200);
    expect(tester.takeException(), isNull);
  });

  testWidgets('撤销文件改动预检在途时页面卸载：不对失活 context 弹确认框', (
    tester,
  ) async {
    await setSize(tester);
    final gate = Completer<Map<String, dynamic>?>();
    final app = _App()..rewindPreviewGate = gate;
    await tester.pumpWidget(_host(app, 's1', title: '撤销预检'));
    await _pump(tester, 12);
    expect(find.byKey(const ValueKey('file-summary-rewind-1')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('file-summary-rewind-1')));
    await _pump(tester, 4, 50);
    await tester.pumpWidget(const SizedBox());
    await _pump(tester, 4, 50);

    gate.complete({
      'canApply': true,
      'safeFiles': const [
        {'path': 'lib/app.dart'},
      ],
      'unsafeFiles': const [],
      'ignoredFiles': const [],
    });
    await _pump(tester, 8, 50);

    expect(find.text('撤销本轮文件修改？'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
