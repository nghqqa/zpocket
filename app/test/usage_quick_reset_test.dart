// 首页「用量速览」弹层 5 小时重置接入测试（入口二）：
// - 单账号在线 + 未过期机会 → 入口可见，确认后核销 FIVE_HOUR 并双刷新
//    （额度快照 getEntitlementSnapshot 与重置状态 getCodingPlanResetStatus
//    均被再次拉取，officialQuotaCache 走既有写路径同步更新）
// - used:false → 失败提示且不刷新
// - 离线缓存回放 / 无机会 / 机会全过期 → 一律不显示入口
// - 多账号：各账号按各自 bridge+family 独立展示，核销只落在发起账号
// - 申领机会（requestCodingPlanResetOpportunity）挂起不阻塞状态上屏，
//   且 10 分钟节流 + 在飞抑制下重复加载不重发
// - 320dp + en-US + 1.3x 字号：零溢出、零缺译、触控 ≥48dp
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/external_quota.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/official_account_quota.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/state/account_store.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/ui_prefs.dart';
import 'package:zpocket/transport/channel_client.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/rpc_frame_transport.dart';
import 'package:zpocket/ui/coding_plan_reset.dart';
import 'package:zpocket/ui/usage_quick_sheet.dart';

/// 脚本化 usage-stats 通道：方法计数 + 可控回复/挂起，供代际与节流断言。
class _ResetChannel extends ChannelClient {
  _ResetChannel({this.fiveHourExpireAts = const [], this.usedResult})
    : super(sendBody: (_) {});

  /// getCodingPlanResetStatus.availableFiveHourResets 的 expireAt（毫秒）。
  List<int> fiveHourExpireAts;

  /// useCodingPlanReset 的回复载荷（默认 {'used': true}）。
  Map<String, dynamic>? usedResult;

  /// 挂起 useCodingPlanReset（核销在飞 busy 锁测试用）。
  Completer<dynamic>? usePending;

  /// 挂起 requestCodingPlanResetOpportunity（申领节流/不阻塞测试用）。
  Completer<dynamic>? opportunityPending;

  int entCalls = 0;
  int statusCalls = 0;
  int opportunityCalls = 0;
  int useCalls = 0;
  final List<Map<String, dynamic>> useArgs = [];

  /// getCodingPlanResetStatus 的入参 scope（多账号 family 隔离断言用）。
  final List<Map<String, dynamic>> statusArgs = [];

  @override
  Future<dynamic> call(
    String channel,
    String method,
    List<Object?> args, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    switch (method) {
      case 'getEntitlementSnapshot':
        entCalls++;
        final acc = (args.first as Map)['accountAccess'] as Map;
        // Start Plan 无福利包：保持隐身，测试聚焦 Coding Plan 卡。
        if (acc['mode'] == 'start-plan') {
          return {'authenticated': true, 'unavailableReason': 'no_plan'};
        }
        return {
          'authenticated': true,
          'quota': {
            'level': 'pro',
            'limits': [
              {
                'type': 'TOKENS_LIMIT',
                'unit': 3,
                'number': 5,
                'percentage': 40,
              },
            ],
          },
        };
      case 'getCodingPlanUsageSnapshot':
        return {
          'summary': {'totalTokens': 1000, 'peakTokens': 100},
        };
      case 'getCodingPlanResetStatus':
        statusCalls++;
        statusArgs.add((args.first as Map).cast<String, dynamic>());
        return {
          'availableFiveHourResets': [
            for (final ms in fiveHourExpireAts) {'expireAt': ms},
          ],
          'availableWeekResets': <dynamic>[],
        };
      case 'requestCodingPlanResetOpportunity':
        opportunityCalls++;
        final pending = opportunityPending;
        if (pending != null) return pending.future;
        return {'granted': false};
      case 'useCodingPlanReset':
        useCalls++;
        useArgs.add((args.first as Map).cast<String, dynamic>());
        final pending = usePending;
        if (pending != null) return pending.future;
        return usedResult ?? {'used': true};
      default:
        return <String, dynamic>{};
    }
  }
}

