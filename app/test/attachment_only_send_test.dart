import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/draft_store.dart';
import 'package:zpocket/state/send_queue_store.dart';
import 'package:zpocket/transport/channel_client.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/rpc_frame_transport.dart';
import 'package:zpocket/transport/z_transport.dart';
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
  _MemDraftStore([Map<String, ComposerDraft>? initial])
    : _data = {...?initial},
      super(Directory.systemTemp);

  final Map<String, ComposerDraft> _data;

  @override
  Future<ComposerDraft?> read(DraftIdentity identity) async =>
      _data[identity.key];

  @override
  Future<void> save(ComposerDraft draft) async {
    final current = _data[draft.identity.key];
    if (current != null && draft.revision < current.revision) return;
    if (draft.hasRecoverableContent) {
      _data[draft.identity.key] = draft;
    } else {
      _data.remove(draft.identity.key);
    }
  }

  @override
  Future<void> delete(DraftIdentity identity, {int? expectedRevision}) async {
    if (expectedRevision != null &&
        _data[identity.key]?.revision != expectedRevision) {
      return;
    }
    _data.remove(identity.key);
  }

  @override
  Future<void> flush() async {}

  @override
  Future<void> close() async {}
}

class _MemSendQueueStore extends SendQueueStore {
  _MemSendQueueStore() : super(File('mem-send-queue.json'));
  final Map<String, List<SendQueueEntry>> _buckets = {};

  @override
  Future<List<SendQueueEntry>> entries(SendQueueBucket bucket) async =>
      List.unmodifiable(_buckets[bucket.key] ?? const []);

  @override
  Future<void> add(SendQueueBucket bucket, SendQueueEntry entry) async {
    _buckets.putIfAbsent(bucket.key, () => []).add(entry);
  }

  @override
  Future<void> remove(SendQueueBucket bucket, String id) async {
    _buckets[bucket.key]?.removeWhere((e) => e.id == id);
  }

  @override
  Future<void> close() async {}
}

class _FakeBridge implements BridgeSession {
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
  String? get workspaceKey => 'ws-pf6';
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

class _FakeConversationTransport extends ConversationTransport {
  _FakeConversationTransport({this.uploadGate})
    : super(session: _FakeBridge(), scope: const {});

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

class _FakeSub implements ConversationSubscription {
  _FakeSub(this.sessionId);
  @override
  final String sessionId;
  @override
  final ConversationState state = ConversationState();
  @override
  bool get hasLiveFrames => true;
  @override
  String? get subscriptionId => 'sub-$sessionId';
  @override
  bool get isDisposed => false;
  @override
  String get topic => 'conversation/$sessionId';
  @override
  Future<void> dispose() async {}
}

class _Pf6App extends AppState {
  _Pf6App({
    super.draftStore,
    SendQueueStore? sendQueue,
    this.online = true,
    this.phaseOverride,
    this.controlPhase = 'completed',
    this.uploadGate,
    this.sendGate,
    this.sendError,
    this.createdSessionId = 's-created',
    this.hasLastRecord = false,
    this.onQueryLastSentCommand,
  }) {
    this.sendQueue = sendQueue;
    activeProfile = AccountV2Profile(
      deviceSid: 'dev-pf6',
      accountId: 'acc-pf6',
      label: '测试电脑',
      addedAt: DateTime.fromMillisecondsSinceEpoch(0),
    );
    _conv = _FakeConversationTransport(uploadGate: uploadGate);
  }

  final bool online;
  final LinkPhase? phaseOverride;
  final String controlPhase;
  final Completer<void>? uploadGate;
  Completer<dynamic>? sendGate;
  Object? sendError;
  final String createdSessionId;
  bool hasLastRecord;
  Future<dynamic> Function(String sessionId)? onQueryLastSentCommand;
  int compactCalls = 0;

  late final _FakeConversationTransport _conv;
  late final _FakeSub sub = _FakeSub('s1');
  final List<String?> createFirstTexts = [];
  final List<({String sessionId, String text, List<Map<String, dynamic>>? attachments})>
  sentPayloads = [];

  @override
  BridgeSession? get bridge => online ? _FakeBridge() : null;

  @override
  LinkPhase get phase =>
      phaseOverride ?? (online ? LinkPhase.online : LinkPhase.offline);

  @override
  ConversationTransport? get conversation => online ? _conv : null;

