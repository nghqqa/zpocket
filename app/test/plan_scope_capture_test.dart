// 真字体渲染采集：会话页用量卡「剩余额度」的四种套餐形态——个人套餐四档
// （含新补的每周档）、团队套餐、Start Plan 余额桶、拿不到额度时的原因行。
// 供人工目检（游览管线是方块字，文字需真字体图核对）。
// 字体不可得（CI）时整体跳过采集、断言照常。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/cache_policy.dart';
import 'package:zpocket/transport/channel_client.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/rpc_frame_transport.dart';
import 'package:zpocket/ui/conversation_composer_meta.dart';
import 'package:zpocket/ui/conversation_page.dart';

import 'real_font_snapshot.dart';

class _CaptureChannel extends ChannelClient {
  _CaptureChannel() : super(sendBody: (_) {});

  Map<String, dynamic>? entitlement;

  @override
  Future<dynamic> call(
    String channel,
    String method,
    List<Object?> args, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    switch (method) {
      case 'getEntitlementSnapshot':
        return entitlement;
      case 'getCodingPlanResetStatus':
        return {'availableFiveHourResets': <Object>[]};
      default:
        return <String, dynamic>{};
    }
  }
}

class _CaptureBridge implements BridgeSession {
  final scripted = _CaptureChannel();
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
  ChannelClient get channels => scripted;
  @override
  String? get workspaceKey => 'ws-capture';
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

/// 已接通的会话订阅：用量卡采集不该自带「没有活跃电脑」的错误横幅。
class _CaptureSub implements ConversationSubscription {
  _CaptureSub(this.sessionId);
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
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CaptureApp extends AppState {
  _CaptureApp({this.noActiveComputer = false});
  final bool noActiveComputer;
  final _CaptureBridge _bridge = _CaptureBridge();
  final ConversationState state = ConversationState();
  final _CaptureSub _sub = _CaptureSub('s1');

  @override
  LinkPhase get phase => LinkPhase.online;
  @override
  BridgeSession? get bridge => _bridge;
  @override
  Map<String, ConversationState> get conversationStates => {'s1': state};
  @override
  Map<String, dynamic>? get activeWorkspace => const {
    'workspaceIdentity': 'ws-capture',
    'workspacePath': '/example-workspace',
  };
  @override
  Future<ConversationSubscription> ensureConversation(
    String sessionId, {
    Object? seedCacheEntry,
  }) async {
    if (noActiveComputer) throw StateError('no active computer');
    _sub.state.applySeed(
      ConversationSeed(
        rows: const [
          {'rowId': 1, 'kind': 'userInput', 'text': '帮我看下这个函数为什么会超时'},
          {'rowId': 2, 'kind': 'turnHeader', 'state': 'completedSuccess'},
          {
            'rowId': 3,
            'kind': 'assistantText',
            'state': 'complete',
            'text': '循环里每次都重建连接，累计耗时超过了超时阈值。把连接移到循环外即可。',
          },
        ],
        logEpoch: 'e1',
        seq: 3,
        firstRowId: 1,
        totalCount: 3,
        snapshot: {
          'title': '示例会话',
          'control': {'phase': 'completed'},
          'usage': {
            'contextWindow': {'usedTokens': 500000, 'maxTokens': 1000000},
          },
        },
      ),
    );
    return _sub;
  }

  @override
  Future<SessionCacheEntry?> readSessionCache(String id) async =>
      SessionCacheEntry(
        deviceSid: 'd1',
        sessionId: id,
        rows: const [
          {'rowId': 1, 'kind': 'userInput', 'text': '帮我看下这个函数为什么会超时'},
          {
            'rowId': 2,
            'kind': 'assistantText',
            'state': 'complete',
            'text': '循环里每次都重建连接，累计耗时超过了超时阈值。把连接移到循环外即可。',
          },
        ],
        logEpoch: 'e1',
        lastSeq: 2,
        firstRowId: 1,
        totalCount: 2,
        snapshotControl: {
          'title': '示例会话',
          'control': {'phase': 'completed'},
          'usage': {
            'contextWindow': {'usedTokens': 500000, 'maxTokens': 1000000},
          },
        },
        savedAt: DateTime.now().millisecondsSinceEpoch,
        byteSize: 1024,
      );
}

int _at(Duration later) => DateTime.now().add(later).millisecondsSinceEpoch;

/// 当天的固定时刻：采集图不随跑的时刻变（「47 分钟后」临近午夜会跨天，
/// 卡上就从时分变成日期）。
int _today(int hour, int minute) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day, hour, minute).millisecondsSinceEpoch;
}