class _ResetBridge implements BridgeSession {
  _ResetBridge(this.channel);
  final _ResetChannel channel;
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
  String? get workspaceKey => 'ws-usage-reset';
  @override
  String? get initialTaskId => null;
  @override
  ConversationTransport conversation(
    Map<String, dynamic> scope, {
    void Function(String line)? onLog,
  }) => ConversationTransport(session: this, scope: scope);
  @override
  void dispose() {}
}

class _ResetApp extends AppState {
  _ResetApp({
    BridgeSession? bridge,
    UiPrefs? prefs,
    super.accountStore,
    String? activeAccountId,
    Map<String, BridgeSession>? onlineBridgesByAccount,
  }) : _injectedBridge = bridge,
       _customPrefs = prefs,
       _injectedActiveId = activeAccountId,
       _onlineBridgesByAccount = onlineBridgesByAccount ?? const {};

  final BridgeSession? _injectedBridge;
  final UiPrefs? _customPrefs;
  final String? _injectedActiveId;
  final Map<String, BridgeSession> _onlineBridgesByAccount;

  @override
  BridgeSession? get bridge => _injectedBridge;

  @override
  UiPrefs get uiPrefs => _customPrefs ?? super.uiPrefs;

  @override
  String? get activeAccountId => _injectedActiveId ?? super.activeAccountId;

  @override
  BridgeSession? onlineBridgeForAccount(String accountId) {
    if (_onlineBridgesByAccount.containsKey(accountId)) {
      return _onlineBridgesByAccount[accountId];
    }
    final activeId = _injectedActiveId;
    if (activeId != null && accountId == activeId) {
      return _injectedBridge;
    }
    return super.onlineBridgeForAccount(accountId);
  }
}

class _ScriptedSecureStorage extends FlutterSecureStorage {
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

/// 恒 401 的 Start Plan 直连客户端（离线兜底路径不出福利包，保持隐身）。
OfficialStartPlanDirectClient _noStartClient() => OfficialStartPlanDirectClient(
  httpGet: (_, _) async => (statusCode: 401, body: '{}'),
);

/// 不触网的外部额度客户端（本文件不配外部订阅，恒不会被调用）。
ExternalQuotaClient _noExternalClient() =>
    ExternalQuotaClient(httpGet: (_, _) async => (statusCode: 500, body: '{}'));

void _mockTimeZone(WidgetTester tester) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('companion/timezone'),
    (_) async => 'Asia/Shanghai',
  );
  addTearDown(() {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('companion/timezone'),
      null,
    );
  });
}

/// 挂速览弹层并等首轮加载落地，返回页面 ctx 供场景间关闭弹层。
Future<BuildContext> _openSheet(
  WidgetTester tester, {
  required AppState app,
  TextScaler textScaler = TextScaler.noScaling,
}) async {
  late BuildContext ctx;
  await tester.pumpWidget(
    AppStateScope(
      app: app,
      child: MaterialApp(
        theme: buildAppTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              ctx = context;
              return ElevatedButton(
                key: const ValueKey('open-quick-reset'),
                onPressed: () => showUsageQuickSheet(
                  ctx,
                  externalClient: _noExternalClient(),
                  startPlanClient: _noStartClient(),
                ),
                child: const Text('open'),
              );
            },
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const ValueKey('open-quick-reset')));
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return ctx;
}