  @override
  Map<String, dynamic>? get activeWorkspace => const {
    'workspaceIdentity': 'ws-pf6',
    'workspacePath': '/example-workspace',
  };

  @override
  String? get activeProjectId => 'proj-pf6';

  @override
  Future<({List<int> bytes, String? mediaType})> attachmentRead(
    String sessionId,
    String ref, {
    Map<String, dynamic>? target,
    int? attachmentIndex,
  }) async => (bytes: const [1, 2, 3, 4], mediaType: 'image/png');

  @override
  Future<ConversationSubscription> ensureConversation(
    String sessionId, {
    Object? seedCacheEntry,
  }) async {
    sub.state.applySeed(
      ConversationSeed(
        rows: const [],
        logEpoch: 'e1',
        seq: 0,
        firstRowId: null,
        totalCount: 0,
        snapshot: {
          'title': '测试会话',
          'control': {'phase': controlPhase},
        },
      ),
    );
    return sub;
  }

  @override
  Future<String> createSession(
    String? firstText, {
    Map<String, dynamic>? config,
  }) async {
    createFirstTexts.add(firstText);
    return createdSessionId;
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
    if (sendGate != null) await sendGate!.future;
    if (sendError != null) throw sendError!;
    sentPayloads.add((
      sessionId: sessionId,
      text: text,
      attachments: attachments,
    ));
    return const {'status': 'accepted'};
  }

  @override
  bool hasLastCommandRecord(String sessionId) => hasLastRecord;

  @override
  Future<dynamic> queryLastSentCommand(String sessionId) async =>
      onQueryLastSentCommand?.call(sessionId);

  @override
  Future<dynamic> sendCompact(String sessionId) async {
    compactCalls++;
    return const {'status': 'accepted'};
  }
}

DraftIdentity _sessionDraftId([String session = 's1']) => DraftIdentity.session(
  deviceSid: 'dev-pf6',
  accountId: 'acc-pf6',
  workspaceKey: 'ws-pf6',
  sessionId: session,
);

Widget _host(_Pf6App app, String? sessionId) => AppStateScope(
  app: app,
  child: MaterialApp(
    theme: buildAppTheme(),
    home: ConversationPage(
      key: ValueKey('${identityHashCode(app)}-${sessionId ?? 'draft'}'),
      sessionId: sessionId,
      title: '测试会话',
    ),
  ),
);

Future<void> _pump(WidgetTester tester, [int times = 8]) async {
  for (var i = 0; i < times; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _pickDemoAttachment(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('add-trigger')));
  await _pump(tester, 6);
  await tester.tap(find.byKey(const ValueKey('add-attachment')));
  await _pump(tester, 8);
}

void main() {
  setUpAll(loadRealFonts);
  tearDown(() {
    L10n.resetForTest();
    debugVoiceRecognitionAvailable = null;
    ConversationPage.debugPickFiles = null;
  });

  testWidgets('附件上限 10：一次选 11 个只接入前 10 个，第 11 个有明确提示', (
    tester,
  ) async {
    ConversationPage.debugPickFiles = () async => [
      for (var i = 0; i < 11; i++) _FakePlatformFile('file-$i.txt'),
    ];
    final app = _Pf6App(draftStore: _MemDraftStore());
    await tester.pumpWidget(_host(app, 's1'));
    await _pump(tester);

    await _pickDemoAttachment(tester);

    expect(
      find.textContaining('file-9.txt'),
      findsOneWidget,
      reason: '第 10 个允许接入（官方 4.2.0 上限）',
    );
    expect(
      find.textContaining('file-10.txt'),
      findsNothing,
      reason: '第 11 个不得进入待发送区',
    );
    expect(find.text('最多 10 个附件'), findsOneWidget);
  });

  testWidgets('语音可用时空正文+附件：主按钮为发送箭头，点按发出纯附件且不触发语音，移除后恢复麦克风', (
    tester,
  ) async {
    debugVoiceRecognitionAvailable = true;
    ConversationPage.debugPickFiles = () async => [
      _FakePlatformFile('shot.txt', [65, 66, 67]),
    ];
    final app = _Pf6App(draftStore: _MemDraftStore());
    await tester.pumpWidget(_host(app, 's1'));
    await _pump(tester);

    // 初始无正文无附件：麦克风
    expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
    expect(find.byIcon(Icons.arrow_upward), findsNothing);

    await _pickDemoAttachment(tester);

    // 选入附件后：主按钮变为发送箭头，不再是麦克风
    expect(find.byIcon(Icons.arrow_upward), findsOneWidget);
    expect(find.byIcon(Icons.mic_rounded), findsNothing);

    // 移除最后一个附件后：恢复麦克风
    await tester.tap(find.byIcon(Icons.close).first);
    await _pump(tester, 4);
    expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
    expect(find.byIcon(Icons.arrow_upward), findsNothing);

    // 再次选入并直接点发送：发出纯附件，不弹语音 BottomSheet
    await _pickDemoAttachment(tester);
    expect(find.byIcon(Icons.arrow_upward), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('send-button')));
    await _pump(tester, 10);

    expect(find.byType(BottomSheet), findsNothing, reason: '不得落入语音输入面板');
    expect(app.sentPayloads, hasLength(1));
    expect(app.sentPayloads.single.sessionId, 's1');
    expect(app.sentPayloads.single.text, '');
    expect(app.sentPayloads.single.attachments, hasLength(1));
    expect(app.sentPayloads.single.attachments!.single['fileName'], 'shot.txt');
    // 发送成功后附件清空，恢复麦克风
    expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
  });