/// 个人套餐四档（官方悬停卡同款）。工具档前面另放一条带 unit 6 的
/// TIME_LIMIT 作干扰项——官方契约里工具类只有每月一种，这里只验证不会误取。
final _coding = <String, dynamic>{
  'provider': {
    'id': 'account:bigmodel-individual-coding-plan',
    'name': 'BigModel - Coding Plan',
  },
  'quota': {
    'level': 'pro',
    'limits': [
      {
        'type': 'TOKENS_LIMIT',
        'unit': 3,
        'number': 5,
        'percentage': 58,
        'nextResetTime': _today(22, 52),
      },
      // 每周档带重置时间（真实数据的形状）：跨天 → 卡上显示日期＋时分。
      // 注：仓库里唯一一份真实额度抓取（2026-10-23，Pro 套餐）后端并未
      // 下发每周档——这一行「有才显示」，真机上可能不出现。
      {
        'type': 'TOKENS_LIMIT',
        'unit': 6,
        'percentage': 91,
        'nextResetTime': _at(const Duration(days: 2, hours: 3)),
      },
      // 旧形态 TIME_LIMIT（不带 unit/number）排在每月那条前面：只认每月那条。
      {'type': 'TIME_LIMIT', 'percentage': 40},
      {'type': 'TIME_LIMIT', 'unit': 5, 'number': 1, 'percentage': 10},
    ],
  },
  'mcpQuota': {
    'aggregate': {'percentage': 25},
  },
};

/// 剩余不足一成（已用 90.4%／99.6%）与拿不到数值（缺 percentage）。
final _codingLow = <String, dynamic>{
  'provider': {
    'id': 'account:bigmodel-individual-coding-plan',
    'name': 'BigModel - Coding Plan',
  },
  'quota': {
    'level': 'pro',
    'limits': [
      {
        'type': 'TOKENS_LIMIT',
        'unit': 3,
        'number': 5,
        'percentage': 90.4,
        'nextResetTime': _today(22, 52),
      },
      // 缺 percentage：显示「--」，不能画成 0%（读起来像已用尽）。
      {
        'type': 'TOKENS_LIMIT',
        'unit': 6,
        'nextResetTime': _at(const Duration(days: 2, hours: 3)),
      },
      {
        'type': 'TIME_LIMIT',
        'unit': 5,
        'number': 1,
        'percentage': 99.6,
        'nextResetTime': _at(const Duration(days: 20)),
      },
    ],
  },
  'mcpQuota': {
    'aggregate': {'percentage': 25},
  },
};

/// Z.AI 团队套餐：Token 档的 type 是 CREDIT_LIMIT。
final _team = <String, dynamic>{
  'provider': {'id': 'account:zai-team-coding-plan', 'name': 'Z.ai - Team'},
  'quota': {
    'level': 'team',
    'limits': [
      {
        'type': 'CREDIT_LIMIT',
        'unit': 3,
        'number': 5,
        'percentage': 12,
        'nextResetTime': _today(23, 10),
      },
      {
        'type': 'CREDIT_LIMIT',
        'unit': 6,
        'percentage': 64,
        'nextResetTime': _at(const Duration(days: 2, hours: 3)),
      },
    ],
  },
};

Map<String, dynamic> _bucket(
  String id,
  String model,
  int total,
  int remaining, {
  Duration? resetIn,
}) => {
  'type': id,
  'bucketId': id,
  'unit': total,
  'number': total,
  'usage': total - remaining,
  'currentValue': total - remaining,
  'remaining': remaining,
  'percentage': remaining / total,
  if (resetIn != null) 'nextResetTime': _at(resetIn),
  'usageDetails': [
    {'modelCode': model.toLowerCase(), 'displayName': model, 'usage': 0},
  ],
};

/// Start Plan 余额桶（官方 normalizeZaiStartPlanBalanceLimits 形状）。
final _startShort = <String, dynamic>{
  'provider': {
    'id': 'account:bigmodel-start-plan',
    'name': 'BigModel - Start Plan',
  },
  'quota': {
    'level': 'Start',
    'limits': [
      _bucket('ent-a', 'GLM-5.4', 1000, 400, resetIn: const Duration(hours: 5)),
      _bucket('ent-b', 'GLM-5.3', 500, 100),
    ],
  },
};

