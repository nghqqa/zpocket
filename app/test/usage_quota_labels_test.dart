// 三处额度叫法统一（会话用量卡／用量页／用量速览都用
// 官方悬停卡口径「5 小时 / 每周 / 工具调用 / ZCode MCP」）＋用量页「工具
// 调用」只取每月那条（官方 findCodingPlanQuotaLimit(limits,"TIME_LIMIT",5,1)）。
// 修前：用量页写「5 小时窗口 / 每周用量 / 每月工具调用」，且工具调用取第一条
// TIME_LIMIT——同屏另有每周工具档时会把那条当成每月的画。
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/transport/channel_client.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/rpc_frame_transport.dart';
import 'package:zpocket/ui/usage_page.dart';

import 'local_time_text.dart';
import 'real_font_snapshot.dart';

class _LabelsChannel extends ChannelClient {
  _LabelsChannel({this.snapshot, this.byProvider}) : super(sendBody: (_) {});

  /// 加油包旅程缝：灰度开关与只读响应；默认开启但无包（不显示卡）。
  bool creditsRollout = true;
  Map<String, dynamic>? credits = const {
    'balance': {'remainingPercent': 0, 'packageCount': 0},
  };
  final creditCalls = <Map<String, dynamic>>[];

  /// 给了就原样返回的额度快照（缺数据场景用）。
  final Map<String, dynamic>? snapshot;

  /// 按 preferredProviderId 分档返回（自动种子回落／团队套餐原因用例）。
  /// 给了就优先于 [snapshot]；未列出的 provider 返回 null（= 查询失败）。
  final Map<String, Map<String, dynamic>?>? byProvider;

  static final _now = DateTime.now();
  static int _msIn(Duration d) => _now.add(d).millisecondsSinceEpoch;

  @override
  Future<dynamic> call(
    String channel,
    String method,
    List<Object?> args, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    switch (method) {
      case 'getEntitlementSnapshot':
        if (byProvider != null) {
          final raw = args.isNotEmpty && args.first is Map
              ? args.first as Map
              : const <Object?, Object?>{};
          return byProvider!['${raw['preferredProviderId'] ?? ''}'];
        }
        return snapshot ?? {
          'authenticated': true,
          'provider': {
            'id': 'account:bigmodel-individual-coding-plan',
          },
          'subscription': {
            'details': [
              {'productName': 'Coding Pro'},
            ],
          },
          'quota': {
            'level': 'pro',
            'limits': [
              // 干扰项：官方 e2e 夹具里那种不带 unit/number 的旧形态
              // TIME_LIMIT，排在每月那条前面（剩余 20%）——只认每月那条。
              {'type': 'TIME_LIMIT', 'percentage': 80},
              {
                'type': 'TOKENS_LIMIT',
                'unit': 3,
                'number': 5,
                'percentage': 40,
                'nextResetTime': _msIn(const Duration(hours: 2, minutes: 5)),
              },
              {
                'type': 'TOKENS_LIMIT',
                'unit': 6,
                'percentage': 30,
                'usage': 5000000,
                'currentValue': 1500000,
                'nextResetTime': _msIn(const Duration(days: 3)),
              },
              {
                'type': 'TIME_LIMIT',
                'unit': 5,
                'number': 1,
                'percentage': 10,
                'usage': 1000,
                'currentValue': 100,
                'nextResetTime': _msIn(const Duration(days: 20)),
              },
            ],
          },
          'mcpQuota': {
            'aggregate': {
              'percentage': 5,
              'usage': 100,
              'currentValue': 5,
              'nextResetTime': _msIn(const Duration(hours: 9)),
            },
          },
        };
      case 'getCodingPlanUsageSnapshot':
        return {
          'activity': {'summary': <String, dynamic>{}},
        };
      case 'getSnapshot':
        return {
          'codingPlanBoosterPack': {'bigmodel': creditsRollout},
        };
      case 'getCodingPlanCredits':
        creditCalls.add(
          (args.first as Map).cast<String, dynamic>(),
        );
        return credits;
      default:
        return <String, dynamic>{};
    }
  }
}