  testWidgets('语音不可用时空正文+附件：主按钮为可点发送箭头并可发送纯附件', (tester) async {
    debugVoiceRecognitionAvailable = false;
    ConversationPage.debugPickFiles = () async => [
      _FakePlatformFile('spec.txt', [1, 2, 3]),
    ];
    final app = _Pf6App(draftStore: _MemDraftStore());
    await tester.pumpWidget(_host(app, 's1'));
    await _pump(tester);

    expect(
      tester.widget<IconButton>(find.byKey(const ValueKey('send-button'))).onPressed,
      isNull,
    );

    await _pickDemoAttachment(tester);
    final sendBtn = tester.widget<IconButton>(
      find.byKey(const ValueKey('send-button')),
    );
    expect(sendBtn.onPressed, isNotNull);

    await tester.tap(find.byKey(const ValueKey('send-button')));
    await _pump(tester, 10);

    expect(app.sentPayloads, hasLength(1));
    expect(app.sentPayloads.single.text, '');
    expect(app.sentPayloads.single.attachments!.single['fileName'], 'spec.txt');
  });

  testWidgets('草稿恢复出的纯附件：可直发；失效本地附件仍拦截发送', (tester) async {
    debugVoiceRecognitionAvailable = true;
    final store = _MemDraftStore({
      _sessionDraftId().key: ComposerDraft(
        identity: _sessionDraftId(),
        text: '',
        attachments: const [
          DraftAttachment(
            fileName: 'restored.txt',
            mime: 'text/plain',
            byteSize: 10,
            reference: {
              'ref': 'att-restored',
              'fileName': 'restored.txt',
              'mime': 'text/plain',
              'bytes': 10,
            },
          ),
        ],
        updatedAt: 1000,
        revision: 1,
      ),
    });
    final app = _Pf6App(draftStore: store);
    await tester.pumpWidget(_host(app, 's1'));
    await _pump(tester, 10);

    expect(find.byIcon(Icons.arrow_upward), findsOneWidget);
    expect(find.byIcon(Icons.mic_rounded), findsNothing);

    await tester.tap(find.byKey(const ValueKey('send-button')));
    await _pump(tester, 10);

    expect(app.sentPayloads, hasLength(1));
    expect(app.sentPayloads.single.text, '');
    expect(app.sentPayloads.single.attachments!.single['ref'], 'att-restored');
    expect(await store.read(_sessionDraftId()), isNull);

    // 失效本地附件（无上传引用）恢复后仍必须拦截发送
    final invalidStore = _MemDraftStore({
      _sessionDraftId('s2').key: ComposerDraft(
        identity: _sessionDraftId('s2'),
        text: '',
        attachments: const [
          DraftAttachment(
            fileName: 'lost.txt',
            mime: 'text/plain',
            byteSize: 5,
            reference: null,
          ),
        ],
        updatedAt: 1000,
        revision: 1,
      ),
    });
    final app2 = _Pf6App(draftStore: invalidStore);
    await tester.pumpWidget(_host(app2, 's2'));
    await _pump(tester, 10);
    await tester.tap(find.byKey(const ValueKey('send-button')));
    await _pump(tester, 10);

    expect(app2.sentPayloads, isEmpty);
    expect(find.textContaining('重新选择'), findsWidgets);
  });

