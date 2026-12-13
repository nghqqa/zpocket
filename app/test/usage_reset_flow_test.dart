import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/transport/channel_client.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/rpc_frame_transport.dart';
import 'package:zpocket/ui/coding_plan_reset.dart';
import 'package:zpocket/ui/usage_page.dart';

/// 用量页「重置额度」全链路：申领、状态、核销三步向服务端发什么、
/// 失败时用户看不看得到、机会到期后还能不能点、确认框防连点。
///
/// 背景：手机端发出的幂等键带后缀，服务端一律按参数错误（400/3001）
/// 拒绝；核销失败时提示被底部弹层盖住，用户只看到确认框消失。
///
/// 核销不可撤回：结果未明（超时）时带新键重试会多扣一张机会，所以重试
/// 必须复用原键、且先对账（官方 use 幂等契约）。申领节流在进程级，退出
/// 再进页面绕不开。

/// 官方 createIdempotencyKey 同构的 UUIDv4。
final RegExp _uuidV4 = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

class _ResetChannel extends ChannelClient {
  _ResetChannel() : super(sendBody: (_) {});

  Map<String, dynamic>? resetStatus;

  /// useCodingPlanReset 的脚本：非 null 则抛出；usePending 优先。
  Object? useError;
  Completer<dynamic>? usePending;

  /// requestCodingPlanResetOpportunity 的脚本：非 null 则抛出；
  /// opportunityPending 优先（申领挂在飞）。
  Object? opportunityError;
  Completer<dynamic>? opportunityPending;

  /// 通道调用流水（方法名 + 首参）。
  final calls = <({String method, Map<String, dynamic> args})>[];

  Iterable<Map<String, dynamic>> argsOf(String method) =>
      calls.where((c) => c.method == method).map((c) => c.args);

  @override
  Future<dynamic> call(
    String channel,
    String method,
    List<Object?> args, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final first = args.isNotEmpty && args.first is Map
        ? Map<String, dynamic>.from(args.first as Map)
        : <String, dynamic>{};
    calls.add((method: method, args: first));
    switch (method) {
      case 'getCodingPlanUsageSnapshot':
        return {
          'activity': {'summary': <String, dynamic>{}},
        };
      case 'getAppUsageSnapshot':
        return {
          'summary': {'totalTokens': 100, 'activeDays': 2},
          'heatmap': <String, dynamic>{},
        };
      case 'getCodingPlanResetStatus':
        return resetStatus ?? <String, dynamic>{};
      case 'requestCodingPlanResetOpportunity':
        final pendingOpportunity = opportunityPending;
        if (pendingOpportunity != null) return pendingOpportunity.future;
        if (opportunityError != null) throw opportunityError!;
        return {'granted': false, 'nextTryAt': null};
      case 'useCodingPlanReset':
        final pending = usePending;
        if (pending != null) return pending.future;
        if (useError != null) throw useError!;
        return {'used': true};
      default:
        return <String, dynamic>{};
    }
  }
}

