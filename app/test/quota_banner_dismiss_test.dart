import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/ui_prefs.dart';
import 'package:zpocket/transport/channel_client.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/rpc_frame_transport.dart';
import 'package:zpocket/transport/z_transport.dart';
import 'package:zpocket/ui/conversation_page.dart';
import 'package:zpocket/ui/quota_banner.dart';

/// 个人套餐额度横幅的「不再提示」（桌面端 4.2.3 对位）：关闭后按
/// 「账号 + 套餐 + 额度窗口 + 分支」持久化到窗口重置为止，换页面实例、
/// 重启都生效；提示条带「撤销」。

const _provider = 'account:bigmodel-individual-coding-plan';
const _lowBanner = '套餐额度剩余 5%。';
const _dismissedHint = '本额度周期内不再提示';

/// 快照时间与窗口重置时间：固定值，测试不依赖设备时钟。
const _now = 1800000000000;
const _resetAt = _now + 60 * 60 * 1000;

class _MemStorage extends FlutterSecureStorage {
  final Map<String, String> data = {};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => data[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      data.remove(key);
    } else {
      data[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    data.remove(key);
  }
}

class _Channel extends ChannelClient {
  _Channel() : super(sendBody: (_) {});
  Map<String, dynamic>? entitlement;

  @override
  Future<dynamic> call(
    String channel,
    String method,
    List<Object?> args, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    if (channel == Channels.usageStats &&
        method == 'getEntitlementSnapshot') {
      return entitlement;
    }
    if (channel == Channels.clientConfig && method == 'getSnapshot') {
      return {
        'codingPlanBoosterPack': {'bigmodel': true},
      };
    }
    return null;
  }
}

class _Bridge implements BridgeSession {
  final _Channel channel = _Channel();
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
  ChannelClient get channels => channel;
  @override
  String? get workspaceKey => 'ws-quota-dismiss';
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

class _Sub implements ConversationSubscription {
  _Sub(this.state);
  @override
  final ConversationState state;
  @override
  bool get hasLiveFrames => true;
  @override
  String? get subscriptionId => 'sub-quota-dismiss';
  @override
  bool get isDisposed => false;
  @override
  String get topic => 'conversation/s-quota-dismiss';
  @override
  Future<void> dispose() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _App extends AppState {
  _App(this.state, this.bridge, UiPrefs prefs, {String? accountId})
    : super(uiPrefs: prefs) {
    activeProfile = AccountV2Profile(
      deviceSid: 'd-quota-dismiss',
      accountId: accountId,
      label: '测试电脑',
      addedAt: DateTime(2026, 1, 1),
    );
  }
  final ConversationState state;
  @override
  final BridgeSession bridge;
  @override
  LinkPhase get phase => LinkPhase.online;
  @override
  Map<String, ConversationState> get conversationStates => {
    's-quota-dismiss': state,
  };
  @override
  Future<ConversationSubscription> ensureConversation(
    String sessionId, {
    Object? seedCacheEntry,
  }) async => _Sub(state);
}

ConversationState _state() => ConversationState()
  ..applySeed(
    ConversationSeed(
      rows: const [
        {'rowId': 1, 'kind': 'userInput', 'text': '继续'},
      ],
      logEpoch: 'e1',
      seq: 1,
      firstRowId: 1,
      totalCount: 1,
      snapshot: {
        'title': '个人额度',
        'config': {'provider': _provider, 'model': 'glm-5.4'},
        'control': {'phase': 'completed'},
      },
    ),
  );

/// 个人套餐快照：5 小时窗剩余 (100-[used])%，周窗 50%。[now]=快照时间
/// （generatedAt），[resetAt]=5 小时窗的重置时间；两者缺省即「快照没有可用
/// 的时钟/重置时间」。
Map<String, dynamic> _ent({
  double used = 95,
  int? now,
  int? resetAt,
  int? serverTime,
}) => {
  'authenticated': true,
  'provider': {'id': _provider},
  'generatedAt': ?now,
  'serverTime': ?serverTime,
  'subscription': {
    'details': [
      {'productName': 'Coding Pro'},
    ],
  },
  'quota': {
    'limits': [
      {
        'type': 'TOKENS_LIMIT',
        'unit': 3,
        'number': 5,
        'percentage': used,
        'nextResetTime': ?resetAt,
      },
      {'type': 'TOKENS_LIMIT', 'unit': 6, 'percentage': 50},
    ],
  },
};

QuotaBannerState? _low(Map<String, dynamic> snapshot) =>
    buildPersonalQuotaBannerState(snapshot, activeProviderId: _provider);

Future<UiPrefs> _prefs(_MemStorage storage) async {
  final prefs = UiPrefs(storage: storage);
  await prefs.load();
  return prefs;
}

Future<_App> _open(
  WidgetTester tester,
  _Bridge bridge, {
  UiPrefs? prefs,
  String? accountId,
  bool english = false,
}) async {
  if (english) L10n.setTestLocale('en-US');
  final app = _App(_state(), bridge, prefs ?? await _prefs(_MemStorage()),
      accountId: accountId);
  await tester.pumpWidget(
    AppStateScope(
      app: app,
      child: MaterialApp(
        theme: buildAppTheme(),
        // 每次挂载都是新的页面实例：同类型页面重复挂载会复用 State，
        // 而这里要验证的正是「换页面实例后」的行为。
        home: KeyedSubtree(
          key: UniqueKey(),
          child: const ConversationPage(
            sessionId: 's-quota-dismiss',
            title: '个人额度',
          ),
        ),
      ),
    ),
  );
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return app;
}

Future<void> _settle(WidgetTester tester, [int frames = 6]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// 横幅上的关闭钮（按键内的图标找，中英文界面通用）。
Finder get _closeButton => find.descendant(
  of: find.byType(QuotaBanner),
  matching: find.byIcon(Icons.close),
);

/// 等 4s 提示条自己消失：计时器要等入场动画走完才启动，先走几帧再快进。
Future<void> _waitSnackBarOut(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(seconds: 5));
  // 计时器到点后还有一段退场动画，走完才真正移出树。
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  tearDown(L10n.resetForTest);

  group('个人额度横幅「不再提示」纯函数', () {
    test('快照带未来的窗口重置时间：到期值=重置时间，参考时间=快照时间', () {
      final s = _low(_ent(now: _now, resetAt: _resetAt))!;
      expect(s.kind, QuotaBannerKind.personalLow);
      expect(s.referenceTime, _now);
      expect(s.reminderExpiresAt, _resetAt);
    });

    test('serverTime 优先于 generatedAt 作为参考时间', () {
      final s = _low(
        _ent(now: _now, serverTime: _now + 5000, resetAt: _resetAt),
      )!;
      expect(s.referenceTime, _now + 5000);
    });

    test('重置时间缺失、已过去，或快照没有时钟：不出到期值', () {
      final missing = _low(_ent(now: _now))!;
      expect(missing.referenceTime, _now);
      expect(missing.reminderExpiresAt, isNull);

      final past = _low(_ent(now: _now, resetAt: _now - 1))!;
      expect(past.referenceTime, _now);
      expect(past.reminderExpiresAt, isNull);

      final noClock = _low(_ent(resetAt: _resetAt))!;
      expect(noClock.referenceTime, isNull);
      expect(noClock.reminderExpiresAt, isNull);
    });

    test('键 = 账号 + 套餐 + 窗口 + 分支：换账号、换窗口、状态升级都是新键', () {
      final low = _low(_ent(now: _now, resetAt: _resetAt))!;
      final key = personalQuotaDismissKey('acc-1', low);
      expect(key, startsWith('personal/acc-1/'));
      expect(key, contains('/low'));

      expect(personalQuotaDismissKey('acc-2', low), isNot(key));
      expect(personalQuotaDismissKey(null, low), startsWith('personal/-/'));
      // 换套餐来源（creditsScope 进 periodKey）。
      final otherPlan = buildPersonalQuotaBannerState(
        _ent(now: _now, resetAt: _resetAt),
        activeProviderId: _provider,
        creditsScope: 'account:bigmodel-individual-coding-plan#x',
      )!;
      expect(personalQuotaDismissKey('acc-1', otherPlan), isNot(key));
      // 换额度窗口（重置后）。
      final nextWindow = _low(_ent(now: _now, resetAt: _resetAt + 1))!;
      expect(personalQuotaDismissKey('acc-1', nextWindow), isNot(key));
      // 状态升级：偏低 → 耗尽（有加油包）。
      final exhausted = buildPersonalQuotaBannerState(
        _ent(used: 100, now: _now, resetAt: _resetAt),
        activeProviderId: _provider,
        credits: const {
          'balance': {'remainingPercent': 35, 'packageCount': 2},
        },
        creditsRolloutEnabled: true,
      )!;
      expect(exhausted.kind, QuotaBannerKind.personalCredits);
      expect(personalQuotaDismissKey('acc-1', exhausted), isNot(key));
    });
  });

  test('UiPrefs：标记后未到期即隐藏，到期失效，清除后持久化地恢复', () async {
    final storage = _MemStorage();
    final prefs = await _prefs(storage);
    expect(prefs.isQuotaReminderHidden('k', _now), isFalse);

    await prefs.markQuotaReminderShown('k', _resetAt, _now);
    expect(prefs.isQuotaReminderHidden('k', _now), isTrue);
    expect(
      prefs.isQuotaReminderHidden('k', _resetAt),
      isFalse,
      reason: '窗口重置那一刻记录即失效',
    );

    // 模拟重启：新实例从同一份存储加载。
    final rebooted = await _prefs(storage);
    expect(rebooted.isQuotaReminderHidden('k', _now), isTrue);

    await rebooted.clearQuotaReminder('k');
    expect(rebooted.isQuotaReminderHidden('k', _now), isFalse);
    final again = await _prefs(storage);
    expect(again.isQuotaReminderHidden('k', _now), isFalse);
  });

  testWidgets('关闭后本额度周期内不再提示：换页面实例、重启都保持隐藏', (
    tester,
  ) async {
    final storage = _MemStorage();
    final prefs = await _prefs(storage);
    final bridge = _Bridge()
      ..channel.entitlement = _ent(now: _now, resetAt: _resetAt);

    await _open(tester, bridge, prefs: prefs, accountId: 'acc-1');
    expect(find.text(_lowBanner), findsOneWidget);
    expect(_closeButton, findsOneWidget);

    await tester.tap(_closeButton);
    await _settle(tester);
    expect(find.text(_lowBanner), findsNothing);
    expect(find.text(_dismissedHint), findsOneWidget);
    await _waitSnackBarOut(tester);
    expect(find.text(_dismissedHint), findsNothing);

    // 新的页面实例、同一个账号：仍隐藏。
    await _open(tester, bridge, prefs: prefs, accountId: 'acc-1');
    expect(find.text(_lowBanner), findsNothing);
    expect(find.text(_dismissedHint), findsNothing);

    // 模拟重启：新的偏好实例从同一份存储加载：仍隐藏。
    await _open(tester, bridge, prefs: await _prefs(storage), accountId: 'acc-1');
    expect(find.text(_lowBanner), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('提示条上的「撤销」立即恢复横幅并清掉持久化记录', (tester) async {
    final storage = _MemStorage();
    final bridge = _Bridge()
      ..channel.entitlement = _ent(now: _now, resetAt: _resetAt);
    final prefs = await _prefs(storage);

    await _open(tester, bridge, prefs: prefs, accountId: 'acc-1');
    await tester.tap(_closeButton);
    await _settle(tester);
    expect(find.text(_lowBanner), findsNothing);

    await tester.tap(find.text('撤销'));
    await _settle(tester);
    expect(find.text(_lowBanner), findsOneWidget, reason: '撤销后立即恢复');
    await _waitSnackBarOut(tester);

    // 记录已清：新的页面实例照常显示。
    await _open(tester, bridge, prefs: prefs, accountId: 'acc-1');
    expect(find.text(_lowBanner), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('换了额度窗口或换了账号：重新提醒', (tester) async {
    final storage = _MemStorage();
    final prefs = await _prefs(storage);
    final bridge = _Bridge()
      ..channel.entitlement = _ent(now: _now, resetAt: _resetAt);

    await _open(tester, bridge, prefs: prefs, accountId: 'acc-1');
    await tester.tap(_closeButton);
    await _settle(tester);
    await _waitSnackBarOut(tester);

    // 另一个账号的同一种提示不受影响。
    await _open(tester, bridge, prefs: prefs, accountId: 'acc-2');
    expect(find.text(_lowBanner), findsOneWidget);
    await _waitSnackBarOut(tester);

    // 额度窗口重置后（nextResetTime 变化、快照时间前移）重新提醒。
    bridge.channel.entitlement = _ent(
      now: _resetAt + 1000,
      resetAt: _resetAt + 2 * 60 * 60 * 1000,
    );
    await _open(tester, bridge, prefs: prefs, accountId: 'acc-1');
    expect(find.text(_lowBanner), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('快照没有可用的重置时间：只在本页实例内关闭，不落盘不弹提示', (
    tester,
  ) async {
    final storage = _MemStorage();
    final prefs = await _prefs(storage);
    final bridge = _Bridge()..channel.entitlement = _ent();

    await _open(tester, bridge, prefs: prefs, accountId: 'acc-1');
    expect(find.text(_lowBanner), findsOneWidget);
    await tester.tap(_closeButton);
    await _settle(tester);
    expect(find.text(_lowBanner), findsNothing);
    expect(find.text(_dismissedHint), findsNothing);
    expect(storage.data, isEmpty, reason: '没有可靠的到期时间就不持久化');

    await _open(tester, bridge, prefs: prefs, accountId: 'acc-1');
    expect(
      find.text(_lowBanner),
      findsOneWidget,
      reason: '下一个页面实例照常提醒',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('英文界面：提示条文案与「撤销」都有译文', (tester) async {
    final bridge = _Bridge()
      ..channel.entitlement = _ent(now: _now, resetAt: _resetAt);
    await _open(tester, bridge, accountId: 'acc-1', english: true);
    await tester.tap(_closeButton);
    await _settle(tester);
    expect(find.text('No more reminders this quota period'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