class _LabelsBridge implements BridgeSession {
  _LabelsBridge({
    Map<String, dynamic>? snapshot,
    Map<String, Map<String, dynamic>?>? byProvider,
  }) : channel = _LabelsChannel(snapshot: snapshot, byProvider: byProvider);

  final _LabelsChannel channel;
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
  String? get workspaceKey => 'ws-labels';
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

class _LabelsApp extends AppState {
  _LabelsApp({this.snapshot, this.byProvider});

  final Map<String, dynamic>? snapshot;
  final Map<String, Map<String, dynamic>?>? byProvider;
  late final _LabelsBridge _bridge = _LabelsBridge(
    snapshot: snapshot,
    byProvider: byProvider,
  );
  @override
  BridgeSession? get bridge => _bridge;
}

/// 某张额度卡（按标签找到最近的卡片容器）里是否写着这个值。
/// 同一串文字可能在页面别处也出现（英文 Weekly 也是粒度档名），所以逐个
/// 标签看它所在的那张卡。
bool _cardShows(WidgetTester tester, String label, String value) {
  for (final element in find.text(label).evaluate()) {
    final card = find
        .ancestor(of: find.byWidget(element.widget), matching: find.byType(Container))
        .first;
    final texts = tester
        .widgetList<Text>(find.descendant(of: card, matching: find.byType(Text)))
        .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '');
    if (texts.contains(value)) return true;
  }
  return false;
}

/// 档位 chip 的选中态（成功视图 key=plan-kind-*，错误视图 key=plan-kind-error-*）。
ChoiceChip _chip(WidgetTester tester, String key) =>
    tester.widget<ChoiceChip>(find.byKey(ValueKey(key)));