class _ResetBridge implements BridgeSession {
  final scripted = _ResetChannel();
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
  String? get workspaceKey => 'ws-reset';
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

class _ResetApp extends AppState {
  final _ResetBridge _bridge = _ResetBridge();
  @override
  BridgeSession? get bridge => _bridge;
}

void main() {
  // 申领节流与核销轨迹是进程级的（跨页面实例保持）：用例之间要清干净。
  setUp(() {
    ResetOpportunityGate.debugClear();
    ResetUseLedger.debugClear();
  });
  tearDown(() {
    ResetOpportunityGate.debugClear();
    ResetUseLedger.debugClear();
  });

  /// 连续推进帧，等异步加载与弹层动画收尾。
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 18; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// 点一次 AppBar 刷新。
  Future<void> refresh(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.refresh));
    await settle(tester);
  }


  Future<_ResetChannel> pumpPage(
    WidgetTester tester, {
    Map<String, dynamic>? resetStatus,
    Object? opportunityError,
    Completer<dynamic>? opportunityPending,
  }) async {
    // 图表节在 ListView 懒构建视口之下：调高测试表面让全部子项构建。
    await tester.binding.setSurfaceSize(const Size(412, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('companion/timezone'),
      (call) async => 'Asia/Shanghai',
    );
    final app = _ResetApp();
    final channel = app.bridge!.channels as _ResetChannel;
    channel.resetStatus = resetStatus;
    channel.opportunityError = opportunityError;
    channel.opportunityPending = opportunityPending;
    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(theme: buildAppTheme(), home: const UsagePage()),
      ),
    );
    await settle(tester);
    return channel;
  }

  Map<String, dynamic> weekOpportunity({int seconds = 3600}) => {
    'availableFiveHourResets': <Object>[],
    'availableWeekResets': [
      {
        'expireAt': DateTime.now()
            .add(Duration(seconds: seconds))
            .millisecondsSinceEpoch,
      },
    ],
  };

  /// 打开弹层并点周额度行的「重置」，停在确认框。
  Future<void> openWeekConfirm(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('reset-opportunity-badge')));
    await settle(tester);
    expect(find.text('可重置额度'), findsOneWidget, reason: '前置：弹层已开');
    // 5 小时行 0 次为禁用钮，仍是 FilledButton——末位=周额度行。
    await tester.tap(find.widgetWithText(FilledButton, '重置').last);
    await settle(tester);
    expect(find.byType(AlertDialog), findsOneWidget, reason: '前置：确认框已开');
  }

  Finder confirmButton() => find.descendant(
    of: find.byType(AlertDialog),
    matching: find.widgetWithText(FilledButton, '重置'),
  );

  testWidgets('周额度重置：核销请求带纯 UUID 幂等键、WEEK 类型与套餐范围', (
    tester,
  ) async {
    resetConfirmGuardWindow = Duration.zero;
    addTearDown(
      () => resetConfirmGuardWindow = const Duration(milliseconds: 500),
    );
    final channel = await pumpPage(
      tester,
      resetStatus: weekOpportunity(),
    );

    // 申领新机会的请求同样必须是纯 UUID。
    final opportunity = channel.argsOf('requestCodingPlanResetOpportunity');
    expect(opportunity, hasLength(1), reason: '开页申领一次');
    expect(
      opportunity.single['idempotencyKey'],
      matches(_uuidV4),
      reason: '服务端按 UUID 校验，带后缀即 400/3001',
    );

    await openWeekConfirm(tester);
    expect(find.text('重置本周额度？'), findsOneWidget);
    await tester.tap(confirmButton());
    await settle(tester);

    final use = channel.argsOf('useCodingPlanReset').toList();
    expect(use, hasLength(1), reason: '一次确认只发一次核销');
    expect(
      use.single['idempotencyKey'],
      matches(_uuidV4),
      reason: '核销请求的幂等键必须是 36 字符 UUIDv4',
    );
    expect(use.single['resetType'], 'WEEK');
    expect(
      use.single['preferredProviderId'],
      'account:bigmodel-individual-coding-plan',
    );
    expect(use.single['accountAccess'], {
      'type': 'zhipu-account',
      'accountType': 'bigmodel',
      'mode': 'individual-coding-plan',
      'entitled': true,
    });
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('可重置额度'), findsNothing, reason: '成功后弹层收起');
    expect(find.text('重置成功'), findsOneWidget);
  });

  testWidgets('核销被服务端拒绝：弹层与确认框都收起，失败原因可见', (
    tester,
  ) async {
    resetConfirmGuardWindow = Duration.zero;
    addTearDown(
      () => resetConfirmGuardWindow = const Duration(milliseconds: 500),
    );
    final channel = await pumpPage(
      tester,
      resetStatus: weekOpportunity(),
    );
    channel.useError = ChannelRpcError(
      'coding_plan_reset_api_error:3001 (x-request-id:demo)',
      null,
    );

    await openWeekConfirm(tester);
    await tester.tap(confirmButton());
    await settle(tester);

    expect(find.byType(AlertDialog), findsNothing, reason: '确认框收起');
    // 失败提示画在本页 Scaffold 底部：弹层不收起就被它整个盖住，
    // 用户只看到确认框消失——「点了没反应」。
    expect(find.text('可重置额度'), findsNothing, reason: '弹层必须一并收起');
    expect(find.byType(BottomSheet), findsNothing);
    expect(
      find.textContaining('服务端拒绝了本次重置'),
      findsOneWidget,
      reason: '失败原因要上屏，且不能被别的层遮挡',
    );
    expect(find.text('重置成功'), findsNothing);
    // 失败后重拉状态，徽标数据回到最新。
    expect(channel.argsOf('getCodingPlanResetStatus').length, greaterThanOrEqualTo(2));
  });

  testWidgets('核销在飞期间按钮禁用：重复点击不发出第二次核销', (tester) async {
    resetConfirmGuardWindow = Duration.zero;
    addTearDown(
      () => resetConfirmGuardWindow = const Duration(milliseconds: 500),
    );
    final channel = await pumpPage(
      tester,
      resetStatus: weekOpportunity(),
    );
    await openWeekConfirm(tester);
    channel.usePending = Completer<dynamic>();

    await tester.tap(confirmButton());
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      tester.widget<FilledButton>(confirmButton()).onPressed,
      isNull,
      reason: '在飞期确认钮禁用',
    );
    await tester.tap(confirmButton(), warnIfMissed: false);
    channel.usePending!.complete({'used': true});
    await settle(tester);
    expect(channel.argsOf('useCodingPlanReset'), hasLength(1));
  });

  testWidgets('确认框防连点：窗口内的点击不核销，窗口外才发请求', (tester) async {
    final channel = await pumpPage(
      tester,
      resetStatus: weekOpportunity(),
    );
    // 真实时钟判定的窗口：拉长到 1 小时，保证「窗口内」的点击确定被忽略。
    resetConfirmGuardWindow = const Duration(hours: 1);
    addTearDown(
      () => resetConfirmGuardWindow = const Duration(milliseconds: 500),
    );

    await openWeekConfirm(tester);
    await tester.tap(confirmButton());
    await tester.pump(const Duration(milliseconds: 100));
    expect(channel.argsOf('useCodingPlanReset'), isEmpty,
        reason: '连点穿透不得核销');
    expect(find.byType(AlertDialog), findsOneWidget, reason: '确认框仍在');

    resetConfirmGuardWindow = Duration.zero;
    await tester.tap(confirmButton());
    await settle(tester);
    expect(channel.argsOf('useCodingPlanReset'), hasLength(1));
  });

  testWidgets('机会已到期：该行按钮禁用；全部到期时徽标隐藏', (tester) async {
    final expired = DateTime.now()
        .subtract(const Duration(seconds: 5))
        .millisecondsSinceEpoch;
    final alive = DateTime.now()
        .add(const Duration(hours: 1))
        .millisecondsSinceEpoch;
    final channel = await pumpPage(tester);

    channel.resetStatus = {
      'availableFiveHourResets': [
        {'expireAt': alive},
      ],
      'availableWeekResets': [
        {'expireAt': expired},
      ],
    };
    await tester.tap(find.byIcon(Icons.refresh));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('reset-opportunity-badge')));
    await settle(tester);
    expect(find.text('周额度重置'), findsOneWidget);
    final weekButton = find.widgetWithText(FilledButton, '重置').last;
    expect(
      tester.widget<FilledButton>(weekButton).onPressed,
      isNull,
      reason: '已到期的机会不得再核销',
    );
    expect(find.text('0 次'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, '重置').first)
          .onPressed,
      isNotNull,
      reason: '未到期的 5 小时机会照常可核销',
    );

    // 全部到期：徽标不再渲染（官方：机会过期后立即隐藏）。
    await tester.tapAt(const Offset(20, 20)); // 点弹层屏障收起弹层
    await settle(tester);
    expect(find.text('可重置额度'), findsNothing);
    channel.resetStatus = {
      'availableFiveHourResets': [
        {'expireAt': expired},
      ],
      'availableWeekResets': <Object>[],
    };
    await tester.tap(find.byIcon(Icons.refresh));
    await settle(tester);
    expect(find.byKey(const ValueKey('reset-opportunity-badge')), findsNothing,
        reason: '全部到期的机会不再展示徽标');
    expect(find.text('可重置额度'), findsNothing);
  });

  testWidgets('申领失败后进入冷却：连续刷新不重复申领，状态照常可取', (
    tester,
  ) async {
    // 开页那一次申领就失败（网络超时）：失败同样要进入冷却。
    final channel = await pumpPage(
      tester,
      resetStatus: weekOpportunity(),
      opportunityError: Exception('fetch timed out'),
    );
    expect(channel.argsOf('requestCodingPlanResetOpportunity'), hasLength(1));

    // 前置：刷新确实在跑（状态查询每次都发），冷却只挡申领不挡查询。
    final statusBefore = channel.argsOf('getCodingPlanResetStatus').length;
    await refresh(tester);
    await refresh(tester);
    expect(channel.argsOf('getCodingPlanResetStatus').length, statusBefore + 2,
        reason: '刷新空转也会让「不重复申领」恒成立，先钉住刷新真的发了请求');
    expect(channel.argsOf('requestCodingPlanResetOpportunity'), hasLength(1));

    // 失败同样计时：此前只有成功才节流，失败时每次刷新都再发一次
    // （桌面端日志里出现过 31 秒内 4 次被拒的申领）。
    for (var i = 0; i < 3; i++) {
      await refresh(tester);
    }
    expect(channel.argsOf('requestCodingPlanResetOpportunity'), hasLength(1),
        reason: '冷却期内的刷新不得重复申领');
    expect(find.byKey(const ValueKey('reset-opportunity-badge')), findsOneWidget,
        reason: '申领失败不影响已有机会的展示');
  });

  testWidgets('申领成功后 10 分钟内不重复申领', (tester) async {
    final channel = await pumpPage(tester, resetStatus: weekOpportunity());
    final statusBefore = channel.argsOf('getCodingPlanResetStatus').length;
    for (var i = 0; i < 2; i++) {
      await refresh(tester);
    }
    expect(channel.argsOf('getCodingPlanResetStatus').length, statusBefore + 2);
    expect(channel.argsOf('requestCodingPlanResetOpportunity'), hasLength(1));
  });

  testWidgets('申领挂在飞时刷新：并入同一次请求，不连发', (tester) async {
    final pending = Completer<dynamic>();
    final channel = await pumpPage(
      tester,
      resetStatus: weekOpportunity(),
      opportunityPending: pending,
    );
    // 开页那次申领还没返回——此前节流在请求返回后才计时，这期间每次
    // 刷新都会再发一次（不同幂等键）。
    await refresh(tester);
    await refresh(tester);
    expect(channel.argsOf('requestCodingPlanResetOpportunity'), hasLength(1),
        reason: '在飞期间不连发');
    pending.complete({'granted': false, 'nextTryAt': null});
    await settle(tester);
    await refresh(tester);
    expect(channel.argsOf('requestCodingPlanResetOpportunity'), hasLength(1),
        reason: '返回后进入冷却');
  });

  testWidgets('冷却跨页面实例保持：退出再进用量页不重复申领', (tester) async {
    final first = await pumpPage(tester, resetStatus: weekOpportunity());
    expect(first.argsOf('requestCodingPlanResetOpportunity'), hasLength(1));
    // 新的路由、新的页面状态（各自一个通道流水）：节流此前挂在页面状态上，
    // 退出再进就绕开了。先卸载旧树，确保第二个页面是全新的 State。
    await tester.pumpWidget(const SizedBox.shrink());
    final second = await pumpPage(tester, resetStatus: weekOpportunity());
    expect(second.argsOf('requestCodingPlanResetOpportunity'), isEmpty,
        reason: '第一个页面刚申领过，冷却期内新页面实例不得再申领');
    expect(second.argsOf('getCodingPlanResetStatus'), isNotEmpty,
        reason: '冷却只挡申领，状态照常可取');
  });

  testWidgets('核销超时后重试：复用上一次的幂等键，不发第二次新核销', (tester) async {
    resetConfirmGuardWindow = Duration.zero;
    addTearDown(
      () => resetConfirmGuardWindow = const Duration(milliseconds: 500),
    );
    final channel = await pumpPage(tester, resetStatus: weekOpportunity());
    // 请求超时：服务端可能其实已经处理。
    channel.useError = TimeoutException('use rpc timed out');
    await openWeekConfirm(tester);
    await tester.tap(confirmButton());
    await settle(tester);
    expect(find.text('重置请求超时，请检查网络后重试'), findsOneWidget);
    final firstKey =
        channel.argsOf('useCodingPlanReset').single['idempotencyKey'];

    // 对账后机会还在、使用历史没变：结果仍未明——复用原键再发，服务端
    // 按键去重；带新键就是又一次核销，会多扣一张机会。
    channel.useError = null;
    await openWeekConfirm(tester);
    await tester.tap(confirmButton());
    await settle(tester);
    final methods = channel.calls.map((c) => c.method).toList();
    final useIdx = <int>[
      for (var i = 0; i < methods.length; i++)
        if (methods[i] == 'useCodingPlanReset') i,
    ];
    expect(useIdx, hasLength(2));
    final use = channel.argsOf('useCodingPlanReset').toList();
    expect(use[1]['idempotencyKey'], firstKey);
    expect(
      methods.sublist(useIdx.first + 1, useIdx.last),
      contains('getCodingPlanResetStatus'),
      reason: '重试前先强制对账一次',
    );
    expect(find.text('重置成功'), findsOneWidget);
  });

  testWidgets('核销超时后对账显示上一次已生效：不再发第二次核销', (tester) async {
    resetConfirmGuardWindow = Duration.zero;
    addTearDown(
      () => resetConfirmGuardWindow = const Duration(milliseconds: 500),
    );
    final channel = await pumpPage(tester, resetStatus: weekOpportunity());
    channel.useError = TimeoutException('use rpc timed out');
    await openWeekConfirm(tester);
    await tester.tap(confirmButton());
    await settle(tester);
    // 让失败提示条（6s）先走完，后面的提示才不会排在它后面。
    await tester.pump(const Duration(seconds: 7));
    // 服务端其实已经核销：机会没了、使用历史多了新的一条。
    channel.resetStatus = {
      'availableFiveHourResets': <Object>[],
      'availableWeekResets': <Object>[],
      'latestWeekResetHistory': {
        'usedAt': DateTime.now().millisecondsSinceEpoch,
      },
    };
    await openWeekConfirm(tester);
    await tester.tap(confirmButton());
    await settle(tester);
    expect(channel.argsOf('useCodingPlanReset'), hasLength(1),
        reason: '上一次已生效，不得再发');
    expect(find.text('上一次重置已生效，无需重复操作'), findsOneWidget);
    expect(find.text('可重置额度'), findsNothing, reason: '弹层一并收起');
  });

  /// 两张未过期的周额度机会。
  Map<String, dynamic> twoWeekOpportunities() => {
    'availableFiveHourResets': <Object>[],
    'availableWeekResets': [
      for (var i = 1; i <= 2; i++)
        {
          'expireAt': DateTime.now()
              .add(Duration(hours: 3 + i))
              .millisecondsSinceEpoch,
        },
    ],
  };

  testWidgets('核销超时但服务端其实已处理：按成功提示，不叫用户重试', (tester) async {
    resetConfirmGuardWindow = Duration.zero;
    addTearDown(
      () => resetConfirmGuardWindow = const Duration(milliseconds: 500),
    );
    final channel = await pumpPage(tester, resetStatus: weekOpportunity());
    await openWeekConfirm(tester);
    channel.useError = TimeoutException('use rpc timed out');
    // 请求超时，但服务端已经核销：机会没了、使用历史多了新的一条。
    channel.resetStatus = {
      'availableFiveHourResets': <Object>[],
      'availableWeekResets': <Object>[],
      'latestWeekResetHistory': {
        'usedAt': DateTime.now().millisecondsSinceEpoch,
      },
    };
    await tester.tap(confirmButton());
    await settle(tester);
    // 此前照旧提示「重置请求超时，请检查网络后重试」，而这一次重置其实已经
    // 生效——用户照提示再点，就是一次全新的核销，多扣一张。
    expect(find.text('重置成功'), findsOneWidget);
    expect(find.text('重置请求超时，请检查网络后重试'), findsNothing);
    expect(channel.argsOf('useCodingPlanReset'), hasLength(1));
    expect(find.text('可重置额度'), findsNothing, reason: '弹层一并收起');
    expect(find.byKey(const ValueKey('reset-opportunity-badge')), findsNothing,
        reason: '机会已用掉，徽标消失');
  });

  testWidgets('两张机会、超时后服务端已处理一张：按成功提示，余量照常显示，再点是新的一次', (
    tester,
  ) async {
    resetConfirmGuardWindow = Duration.zero;
    addTearDown(
      () => resetConfirmGuardWindow = const Duration(milliseconds: 500),
    );
    final channel = await pumpPage(tester, resetStatus: twoWeekOpportunities());
    await openWeekConfirm(tester);
    channel.useError = TimeoutException('use rpc timed out');
    final remaining =
        twoWeekOpportunities()['availableWeekResets']![1] as Map<String, dynamic>;
    channel.resetStatus = {
      'availableFiveHourResets': <Object>[],
      'availableWeekResets': [remaining],
      'latestWeekResetHistory': {
        'usedAt': DateTime.now().millisecondsSinceEpoch,
      },
    };
    await tester.tap(confirmButton());
    await settle(tester);
    expect(find.text('重置成功'), findsOneWidget);
    expect(find.text('重置请求超时，请检查网络后重试'), findsNothing);
    final firstKey =
        channel.argsOf('useCodingPlanReset').single['idempotencyKey'];
    expect(find.byKey(const ValueKey('reset-opportunity-badge')), findsOneWidget,
        reason: '余下一张照常显示');
    expect(find.textContaining('1 次重置额度'), findsOneWidget);

    // 上一次已有结论：之后明确再点一次是新的一次核销，用新键。
    channel.useError = null;
    await tester.pump(const Duration(seconds: 7));
    await openWeekConfirm(tester);
    await tester.tap(confirmButton());
    await settle(tester);
    final use = channel.argsOf('useCodingPlanReset').toList();
    expect(use, hasLength(2));
    expect(use[1]['idempotencyKey'], isNot(firstKey));
  });

  testWidgets('超时后对账显示上一次已生效且仍有余量：重试被拦下，不多扣', (tester) async {
    resetConfirmGuardWindow = Duration.zero;
    addTearDown(
      () => resetConfirmGuardWindow = const Duration(milliseconds: 500),
    );
    final channel = await pumpPage(tester, resetStatus: twoWeekOpportunities());
    await openWeekConfirm(tester);
    channel.useError = TimeoutException('use rpc timed out');
    await tester.tap(confirmButton());
    await settle(tester);
    // 失败后的那次刷新还没读到服务端的新记录：结果算未明，照常提示失败。
    expect(find.text('重置请求超时，请检查网络后重试'), findsOneWidget);
    expect(channel.argsOf('useCodingPlanReset'), hasLength(1));
    await tester.pump(const Duration(seconds: 7));

    // 重试时对账读到：上一次已生效，还剩一张。用户是在重试上一次，不是要
    // 再重置一次——不得再发。
    final remaining =
        twoWeekOpportunities()['availableWeekResets']![1] as Map<String, dynamic>;
    channel.resetStatus = {
      'availableFiveHourResets': <Object>[],
      'availableWeekResets': [remaining],
      'latestWeekResetHistory': {
        'usedAt': DateTime.now().millisecondsSinceEpoch,
      },
    };
    await openWeekConfirm(tester);
    await tester.tap(confirmButton());
    await settle(tester);
    expect(channel.argsOf('useCodingPlanReset'), hasLength(1));
    expect(find.text('上一次重置已生效，无需重复操作'), findsOneWidget);
    expect(find.text('可重置额度'), findsNothing, reason: '弹层一并收起');
    expect(find.byKey(const ValueKey('reset-opportunity-badge')), findsOneWidget,
        reason: '余下一张照常显示');
  });

  testWidgets('机会在页面上到期：徽标卸载、秒针停走并重拉一次状态', (tester) async {
    final soon = DateTime.now()
        .add(const Duration(hours: 1))
        .millisecondsSinceEpoch;
    final expired = DateTime.now()
        .subtract(const Duration(seconds: 1))
        .millisecondsSinceEpoch;
    final channel = await pumpPage(tester, resetStatus: {
      'availableFiveHourResets': [
        {'expireAt': soon},
      ],
    });
    final badge = find.byKey(const ValueKey('reset-opportunity-badge'));
    expect(badge, findsOneWidget, reason: '前置：徽标在场');
    final statusBefore = channel.argsOf('getCodingPlanResetStatus').length;

    // 把徽标的时钟拨过到期时刻（秒针按真实时钟到期，pump 不推进它）；
    // 服务端那边机会也已不在。测试环境默认不在前台生命周期，先拨到前台。
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    UsagePage.debugResetNow = () => DateTime.now().add(const Duration(hours: 2));
    addTearDown(() => UsagePage.debugResetNow = null);
    channel.resetStatus = {
      'availableFiveHourResets': [
        {'expireAt': expired},
      ],
    };
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(badge, findsNothing, reason: '到期后徽标连同占位一起卸载');
    expect(UsagePage.debugResetTickerActive, isFalse,
        reason: '修复前徽标自隐藏后秒针仍每秒空转，离线时可一直转到下次刷新');
    expect(channel.argsOf('getCodingPlanResetStatus').length, greaterThan(statusBefore),
        reason: '到期后立即重拉一次最新状态');
  });
}