/// 有界泵推进（弹窗进场/核销后刷新落地；不用 pumpAndSettle——Snackbar
/// 计时器与在飞申领会让它超时）。
Future<void> _settle(WidgetTester tester, {int ticks = 8}) async {
  for (var i = 0; i < ticks; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  // 上游 v1.1.x 的核销账本与申领节流是进程级静态（冷却跨页面保持）：每个
  // 用例前后清空，否则上一个用例留下的冷却/「结果未明」轨迹会拦下下一个
  // 用例的申领或核销（与上游 usage_reset_flow_test 同款纪律）。
  setUp(() {
    ResetUseLedger.debugClear();
    ResetOpportunityGate.debugClear();
  });
  tearDown(() {
    ResetUseLedger.debugClear();
    ResetOpportunityGate.debugClear();
  });

  testWidgets('单账号在线+未过期机会：入口可见，核销 FIVE_HOUR 成功并双刷新', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    _mockTimeZone(tester);
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final channel = _ResetChannel(fiveHourExpireAts: [nowMs + 2 * 3600 * 1000]);
    final app = _ResetApp(bridge: _ResetBridge(channel));
    app.uiPrefs.markMemoryReady();

    await _openSheet(tester, app: app);

    expect(find.text('GLM Coding Pro'), findsWidgets);
    expect(find.text('可重置额度 ×1'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('usage-quick-reset-entry')),
      findsOneWidget,
    );
    final entBefore = channel.entCalls;
    final statusBefore = channel.statusCalls;

    await tester.tap(find.byKey(const ValueKey('usage-quick-reset-entry')));
    await _settle(tester, ticks: 3);
    expect(find.text('重置额度？'), findsOneWidget);
    expect(find.text('将核销一次重置机会，把 5 小时窗口额度恢复满额。'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '重置'));
    await _settle(tester);

    // 核销参数：resetType=FIVE_HOUR、幂等键非空且 <64、scope 对齐官方契约
    expect(channel.useCalls, 1);
    final useArg = channel.useArgs.single;
    expect(useArg['resetType'], 'FIVE_HOUR');
    final idem = useArg['idempotencyKey'] as String;
    expect(
      idem,
      matches(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      ),
      reason: '幂等键须为标准 UUIDv4——服务端拒收带后缀的键（业务码 3001）',
    );
    expect(
      useArg['preferredProviderId'],
      'account:bigmodel-individual-coding-plan',
    );
    expect(find.text('重置额度？'), findsNothing, reason: '确认框已关且只关了它');
    expect(find.text('已重置，额度刷新中'), findsOneWidget);
    expect(find.text('重置失败，请重试'), findsNothing);
    // 成功后额度快照与重置状态被再次拉取（officialQuotaCache 同路径落盘）
    expect(channel.entCalls, greaterThan(entBefore));
    expect(channel.statusCalls, greaterThan(statusBefore));
    expect(tester.takeException(), isNull);
  });

  testWidgets('核销返回 used:false：失败提示且不触发刷新', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    _mockTimeZone(tester);
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final channel = _ResetChannel(
      fiveHourExpireAts: [nowMs + 2 * 3600 * 1000],
      usedResult: {'used': false},
    );
    final app = _ResetApp(bridge: _ResetBridge(channel));
    app.uiPrefs.markMemoryReady();

    await _openSheet(tester, app: app);
    final entBefore = channel.entCalls;
    final statusBefore = channel.statusCalls;

    await tester.tap(find.byKey(const ValueKey('usage-quick-reset-entry')));
    await _settle(tester, ticks: 3);
    await tester.tap(find.widgetWithText(FilledButton, '重置'));
    await _settle(tester);

    expect(find.text('重置失败，请重试'), findsOneWidget);
    expect(find.text('已重置，额度刷新中'), findsNothing);
    expect(channel.useCalls, 1);
    // 失败不刷新：额度快照与重置状态不再拉取
    expect(channel.entCalls, entBefore);
    expect(channel.statusCalls, statusBefore);
    expect(tester.takeException(), isNull);
  });

  testWidgets('离线缓存态（usingCache）：不显示重置入口', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    _mockTimeZone(tester);
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final storage = _ScriptedSecureStorage();
    final accountStore = AccountStore(storage: storage);
    final accId = await accountStore.save(
      jwt: 'jwt-offline',
      provider: 'bigmodel',
      identity: 'offline-user',
    );
    final prefs = UiPrefs(storage: storage);
    await prefs.load();
    await prefs.saveOfficialQuotaCache(
      CachedOfficialQuota(
        accountId: accId,
        cachedAtMs: DateTime.now()
            .subtract(const Duration(minutes: 5))
            .millisecondsSinceEpoch,
        family: 'bigmodel',
        planName: 'GLM Coding Pro',
        windows: const [
          CachedQuotaWindow(
            label: '5 小时窗口',
            remainingPercent: 64,
            colorSlot: 0,
          ),
        ],
      ),
    );
    final app = _ResetApp(
      bridge: null, // 桌面完全离线
      prefs: prefs,
      accountStore: accountStore,
      activeAccountId: accId,
    );

    await _openSheet(tester, app: app);

    expect(find.text('GLM Coding Pro'), findsWidgets);
    expect(find.textContaining('缓存于'), findsOneWidget);
    expect(find.byKey(const ValueKey('usage-quick-reset-entry')), findsNothing);
    expect(find.textContaining('可重置额度'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('无机会与机会全过期：均不显示重置入口', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    _mockTimeZone(tester);
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // a) availableFiveHourResets 为空
    final emptyChannel = _ResetChannel(fiveHourExpireAts: const []);
    final emptyApp = _ResetApp(bridge: _ResetBridge(emptyChannel));
    emptyApp.uiPrefs.markMemoryReady();
    var ctx = await _openSheet(tester, app: emptyApp);
    expect(find.text('GLM Coding Pro'), findsWidgets);
    expect(find.byKey(const ValueKey('usage-quick-reset-entry')), findsNothing);
    expect(find.textContaining('可重置额度'), findsNothing);

    Navigator.of(ctx).pop();
    await tester.pumpAndSettle();

    // b) 机会存在但 expireAt 全部 ≤ now（解析侧过期过滤）
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final expiredChannel = _ResetChannel(
      fiveHourExpireAts: [nowMs - 60000, nowMs],
    );
    final expiredApp = _ResetApp(bridge: _ResetBridge(expiredChannel));
    expiredApp.uiPrefs.markMemoryReady();
    await _openSheet(tester, app: expiredApp);
    expect(find.text('GLM Coding Pro'), findsWidgets);
    expect(find.byKey(const ValueKey('usage-quick-reset-entry')), findsNothing);
    expect(find.textContaining('可重置额度'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('多账号：各自 bridge 独立展示，核销只落发起账号且 family 正确', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    _mockTimeZone(tester);
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final storage = _ScriptedSecureStorage();
    final accountStore = AccountStore(storage: storage);
    final mainId = await accountStore.save(
      jwt: 'jwt-main',
      provider: 'bigmodel',
      identity: 'main-uid',
    );
    await accountStore.renameAccount(mainId, '主号');
    final altId = await accountStore.save(
      jwt: 'jwt-alt',
      provider: 'bigmodel',
      identity: 'alt-uid',
    );
    await accountStore.renameAccount(altId, '备用号');

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    // 主号有 1 次机会；备用号无机会。
    final mainChannel = _ResetChannel(fiveHourExpireAts: [nowMs + 3600 * 1000]);
    final altChannel = _ResetChannel(fiveHourExpireAts: const []);
    final mainBridge = _ResetBridge(mainChannel);
    final altBridge = _ResetBridge(altChannel);
    final app = _ResetApp(
      bridge: mainBridge,
      accountStore: accountStore,
      activeAccountId: mainId,
      onlineBridgesByAccount: {mainId: mainBridge, altId: altBridge},
    );
    app.uiPrefs.markMemoryReady();

    await _openSheet(tester, app: app);

    expect(find.text('GLM Coding Pro · 主号'), findsWidgets);
    expect(find.text('GLM Coding Pro · 备用号'), findsWidgets);
    final mainEntry = find.byKey(ValueKey('usage-quick-reset-entry-$mainId'));
    expect(mainEntry, findsOneWidget);
    expect(
      find.byKey(ValueKey('usage-quick-reset-entry-$altId')),
      findsNothing,
      reason: '无机会账号不得出现入口',
    );
    expect(find.text('可重置额度 ×1'), findsOneWidget);

    await tester.ensureVisible(mainEntry);
    await tester.tap(mainEntry);
    await _settle(tester, ticks: 3);
    expect(find.text('重置额度？'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '重置'));
    await _settle(tester);

    // 隔离核销：只有主号的 bridge 收到 useCodingPlanReset，备用号不受影响
    expect(mainChannel.useCalls, 1);
    expect(altChannel.useCalls, 0);
    expect(
      mainChannel.useArgs.single['preferredProviderId'],
      'account:bigmodel-individual-coding-plan',
    );
    expect(mainChannel.useArgs.single['resetType'], 'FIVE_HOUR');
    expect(find.text('已重置，额度刷新中'), findsOneWidget);
    // 备用号卡片照常（无入口、额度数据不变）
    expect(
      find.byKey(ValueKey('usage-quick-reset-entry-$altId')),
      findsNothing,
    );
    expect(find.text('GLM Coding Pro · 备用号'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('多账号 zai/bigmodel 各有机会：状态与核销按账号 bridge + family 隔离', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    _mockTimeZone(tester);
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final storage = _ScriptedSecureStorage();
    final accountStore = AccountStore(storage: storage);
    final bmId = await accountStore.save(
      jwt: 'jwt-bm',
      provider: 'bigmodel',
      identity: 'bm-uid',
    );
    await accountStore.renameAccount(bmId, '大模型号');
    final zaiId = await accountStore.save(
      jwt: 'jwt-zai',
      provider: 'zai',
      identity: 'zai-uid',
    );
    await accountStore.renameAccount(zaiId, '国际号');

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    // 两个账号各有 1 次机会，family 不同（bigmodel / zai）。
    final bmChannel = _ResetChannel(fiveHourExpireAts: [nowMs + 3600 * 1000]);
    final zaiChannel = _ResetChannel(
      fiveHourExpireAts: [nowMs + 2 * 3600 * 1000],
    );
    final bmBridge = _ResetBridge(bmChannel);
    final zaiBridge = _ResetBridge(zaiChannel);
    final app = _ResetApp(
      bridge: bmBridge,
      accountStore: accountStore,
      activeAccountId: bmId,
      onlineBridgesByAccount: {bmId: bmBridge, zaiId: zaiBridge},
    );
    app.uiPrefs.markMemoryReady();

    await _openSheet(tester, app: app);

    // 状态请求：各走自己账号的 bridge，scope 带各自的 family。
    expect(bmChannel.statusCalls, 1);
    expect(zaiChannel.statusCalls, 1);
    expect(
      bmChannel.statusArgs.single['preferredProviderId'],
      'account:bigmodel-individual-coding-plan',
    );
    expect(
      zaiChannel.statusArgs.single['preferredProviderId'],
      'account:zai-individual-coding-plan',
    );
    final bmEntry = find.byKey(ValueKey('usage-quick-reset-entry-$bmId'));
    final zaiEntry = find.byKey(ValueKey('usage-quick-reset-entry-$zaiId'));
    expect(bmEntry, findsOneWidget);
    expect(zaiEntry, findsOneWidget, reason: 'zai 账号按自己的 bridge 拿到机会');
    expect(find.text('可重置额度 ×1'), findsNWidgets(2));

    // 在 zai 账号上核销：只落 zai 的 bridge，scope 为 zai，bigmodel 零影响。
    final bmEntBefore = bmChannel.entCalls;
    final bmStatusBefore = bmChannel.statusCalls;
    await tester.ensureVisible(zaiEntry);
    await tester.tap(zaiEntry);
    await _settle(tester, ticks: 3);
    expect(find.text('重置额度？'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '重置'));
    await _settle(tester);

    expect(zaiChannel.useCalls, 1);
    expect(bmChannel.useCalls, 0, reason: '核销只落发起账号的 bridge');
    expect(
      zaiChannel.useArgs.single['preferredProviderId'],
      'account:zai-individual-coding-plan',
    );
    expect(zaiChannel.useArgs.single['resetType'], 'FIVE_HOUR');
    expect(zaiChannel.entCalls, greaterThan(1), reason: '发起账号强制刷新额度');
    expect(bmChannel.entCalls, bmEntBefore, reason: '另一账号不因本次核销重拉');
    expect(bmChannel.statusCalls, bmStatusBefore);
    expect(bmEntry, findsOneWidget, reason: 'bigmodel 卡片与入口不受影响');
    expect(find.text('已重置，额度刷新中'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('320dp + en-US + 1.3x 字号：入口零溢出零缺译且触控 ≥48dp', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    _mockTimeZone(tester);
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    addTearDown(L10n.resetForTest);
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final channel = _ResetChannel(fiveHourExpireAts: [nowMs + 2 * 3600 * 1000]);
    final app = _ResetApp(bridge: _ResetBridge(channel));
    app.uiPrefs.markMemoryReady();

    await _openSheet(tester, app: app, textScaler: TextScaler.linear(1.3));

    expect(find.text('Resettable quota ×1'), findsOneWidget);
    expect(find.text('Reset'), findsOneWidget);
    final entryFinder = find.byKey(const ValueKey('usage-quick-reset-entry'));
    expect(entryFinder, findsOneWidget);
    // design_guard 口径：按钮自身 renderBox 短边 ≥48dp
    final box = tester.renderObject<RenderBox>(entryFinder);
    expect(box.size.shortestSide, greaterThanOrEqualTo(48.0));
    expect(tester.takeException(), isNull);
    expect(L10n.missingTranslations, isEmpty);
  });

  testWidgets('核销在飞：确认框取消/重置双禁用防双发，完成后成功收口', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    _mockTimeZone(tester);
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final channel = _ResetChannel(fiveHourExpireAts: [nowMs + 2 * 3600 * 1000]);
    final useGate = Completer<dynamic>();
    channel.usePending = useGate;
    final app = _ResetApp(bridge: _ResetBridge(channel));
    app.uiPrefs.markMemoryReady();

    await _openSheet(tester, app: app);
    final entBefore = channel.entCalls;

    await tester.tap(find.byKey(const ValueKey('usage-quick-reset-entry')));
    await _settle(tester, ticks: 3);
    await tester.tap(find.widgetWithText(FilledButton, '重置'));
    await tester.pump();

    // busy 锁：取消与重置同时禁用（barrier 不可点关由 barrierDismissible 保证）
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, '取消'))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '重置'))
          .onPressed,
      isNull,
    );
    // 在飞期间狂点重置不再触发第二发
    await tester.tap(
      find.widgetWithText(FilledButton, '重置'),
      warnIfMissed: false,
    );
    await tester.pump();
    expect(channel.useCalls, 1);

    // 放行核销 → 确认框关闭、成功提示、额度与状态双刷新
    useGate.complete({'used': true});
    await _settle(tester);
    expect(find.text('重置额度？'), findsNothing);
    expect(find.text('已重置，额度刷新中'), findsOneWidget);
    expect(channel.entCalls, greaterThan(entBefore));
    expect(channel.statusCalls, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('申领挂起不阻塞状态上屏；10 分钟内重复加载不重复申领', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    _mockTimeZone(tester);
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final channel = _ResetChannel(fiveHourExpireAts: [nowMs + 2 * 3600 * 1000]);
    final oppGate = Completer<dynamic>();
    channel.opportunityPending = oppGate;
    final app = _ResetApp(bridge: _ResetBridge(channel));
    app.uiPrefs.markMemoryReady();

    await _openSheet(tester, app: app);

    expect(channel.opportunityCalls, 1);
    expect(channel.statusCalls, 1);
    expect(
      find.byKey(const ValueKey('usage-quick-reset-entry')),
      findsOneWidget,
      reason: '申领挂起时状态照常上屏',
    );
    final entBefore = channel.entCalls;
    final statusBefore = channel.statusCalls;

    // 手动刷新重走全量加载：挂起中的申领不重发（在飞抑制 + 节流窗）
    await tester.tap(find.byKey(const ValueKey('usage-quick-refresh')));
    await _settle(tester);

    expect(channel.opportunityCalls, 1, reason: '10 分钟节流内不重复申领');
    expect(channel.entCalls, greaterThan(entBefore), reason: '额度快照重拉');
    expect(channel.statusCalls, greaterThan(statusBefore), reason: '重置状态重拉');
    expect(
      find.byKey(const ValueKey('usage-quick-reset-entry')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