/// 加油包旅程宿主：与 [pumpUsagePage] 同夹具，返回频道桩以核对载荷。
Future<_LabelsChannel> _pumpCreditsPage(
  WidgetTester tester, {
  required Map<String, dynamic>? credits,
  bool rollout = true,
  String? locale,
}) async {
  final app = _LabelsApp();
  final channel = app._bridge.channel;
  channel.credits = credits;
  channel.creditsRollout = rollout;
  app.uiPrefs.debugMarkLoadedForTest();
  await tester.binding.setSurfaceSize(const Size(412, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('companion/timezone'),
    (call) async => 'Asia/Shanghai',
  );
  addTearDown(() {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('companion/timezone'),
      null,
    );
  });
  if (locale != null) {
    L10n.setTestLocale(locale);
    addTearDown(L10n.resetForTest);
  }
  await tester.pumpWidget(
    AppStateScope(
      app: app,
      child: MaterialApp(theme: buildAppTheme(), home: const UsagePage()),
    ),
  );
  for (var i = 0; i < 22; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return channel;
}

void main() {
  Future<void> pumpUsagePage(
    WidgetTester tester, {
    String? locale,
    Map<String, dynamic>? snapshot,
    Map<String, Map<String, dynamic>?>? byProvider,
  }) async {
    // 图表节在 ListView 懒构建视口之下：调高测试表面让全部子项构建。
    await tester.binding.setSurfaceSize(const Size(412, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('companion/timezone'),
      (call) async => 'Asia/Shanghai',
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('companion/timezone'),
        null,
      );
    });
    if (locale != null) {
      L10n.setTestLocale(locale);
      addTearDown(L10n.resetForTest);
    }
    final app = _LabelsApp(snapshot: snapshot, byProvider: byProvider);
    app.uiPrefs.debugMarkLoadedForTest();
    await tester.pumpWidget(
      AppStateScope(
        app: app,
        child: MaterialApp(theme: buildAppTheme(), home: const UsagePage()),
      ),
    );
    for (var i = 0; i < 18; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('用量页剩余额度卡：四张卡用官方叫法，工具调用取每月那条', (tester) async {
    await pumpUsagePage(tester);
    for (final label in ['5 小时', '每周', '工具调用', 'ZCode MCP']) {
      expect(find.text(label), findsOneWidget, reason: '官方叫法：$label');
    }
    for (final old in ['5 小时窗口', '每周用量', '每月工具调用']) {
      expect(find.text(old), findsNothing, reason: '旧叫法不应再出现：$old');
    }
    expect(_cardShows(tester, '5 小时', '60.0%'), isTrue);
    expect(_cardShows(tester, '每周', '70.0%'), isTrue);
    expect(_cardShows(tester, '工具调用', '90.0%'), isTrue, reason: '每月那条：100-10');
    expect(_cardShows(tester, '工具调用', '20.0%'), isFalse, reason: '不是排在前面的每周工具档');
    expect(_cardShows(tester, 'ZCode MCP', '95.0%'), isTrue);
    // ZCode MCP 的进度色＝官方第 5 号图表色（与会话卡、速览三处一致；
    // 此前这里用第 4 号红，「剩余 95%」读起来像告警）。
    final series = tester.element(find.byType(UsagePage)).charts.series;
    final mcpCard = find
        .ancestor(of: find.text('ZCode MCP'), matching: find.byType(Container))
        .first;
    final mcpBar = tester.widget<LinearProgressIndicator>(
      find.descendant(of: mcpCard, matching: find.byType(LinearProgressIndicator)),
    );
    expect((mcpBar.valueColor as AlwaysStoppedAnimation<Color?>).value, series[4]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('用量页剩余额度卡：英文用官方英文名', (tester) async {
    await pumpUsagePage(tester, locale: 'en-US');
    expect(_cardShows(tester, '5 hours', '60.0%'), isTrue);
    expect(_cardShows(tester, 'Weekly', '70.0%'), isTrue);
    expect(_cardShows(tester, 'Tool calls', '90.0%'), isTrue);
    expect(_cardShows(tester, 'ZCode MCP', '95.0%'), isTrue);
    expect(find.text('5-hour window'), findsNothing);
    expect(find.text('Tool calls this month'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('用量页剩余额度卡：缺某档限额或 MCP 数据时不出空卡（有才显示）', (tester) async {
    await pumpUsagePage(
      tester,
      snapshot: {
        'authenticated': true,
        'quota': {
          'level': 'pro',
          'limits': [
            {'type': 'TIME_LIMIT', 'unit': 5, 'number': 1, 'percentage': 50},
          ],
        },
      },
    );
    final section = find
        .ancestor(of: find.text('剩余额度'), matching: find.byType(Column))
        .first;
    final labels = tester
        .widgetList<Text>(find.descendant(of: section, matching: find.byType(Text)))
        .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
        .toList();
    expect(labels, contains('工具调用'), reason: '有数据的那一档照常出卡');
    for (final absent in ['5 小时', '每周', 'ZCode MCP']) {
      expect(labels, isNot(contains(absent)), reason: '没有数据的那一档不占位：$absent');
    }
    expect(tester.takeException(), isNull);
  });

  // ── Start Plan 档逐桶「今日余额」（2026-12-07）──────────────
  testWidgets('用量页 Start Plan 档：逐桶今日余额，不再把 0..1 剩余比当已用反转', (tester) async {
    await pumpUsagePage(
      tester,
      snapshot: {
        'authenticated': true,
        'quota': {
          'level': 'Start',
          'limits': [
            {
              'type': 'START_PLAN_BUCKET',
              'label': 'GLM-5.4',
              'number': 1000,
              'remaining': 800,
              'percentage': 0.8,
            },
          ],
        },
        // 官方 Start Plan 快照：percentage 是 0..1 的**剩余**比例。
        'remaining': {
          'count': 800,
          'total': 1000,
          'isShow': true,
          'percentage': 0.8,
        },
      },
    );
    // seed 默认个人档：先切到 Start Plan 档（个人档的 remaining 兜底不动）。
    await tester.tap(find.byKey(const ValueKey('plan-kind-start-plan')));
    for (var i = 0; i < 18; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('今日余额'), findsOneWidget);
    expect(_cardShows(tester, 'GLM-5.4', '80.0%'), isTrue);
    // 进度=剩余比例，颜色与会话卡 Start Plan 余额条一致（success）。
    final bucketCard = find
        .ancestor(of: find.text('GLM-5.4'), matching: find.byType(Container))
        .first;
    final bucketBar = tester.widget<LinearProgressIndicator>(
      find.descendant(
        of: bucketCard,
        matching: find.byType(LinearProgressIndicator),
      ),
    );
    expect(bucketBar.value, closeTo(0.8, 0.001));
    expect(
      (bucketBar.valueColor as AlwaysStoppedAnimation<Color?>).value,
      tester.element(find.byType(UsagePage)).colors.success,
    );
    expect(find.text('剩余额度'), findsNothing, reason: 'Start Plan 不再走 remaining 兜底');
    expect(find.text('99.0%'), findsNothing, reason: '0.8 剩余比例此前被反转成 99%');
    expect(find.text('100.0%'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('用量页额度卡：百分比数字用前景色，进度条仍用档位色', (tester) async {
    // 浅色下四个图表色落在卡片底上只有 3.00–4.41:1（ZCode MCP 换成官方
    // 第 5 号橙后正好压在大字门槛上一线）。数字改用与会话卡同款
    // 的前景色，档位色留给进度条。
    await pumpUsagePage(tester);
    final pageContext = tester.element(find.byType(UsagePage));
    final foreground = pageContext.colors.foreground;
    final series = pageContext.charts.series;
    const cards = [
      ('5 小时', '60.0%', 0),
      ('每周', '70.0%', 1),
      ('工具调用', '90.0%', 2),
      ('ZCode MCP', '95.0%', 4),
    ];
    for (final (label, value, index) in cards) {
      final card = find
          .ancestor(of: find.text(label), matching: find.byType(Container))
          .first;
      final number = tester.widget<Text>(
        find.descendant(of: card, matching: find.text(value)),
      );
      expect(number.style?.color, foreground, reason: '「$label」的百分比数字');
      final bar = tester.widget<LinearProgressIndicator>(
        find.descendant(of: card, matching: find.byType(LinearProgressIndicator)),
      );
      expect(
        (bar.valueColor as AlwaysStoppedAnimation<Color?>).value,
        series[index],
        reason: '「$label」的进度条仍是档位色',
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('用量页 Start Plan 余额卡：百分比数字同样用前景色', (tester) async {
    await pumpUsagePage(
      tester,
      snapshot: {
        'authenticated': true,
        'quota': {
          'level': 'Start',
          'limits': [
            {
              'type': 'START_PLAN_BUCKET',
              'label': 'GLM-5.4',
              'number': 1000,
              'remaining': 800,
              'percentage': 0.8,
            },
          ],
        },
        'remaining': {
          'count': 800,
          'total': 1000,
          'isShow': true,
          'percentage': 0.8,
        },
      },
    );
    await tester.tap(find.byKey(const ValueKey('plan-kind-start-plan')));
    for (var i = 0; i < 18; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final pageContext = tester.element(find.byType(UsagePage));
    final card = find
        .ancestor(of: find.text('GLM-5.4'), matching: find.byType(Container))
        .first;
    final number = tester.widget<Text>(
      find.descendant(of: card, matching: find.text('80.0%')),
    );
    expect(number.style?.color, pageContext.colors.foreground);
    final bar = tester.widget<LinearProgressIndicator>(
      find.descendant(of: card, matching: find.byType(LinearProgressIndicator)),
    );
    expect(
      (bar.valueColor as AlwaysStoppedAnimation<Color?>).value,
      pageContext.colors.success,
    );
    expect(tester.takeException(), isNull);
  });

  // ── 团队套餐不可用原因（2026-12-07）────────────────────────
  // 注意：同一个 testWidgets 里二次 pumpWidget 会复用 UsagePage 的 State
  //（同类型同 key），不会重新走首载——两种原因各开一条用例。
  const teamIndividualSnapshot = {
    'authenticated': true,
    'quota': {
      'level': 'pro',
      'limits': [
        {'type': 'TOKENS_LIMIT', 'unit': 3, 'number': 5, 'percentage': 40},
      ],
    },
  };
  Future<void> expectTeamReason(
    WidgetTester tester,
    String reason,
    String message,
  ) async {
    Map<String, dynamic> teamSnapshot() => {
      'authenticated': true,
      'unavailableReason': 'no_plan',
      'teamPlanUnavailableReason': reason,
    };
    await pumpUsagePage(
      tester,
      byProvider: {
        'account:bigmodel-individual-coding-plan': teamIndividualSnapshot,
        'account:bigmodel-team-coding-plan': teamSnapshot(),
        'account:zai-team-coding-plan': teamSnapshot(),
      },
    );
    expect(_chip(tester, 'plan-kind-individual-coding-plan').selected, isTrue);
    // 手动点团队档（失败也不自动改档；家族照旧回退一次）。
    await tester.tap(find.byKey(const ValueKey('plan-kind-team-coding-plan')));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text(message), findsOneWidget, reason: 'reason=$reason');
    expect(find.text('暂无有效编程套餐。'), findsNothing);
    expect(tester.takeException(), isNull);
  }

  testWidgets('团队套餐不可用原因：过期（teamPlanUnavailableReason=expired）', (tester) async {
    await expectTeamReason(
      tester,
      'expired',
      '团队套餐已过期，请联系团队管理员。',
    );
  });

  testWidgets('团队套餐不可用原因：未分配（teamPlanUnavailableReason=unassigned）', (
    tester,
  ) async {
    await expectTeamReason(
      tester,
      'unassigned',
      '团队套餐未分配，请联系团队管理员。',
    );
  });

  // ── 百分比口径（2026-12-07）────────────────────────────────
  testWidgets('用量页额度卡：百分比一律一位小数、缺 percentage 显示 --', (tester) async {
    await pumpUsagePage(
      tester,
      snapshot: {
        'authenticated': true,
        'quota': {
          'level': 'pro',
          'limits': [
            {'type': 'TOKENS_LIMIT', 'unit': 3, 'number': 5, 'percentage': 90.4},
            {'type': 'TOKENS_LIMIT', 'unit': 6},
          ],
        },
      },
    );
    expect(_cardShows(tester, '5 小时', '9.6%'), isTrue);
    expect(_cardShows(tester, '每周', '--'), isTrue, reason: 'percentage 缺失不得画成 0.0%');
    expect(_cardShows(tester, '每周', '0.0%'), isFalse);
    // 缺值进度条取 0（不因 null 抛错）。
    final weeklyCard = find
        .ancestor(of: find.text('每周'), matching: find.byType(Container))
        .first;
    final weeklyBar = tester.widget<LinearProgressIndicator>(
      find.descendant(
        of: weeklyCard,
        matching: find.byType(LinearProgressIndicator),
      ),
    );
    expect(weeklyBar.value, 0);
    expect(tester.takeException(), isNull);
  });

  // 真字体采集：用量页滚到「剩余额度」四卡（游览管线是方块字，且这一段在
  // 游览首屏视口之下，从未被截到）。字体不可得时只跑逻辑。
  group('真字体采集：用量页剩余额度卡', () {
    var fontsLoaded = false;
    setUpAll(() async {
      await loadRealFonts();
      // setUpAll 之后再取——main() 体先于 setUpAll 执行，早取恒假。
      fontsLoaded = realFontsLoaded;
    });

    for (final spec in [
      (tag: 'light', brightness: Brightness.light, locale: null),
      (tag: 'dark', brightness: Brightness.dark, locale: null),
      (tag: 'en-light', brightness: Brightness.light, locale: 'en-US'),
    ]) {
      testWidgets('采集·用量页剩余额度卡（${spec.tag}）', (tester) async {
        tester.view.physicalSize = const Size(375, 806);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('companion/timezone'),
          (call) async => 'Asia/Shanghai',
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            const MethodChannel('companion/timezone'),
            null,
          );
        });
        final locale = spec.locale;
        if (locale != null) {
          L10n.setTestLocale(locale);
          addTearDown(L10n.resetForTest);
        }
        final app = _LabelsApp();
        app.uiPrefs.debugMarkLoadedForTest();
        await tester.pumpWidget(
          RepaintBoundary(
            key: realFontShotKey,
            child: AppStateScope(
              app: app,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: reviewTheme(spec.brightness),
                home: const UsagePage(),
              ),
            ),
          ),
        );
        for (var i = 0; i < 18; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        final listScroll = find
            .descendant(
              of: find.byType(RefreshIndicator),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(
          find.text('ZCode MCP'),
          240,
          scrollable: listScroll,
        );
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.text('ZCode MCP'), findsOneWidget);
        final toolLabel = locale == null ? '工具调用' : 'Tool calls';
        expect(_cardShows(tester, toolLabel, '90.0%'), isTrue);
        expect(tester.takeException(), isNull);
        if (!fontsLoaded) return;
        await snapWithRealFonts(tester, 'usagequota-${spec.tag}');
      });
    }
  });


  group('加油包（桌面 4.2.0）', () {
    testWidgets('个人套餐：显示剩余百分比、包数、到期到分钟与电脑端购买提示', (
      tester,
    ) async {
      final channel = await _pumpCreditsPage(
        tester,
        credits: const {
          'balance': {
            'remainingPercent': 37.25,
            'packageCount': 2,
            'nearestExpireTime': '2026-12-31T12:30:00+08:00',
          },
        },
      );
      expect(find.byKey(const ValueKey('usage-credits-card')), findsOneWidget);
      expect(find.text('加油包'), findsOneWidget);
      expect(find.text('剩余 37.3% · 2 包'), findsOneWidget);
      expect(
        find.text(
          '最近到期 ${localIsoMinuteText('2026-12-31T12:30:00+08:00')}',
        ),
        findsOneWidget,
      );
      expect(find.text('购买加油包请到电脑端 ZCode'), findsOneWidget);
      expect(channel.creditCalls, hasLength(1));
      expect(
        channel.creditCalls.single['preferredProviderId'],
        'account:bigmodel-individual-coding-plan',
      );
      expect(channel.creditCalls.single['accountAccess'], isA<Map>());
    });

    testWidgets('灰度关或无包：不出现加油包卡；灰度关不发 credits RPC', (
      tester,
    ) async {
      final channel = await _pumpCreditsPage(
        tester,
        credits: const {
          'balance': {'remainingPercent': 35, 'packageCount': 1},
        },
        rollout: false,
      );
      expect(find.byKey(const ValueKey('usage-credits-card')), findsNothing);
      expect(channel.creditCalls, isEmpty);
    });

    testWidgets('英文：加油包卡文案全部翻译', (tester) async {
      await _pumpCreditsPage(
        tester,
        locale: 'en-US',
        credits: const {
          'balance': {
            'remainingPercent': 37.25,
            'packageCount': 2,
            'nearestExpireTime': '2026-12-31T12:30:00+08:00',
          },
        },
      );
      expect(find.text('Credits packs'), findsOneWidget);
      expect(find.text('37.3% left · 2 packs'), findsOneWidget);
      expect(
        find.text(
          'Earliest expiry: ${localIsoMinuteText('2026-12-31T12:30:00+08:00')}',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Buy credits packs in ZCode on your computer'),
        findsOneWidget,
      );
      expect(find.textContaining('加油包'), findsNothing);
    });
  });
}