final _startLong = <String, dynamic>{
  'provider': {
    'id': 'account:bigmodel-start-plan',
    'name': 'BigModel - Start Plan',
  },
  'quota': {
    'level': 'Start',
    'limits': [
      _bucket('ent-a', 'GLM-5.4', 1000, 400, resetIn: const Duration(hours: 5)),
      _bucket('ent-b', 'GLM-5.3', 500, 100),
      _bucket('ent-c', 'GLM-5.3-Flash', 2000, 1850),
      _bucket(
        'ent-d',
        'GLM-5-Turbo',
        800,
        640,
        resetIn: const Duration(days: 2),
      ),
      _bucket('ent-e', 'GLM-4.7', 300, 12),
      _bucket('ent-f', 'GLM-4.6', 300, 300),
    ],
  },
};

Future<void> _pumpFrames(WidgetTester tester, int frames) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _capture(
  WidgetTester tester, {
  required String name,
  required String provider,
  Map<String, dynamic>? entitlement,
  Brightness brightness = Brightness.light,
  String? locale,
  bool noActiveComputer = false,
  Size size = const Size(375, 806),
  double? textScale,
}) async {
  final app = _CaptureApp(noActiveComputer: noActiveComputer);
  app.state.snapshot = {
    'config': {'provider': provider, 'model': 'glm-5.4'},
  };
  (app.bridge!.channels as _CaptureChannel).entitlement = entitlement;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  if (textScale != null) {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  if (locale != null) {
    L10n.setTestLocale(locale);
    addTearDown(L10n.resetForTest);
  }
  await tester.pumpWidget(
    AppStateScope(
      app: app,
      child: RepaintBoundary(
        key: realFontShotKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: reviewTheme(brightness),
          home: const ConversationPage(sessionId: 's1', title: '示例会话'),
        ),
      ),
    ),
  );
  await _pumpFrames(tester, 12);
  await tester.tap(find.byKey(const ValueKey('status-dot')));
  await _pumpFrames(tester, 12);
  await tester.ensureVisible(find.byType(ContextDetailsCard));
  await _pumpFrames(tester, 4);
  await snapWithRealFonts(tester, 'planscope-$name');
}