  testWidgets('运行中空正文+附件：显示描边停止键+发送箭头而非单停止键，点按可提交纯附件', (
    tester,
  ) async {
    debugVoiceRecognitionAvailable = true;
    ConversationPage.debugPickFiles = () async => [
      _FakePlatformFile('queue.txt', [7, 8, 9]),
    ];
    final app = _Pf6App(
      draftStore: _MemDraftStore(),
      controlPhase: 'running',
    );
    await tester.pumpWidget(_host(app, 's1'));
    await _pump(tester);

    // 无正文无附件时仅停止键
    expect(find.byKey(const ValueKey('stop-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('send-button')), findsNothing);

    await _pickDemoAttachment(tester);

    // 有附件后：描边停止键 + 发送箭头并存
    expect(find.byKey(const ValueKey('stop-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('send-button')), findsOneWidget);
    expect(find.byIcon(Icons.arrow_upward), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('send-button')));
    await _pump(tester, 10);

    expect(app.sentPayloads, hasLength(1));
    expect(app.sentPayloads.single.text, '');
    expect(app.sentPayloads.single.attachments!.single['fileName'], 'queue.txt');
  });

  testWidgets('新建草稿会话纯附件：先建空会话再上传并提交纯附件载荷', (tester) async {
    debugVoiceRecognitionAvailable = true;
    ConversationPage.debugPickFiles = () async => [
      _FakePlatformFile('draft.txt', [10, 20]),
    ];
    final app = _Pf6App(
      draftStore: _MemDraftStore(),
      createdSessionId: 's-new-att',
    );
    await tester.pumpWidget(_host(app, null));
    await _pump(tester);

    await _pickDemoAttachment(tester);
    expect(find.byIcon(Icons.arrow_upward), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('send-button')));
    await _pump(tester, 12);

    expect(app.createFirstTexts, [null]);
    expect(app.sentPayloads, hasLength(1));
    expect(app.sentPayloads.single.sessionId, 's-new-att');
    expect(app.sentPayloads.single.text, '');
    expect(app.sentPayloads.single.attachments!.single['fileName'], 'draft.txt');
  });

  testWidgets('纯附件发送失败且等待期键入新正文：保留附件与新输入，不得制造空正文暂存条', (
    tester,
  ) async {
    debugVoiceRecognitionAvailable = true;
    final sendGate = Completer<dynamic>();
    ConversationPage.debugPickFiles = () async => [
      _FakePlatformFile('fail.txt', [1, 2]),
    ];
    final app = _Pf6App(
      draftStore: _MemDraftStore(),
      sendGate: sendGate,
      sendError: StateError('injected-send-fail'),
    );
    await tester.pumpWidget(_host(app, 's1'));
    await _pump(tester);

    await _pickDemoAttachment(tester);
    await tester.tap(find.byKey(const ValueKey('send-button')));
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('chat-input')), '后续新输入');
    await tester.pump();

    sendGate.complete(null);
    await _pump(tester, 10);

    expect(find.textContaining('发送失败'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('chat-input')))
          .controller!
          .text,
      '后续新输入',
    );
    expect(find.byKey(const ValueKey('restore-unsent')), findsNothing);
    expect(
      find.textContaining('fail.txt', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('纯附件上传途中移除最后一个附件：中止发送且不得发空正文无附件消息', (
    tester,
  ) async {
    debugVoiceRecognitionAvailable = true;
    final uploadGate = Completer<void>();
    ConversationPage.debugPickFiles = () async => [
      _FakePlatformFile('mid-remove.txt', [3, 4]),
    ];
    final app = _Pf6App(
      draftStore: _MemDraftStore(),
      uploadGate: uploadGate,
    );
    await tester.pumpWidget(_host(app, 's1'));
    await _pump(tester);

    await _pickDemoAttachment(tester);
    await tester.tap(find.byKey(const ValueKey('send-button')));
    await tester.pump();

    // 在上传等待期移除唯一附件
    await tester.tap(find.byIcon(Icons.close).first);
    await _pump(tester, 10);

    expect(app.sentPayloads, isEmpty, reason: '移除所有附件后不得发出空正文无附件消息');
    uploadGate.complete();
    await _pump(tester, 4);
  });

  testWidgets('离线态纯附件不得入离线纯文本队列；正文+附件仍一起发出', (tester) async {
    debugVoiceRecognitionAvailable = false;
    final queueStore = _MemSendQueueStore();

    ConversationPage.debugPickFiles = () async => [
      _FakePlatformFile('offline.txt', [9]),
    ];
    final offlineApp = _Pf6App(
      draftStore: _MemDraftStore(),
      sendQueue: queueStore,
      online: false,
    );
    await tester.pumpWidget(_host(offlineApp, 's1'));
    await _pump(tester);

    await _pickDemoAttachment(tester);
    await tester.tap(find.byKey(const ValueKey('send-button')));
    await _pump(tester, 10);

    expect(offlineApp.sentPayloads, isEmpty);
    expect(find.textContaining('未连接电脑'), findsOneWidget);
    final queued = await queueStore.entries(
      const SendQueueBucket(
        deviceSid: 'dev-pf6',
        accountId: 'acc-pf6',
        workspaceKey: 'ws-pf6',
        scopeId: 'session:s1',
      ),
    );
    expect(
      queued,
      isEmpty,
      reason: '带附件发送不得误入离线纯文本队列',
    );

    // 正文 + 附件照常一起发出
    final onlineApp = _Pf6App(draftStore: _MemDraftStore());
    await tester.pumpWidget(_host(onlineApp, 's1'));
    await _pump(tester);
    await _pickDemoAttachment(tester);
    await tester.enterText(find.byKey(const ValueKey('chat-input')), '看下这个文件');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('send-button')));
    await _pump(tester, 10);

    expect(onlineApp.sentPayloads, hasLength(1));
    expect(onlineApp.sentPayloads.single.text, '看下这个文件');
    expect(onlineApp.sentPayloads.single.attachments, hasLength(1));
  });

  testWidgets('重连中（飞行模式）纯附件快速失败不入队，英文模式错误横幅无中英混杂', (
    tester,
  ) async {
    L10n.setTestLocale('en-US');
    debugVoiceRecognitionAvailable = false;
    final queueStore = _MemSendQueueStore();
    ConversationPage.debugPickFiles = () async => [
      _FakePlatformFile('airplane.txt', [1, 2]),
    ];
    final app = _Pf6App(
      draftStore: _MemDraftStore(),
      sendQueue: queueStore,
      online: true,
      phaseOverride: LinkPhase.reconnecting,
    );
    await tester.pumpWidget(_host(app, 's1'));
    await _pump(tester);

    await _pickDemoAttachment(tester);
    await tester.tap(find.byKey(const ValueKey('send-button')));
    await _pump(tester, 10);

    expect(app.sentPayloads, isEmpty);
    expect(find.textContaining('Failed to send:'), findsOneWidget);
    expect(find.textContaining('发送失败'), findsNothing);
    final queued = await queueStore.entries(
      const SendQueueBucket(
        deviceSid: 'dev-pf6',
        accountId: 'acc-pf6',
        workspaceKey: 'ws-pf6',
        scopeId: 'session:s1',
      ),
    );
    expect(queued, isEmpty);
  });

  testWidgets('离线队列重放失败不得误删已落盘的纯附件草稿', (tester) async {
    debugVoiceRecognitionAvailable = true;
    final store = _MemDraftStore({
      _sessionDraftId().key: ComposerDraft(
        identity: _sessionDraftId(),
        text: '',
        attachments: const [
          DraftAttachment(
            fileName: 'keep-me.txt',
            mime: 'text/plain',
            byteSize: 12,
            reference: {
              'ref': 'att-keep',
              'fileName': 'keep-me.txt',
              'mime': 'text/plain',
              'bytes': 12,
            },
          ),
        ],
        updatedAt: 1000,
        revision: 1,
      ),
    });
    final queueStore = _MemSendQueueStore();
    await queueStore.add(
      const SendQueueBucket(
        deviceSid: 'dev-pf6',
        accountId: 'acc-pf6',
        workspaceKey: 'ws-pf6',
        scopeId: 'session:s1',
      ),
      SendQueueEntry(
        id: 'q-replay-1',
        text: 'queued text',
        queuedAt: 900,
      ),
    );
    final app = _Pf6App(
      draftStore: store,
      sendQueue: queueStore,
      online: true,
      sendError: StateError('replay-failed'),
    );
    await tester.pumpWidget(_host(app, 's1'));
    await _pump(tester, 14);

    // 队列重放失败后，纯附件草稿仍保留在内存和 DraftStore 中
    final persisted = await store.read(_sessionDraftId());
    expect(persisted, isNotNull, reason: '队列重放失败不得删掉已落盘纯附件草稿');
    expect(persisted!.attachments, hasLength(1));
    expect(persisted.attachments.single.fileName, 'keep-me.txt');
    expect(
      find.textContaining('keep-me.txt', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('纯附件发送结果未知后点「重新核对」确认送达：清空附件、删草稿并恢复麦克风', (
    tester,
  ) async {
    debugVoiceRecognitionAvailable = true;
    final store = _MemDraftStore();
    ConversationPage.debugPickFiles = () async => [
      _FakePlatformFile('unknown.txt', [5, 6]),
    ];
    final app = _Pf6App(
      draftStore: store,
      sendError: StateError('response frame lost'),
      hasLastRecord: true,
      onQueryLastSentCommand: (_) async => const {'status': 'accepted'},
    );
    await tester.pumpWidget(_host(app, 's1'));
    await _pump(tester);

    await _pickDemoAttachment(tester);
    await tester.tap(find.byKey(const ValueKey('send-button')));
    await _pump(tester, 10);

    expect(
      find.byKey(const ValueKey('draft-unknown-recheck')),
      findsOneWidget,
    );
    expect(
      find.textContaining('unknown.txt', findRichText: true),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('draft-unknown-recheck')));
    await _pump(tester, 10);

    expect(
      find.textContaining('unknown.txt', findRichText: true),
      findsNothing,
      reason: '确认已送达后已提交附件必须清空',
    );
    expect(await store.read(_sessionDraftId()), isNull);
    expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
    // 等 6 秒收敛横幅定时器结束，避免 pending timer
    await tester.pump(const Duration(seconds: 7));
  });

  testWidgets('带待发附件输入 /compact：不拦截为纯压缩命令，按正文+附件发送', (
    tester,
  ) async {
    debugVoiceRecognitionAvailable = true;
    ConversationPage.debugPickFiles = () async => [
      _FakePlatformFile('ctx.txt', [1]),
    ];
    final app = _Pf6App(draftStore: _MemDraftStore());
    await tester.pumpWidget(_host(app, 's1'));
    await _pump(tester);

    await _pickDemoAttachment(tester);
    await tester.enterText(find.byKey(const ValueKey('chat-input')), '/compact');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('send-button')));
    await _pump(tester, 10);

    expect(app.compactCalls, 0);
    expect(app.sentPayloads, hasLength(1));
    expect(app.sentPayloads.single.text, '/compact');
    expect(app.sentPayloads.single.attachments, hasLength(1));
  });

  testWidgets('重连态已上传就绪附件快速失败不卡等待，英文模式零漏译', (tester) async {
    L10n.resetForTest();
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    addTearDown(L10n.resetForTest);
    debugVoiceRecognitionAvailable = false;

    final store = _MemDraftStore({
      _sessionDraftId().key: ComposerDraft(
        identity: _sessionDraftId(),
        text: '',
        attachments: const [
          DraftAttachment(
            fileName: 'ready.png',
            mime: 'image/png',
            byteSize: 16,
            reference: {
              'ref': 'att-ready-1',
              'fileName': 'ready.png',
              'mime': 'image/png',
              'bytes': 16,
            },
          ),
        ],
        updatedAt: 1000,
        revision: 1,
      ),
    });
    final app = _Pf6App(
      draftStore: store,
      online: true,
      phaseOverride: LinkPhase.reconnecting,
    );
    await tester.pumpWidget(_host(app, 's1'));
    await _pump(tester, 10);

    await tester.tap(find.byKey(const ValueKey('send-button')));
    await _pump(tester, 10);

    expect(app.sentPayloads, isEmpty);
    expect(
      find.textContaining(
        'Failed to send: Not connected to a computer; cannot send attachments right now',
      ),
      findsOneWidget,
    );
    expect(L10n.missingTranslations, isEmpty);
  });

  testWidgets('新建草稿带失效附件或重连中发送：先拦截不调用 createSession（零孤儿空任务）', (
    tester,
  ) async {
    debugVoiceRecognitionAvailable = false;

    // 1) 新建草稿 + 重连中：不得调用 createSession
    ConversationPage.debugPickFiles = () async => [
      _FakePlatformFile('draft-att.png', [1, 2, 3]),
    ];
    final reconnectingApp = _Pf6App(
      draftStore: _MemDraftStore(),
      online: true,
      phaseOverride: LinkPhase.reconnecting,
    );
    await tester.pumpWidget(_host(reconnectingApp, null));
    await _pump(tester, 8);
    await _pickDemoAttachment(tester);
    await tester.tap(find.byKey(const ValueKey('send-button')));
    await _pump(tester, 10);
    expect(
      reconnectingApp.createFirstTexts,
      isEmpty,
      reason: '重连中发草稿附件必须先快速失败，不得创建空会话',
    );
    expect(find.textContaining('当前未连接电脑'), findsOneWidget);

    // 2) 新建草稿 + 恢复了失效附件（无上传引用 reference -> sourceUnavailable）：不得调用 createSession
    final draftScopeId = DraftIdentity(
      deviceSid: 'dev-pf6',
      accountId: 'acc-pf6',
      workspaceKey: 'ws-pf6',
      scopeId: 'draft:proj-pf6',
    );
    final unavailStore = _MemDraftStore({
      draftScopeId.key: ComposerDraft(
        identity: draftScopeId,
        text: '',
        attachments: const [
          DraftAttachment(
            fileName: 'missing.png',
            mime: 'image/png',
            byteSize: 10,
          ),
        ],
        updatedAt: 1000,
        revision: 1,
      ),
    });
    final onlineApp = _Pf6App(draftStore: unavailStore, online: true);
    await tester.pumpWidget(_host(onlineApp, null));
    await _pump(tester, 10);
    await tester.tap(find.byKey(const ValueKey('send-button')));
    await _pump(tester, 10);
    expect(
      onlineApp.createFirstTexts,
      isEmpty,
      reason: '含失效附件的草稿不得先建出孤儿空任务卡',
    );
    expect(find.textContaining('附件需重新选择'), findsOneWidget);
  });

  testWidgets('英文模式附件上传失败含中文文件名：正确翻译提示且零缺译记录', (tester) async {
    L10n.resetForTest();
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    addTearDown(L10n.resetForTest);
    debugVoiceRecognitionAvailable = false;

    final failGate = Completer<void>();
    ConversationPage.debugPickFiles = () async => [
      _FakePlatformFile('报告.png', [1, 2, 3]),
    ];
    final app = _Pf6App(
      draftStore: _MemDraftStore(),
      uploadGate: failGate,
    );
    await tester.pumpWidget(_host(app, 's1'));
    await _pump(tester);
    await _pickDemoAttachment(tester);
    failGate.completeError(StateError('upload boom'));
    await _pump(tester, 6);

    await tester.tap(find.byKey(const ValueKey('send-button')));
    await _pump(tester, 10);

    expect(
      find.textContaining(
        'Failed to send: Attachment upload failed: 报告.png (tap retry above the input box)',
      ),
      findsOneWidget,
    );
    expect(L10n.missingTranslations, isEmpty);
  });

  testWidgets('真字体采集·空正文+待发附件主按钮切为发送箭头（浅/深）', (tester) async {
    debugVoiceRecognitionAvailable = true;
    ConversationPage.debugPickFiles = () async => [
      _FakePlatformFile('screenshot.png', [1, 2, 3, 4]),
    ];
    for (final brightness in [Brightness.light, Brightness.dark]) {
      final tag = brightness == Brightness.dark ? 'dark' : 'light';
      tester.view.physicalSize = const Size(375, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final app = _Pf6App(draftStore: _MemDraftStore());
      await tester.pumpWidget(
        RepaintBoundary(
          key: realFontShotKey,
          child: AppStateScope(
            app: app,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: reviewTheme(brightness),
              home: ConversationPage(
                key: ValueKey('pf6-snap-$tag'),
                sessionId: 's1',
                title: '纯附件发送',
              ),
            ),
          ),
        ),
      );
      await _pump(tester);
      await _pickDemoAttachment(tester);
      expect(find.byIcon(Icons.arrow_upward), findsOneWidget);
      expect(find.byIcon(Icons.mic_rounded), findsNothing);
      expect(tester.takeException(), isNull);
      await snapWithRealFonts(tester, 'pf6-attachment-only-$tag');
    }
  });
}