void main() {
  setUpAll(loadRealFonts);
  const individual = 'account:bigmodel-individual-coding-plan';
  const team = 'account:zai-team-coding-plan';
  const start = 'account:bigmodel-start-plan';

  testWidgets('采集：个人套餐四档（浅／深）', (tester) async {
    await _capture(
      tester,
      name: 'coding-light',
      provider: individual,
      entitlement: _coding,
    );
    // 带重置时间的两行都把时间跟在名称后：5 小时＝当日时分，每周＝跨天
    // 日期＋时分（跨天此前只给日期）。
    // 采集图必须把这条规则展示出来——夹具里每周档原先没有重置时间，
    // 只剩一行光秃秃的「每周」。
    bool hasRow(String pattern) => find
        .byWidgetPredicate(
          (w) => w is RichText && RegExp(pattern).hasMatch(w.text.toPlainText()),
        )
        .evaluate()
        .isNotEmpty;
    expect(hasRow(r'^5 小时 · 22:52$'), isTrue, reason: '5 小时：当日，给时分');
    expect(hasRow(r'^每周 · \d\d-\d\d \d\d:\d\d$'), isTrue, reason: '每周：跨天，日期＋时分');
  });

  // 窄屏＋大字（2026-12-07）：名称后的重置时间带上时分、百分比多出两位，
  // 左右两侧都变长——百分比右缘成直线、带时间的行不溢出要在这一档也成立。
  testWidgets('采集：个人套餐四档（320 宽＋1.3 倍字）', (tester) async {
    await _capture(
      tester,
      name: 'coding-320x13-light',
      provider: individual,
      entitlement: _coding,
      size: const Size(320, 640),
      textScale: 1.3,
    );
    final rights = <double>{
      for (final t in ['42.0%', '9.0%', '90.0%', '75.0%'])
        tester.getRect(find.text(t)).right,
    };
    expect(rights, hasLength(1), reason: '百分比右缘对齐：$rights');
    expect(tester.takeException(), isNull);
  });

  testWidgets('采集：Start Plan 长桶名（320 宽＋1.3 倍字）', (tester) async {
    await _capture(
      tester,
      name: 'start-long-320x13-light',
      provider: start,
      entitlement: _startLong,
      size: const Size(320, 640),
      textScale: 1.3,
    );
    for (final t in ['40.0%', '20.0%', '92.5%', '80.0%', '4.0%', '100.0%']) {
      expect(find.text(t), findsOneWidget, reason: '桶 $t 的百分比在场');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('采集：个人套餐四档（深色）', (tester) async {
    await _capture(
      tester,
      name: 'coding-dark',
      provider: individual,
      entitlement: _coding,
      brightness: Brightness.dark,
    );
  });

  testWidgets('采集：团队套餐', (tester) async {
    await _capture(
      tester,
      name: 'team-light',
      provider: team,
      entitlement: _team,
    );
  });

  testWidgets('采集：Start Plan 余额桶（短）', (tester) async {
    await _capture(
      tester,
      name: 'start-light',
      provider: start,
      entitlement: _startShort,
    );
  });

  testWidgets('采集：Start Plan 余额桶（短·深色）', (tester) async {
    await _capture(
      tester,
      name: 'start-dark',
      provider: start,
      entitlement: _startShort,
      brightness: Brightness.dark,
    );
  });

  testWidgets('采集：Start Plan 余额桶（长，六个桶）', (tester) async {
    await _capture(
      tester,
      name: 'start-long-light',
      provider: start,
      entitlement: _startLong,
    );
  });

  testWidgets('采集：Start Plan 余额桶（英文）', (tester) async {
    await _capture(
      tester,
      name: 'start-en-light',
      provider: start,
      entitlement: _startShort,
      locale: 'en-US',
    );
  });

  testWidgets('采集：个人套餐四档（英文）', (tester) async {
    await _capture(
      tester,
      name: 'coding-en-light',
      provider: individual,
      entitlement: _coding,
      locale: 'en-US',
    );
  });

  testWidgets('采集：剩余不足一成留一位小数、拿不到数值显示 --（浅色）', (tester) async {
    await _capture(
      tester,
      name: 'low-light',
      provider: individual,
      entitlement: _codingLow,
    );
    expect(find.text('9.6%'), findsOneWidget);
    expect(find.text('0.4%'), findsOneWidget);
    expect(find.text('--'), findsOneWidget);
    expect(find.text('10.0%'), findsNothing, reason: '一律取整会把 9.6 读成 10');
    expect(find.text('0.0%'), findsNothing, reason: '缺值不能画成 0%');
    expect(tester.takeException(), isNull);
  });

  testWidgets('采集：剩余不足一成留一位小数、拿不到数值显示 --（深色）', (tester) async {
    await _capture(
      tester,
      name: 'low-dark',
      provider: individual,
      entitlement: _codingLow,
      brightness: Brightness.dark,
    );
    expect(find.text('9.6%'), findsOneWidget);
    expect(find.text('--'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('采集：拿不到额度（未开通／登录失效）', (tester) async {
    await _capture(
      tester,
      name: 'unavailable-light',
      provider: individual,
      entitlement: const {'unavailableReason': 'no_plan'},
    );
  });

  testWidgets('采集：Start Plan 拿不到额度（今日余额标题保留）', (tester) async {
    await _capture(
      tester,
      name: 'start-unavailable-light',
      provider: start,
      entitlement: const {'unavailableReason': 'no_plan'},
    );
    expect(find.text('今日余额'), findsOneWidget);
    expect(find.text('暂无有效编程套餐'), findsOneWidget);
  });

  testWidgets('无活跃电脑的订阅失败说人话，不裸 Bad state 内部串', (tester) async {
    await _capture(
      tester,
      name: 'no-active-computer-light',
      provider: individual,
      entitlement: _coding,
      noActiveComputer: true,
    );
    expect(find.textContaining('当前没有已连接的电脑'), findsOneWidget);
    expect(find.textContaining('Bad state'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('采集：拿不到额度（登录失效·深色）', (tester) async {
    await _capture(
      tester,
      name: 'unavailable-dark',
      provider: individual,
      entitlement: const {'unavailableReason': 'not_authenticated'},
      brightness: Brightness.dark,
    );
  });
}
