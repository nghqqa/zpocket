// 当前模型套餐用量：取数口径与卡片呈现。
//
// 用户报障「当前使用的模型套餐用量显示经常不全或错误」。对照官方桌面源码
// （useUsageEntitlement / V4ComposerToolbar / CodingPlanContextUsage /
// StartPlanContextBalance）逐项核出的口径偏差，这里逐条钉住：
// - 档位只认 Start Plan 与个人版，团队版被当成个人版去查；
// - 家族（Z.AI / BigModel）不看当前会话、扫全部会话取第一个命中；
// - 卡片只画 5 小时档，漏了每周档；工具调用没限定「每月」；
// - Start Plan 会话整段额度从不出现；
// - 拿不到额度时整段静默消失，不说原因。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/official_account_quota.dart';
import 'package:zpocket/core/plan_scope.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/core/usage_format.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/ui/conversation_composer_meta.dart';
import 'package:zpocket/ui/conversation_page.dart'
    show inferEntFamily, inferEntPlanKind;

Widget _host(Widget body) => AppStateScope(
  app: AppState(),
  child: MaterialApp(
    theme: buildAppTheme(),
    home: Scaffold(body: SingleChildScrollView(child: body)),
  ),
);

/// 官方 4.x Start Plan 快照形状（bigmodelUsageQuotaProvider.ts
/// normalizeZaiStartPlanBalanceLimits + buildZaiStartPlanQuota）。
Map<String, dynamic> _startSnapshot() => {
  'provider': {
    'id': 'account:bigmodel-start-plan',
    'name': 'BigModel - Start Plan',
  },
  'quota': {
    'level': 'Start',
    'limits': [
      {
        'type': 'ent-a',
        'bucketId': 'bucket-a',
        'unit': 1000,
        'number': 1000,
        'usage': 600,
        'currentValue': 600,
        'remaining': 400,
        'percentage': 0.4,
        'nextResetTime': DateTime.now()
            .add(const Duration(hours: 5))
            .millisecondsSinceEpoch,
        'usageDetails': [
          {'modelCode': 'glm-5.4', 'displayName': 'GLM-5.4', 'usage': 600},
        ],
      },
      {
        'type': 'ent-b',
        'bucketId': 'bucket-b',
        'number': 500,
        'usage': 400,
        'currentValue': 400,
        'remaining': 100,
        'percentage': 0.2,
        'usageDetails': [
          {'modelCode': 'glm-5.3', 'displayName': 'GLM-5.3', 'usage': 400},
        ],
      },
    ],
  },
  'remaining': {'count': 500, 'isShow': true, 'percentage': 1 / 3},
};

/// Coding Plan 四档（含一条每周工具档作干扰项）。
Map<String, dynamic> _codingSnapshot() => {
  'provider': {
    'id': 'account:bigmodel-individual-coding-plan',
    'name': 'BigModel - Coding Plan',
  },
  'quota': {
    'level': 'Pro',
    'limits': [
      {'type': 'TIME_LIMIT', 'unit': 6, 'number': 1, 'percentage': 90},
      {
        'type': 'TOKENS_LIMIT',
        'unit': 3,
        'number': 5,
        'percentage': 58,
        'nextResetTime': DateTime.now()
            .add(const Duration(hours: 2))
            .millisecondsSinceEpoch,
      },
      {'type': 'TOKENS_LIMIT', 'unit': 6, 'percentage': 30},
      {'type': 'TIME_LIMIT', 'unit': 5, 'number': 1, 'percentage': 20},
    ],
  },
};

void main() {
  tearDown(L10n.resetForTest);

  group('套餐档位：按 provider id 认（官方六个内置账号 provider）', () {
    test('六个官方 id 逐一认对', () {
      for (final family in ['zai', 'bigmodel']) {
        for (final kind in [
          'individual-coding-plan',
          'team-coding-plan',
          'start-plan',
        ]) {
          expect(planKindOfProvider('account:$family-$kind'), kind);
          expect(planFamilyOfProvider('account:$family-$kind'), family);
        }
      }
    });

    test('团队版不再被当成个人版', () {
      expect(
        inferEntPlanKind(currentProvider: 'account:bigmodel-team-coding-plan'),
        'team-coding-plan',
      );
      expect(
        inferEntPlanKind(currentProvider: 'account:zai-team-coding-plan'),
        'team-coding-plan',
      );
      expect(
        inferEntPlanKind(
          currentProvider: '',
          draftProvider: 'account:bigmodel-team-coding-plan',
        ),
        'team-coding-plan',
      );
    });

    test('闲时/高速卡与自定义 API provider 没有独立档位；兜底不变', () {
      expect(planKindOfProvider('account:bigmodel-offpeak-idle-plan'), isNull);
      expect(planKindOfProvider('account:bigmodel-highspeed-card'), isNull);
      expect(planKindOfProvider('openrouter/xyz'), isNull);
      expect(planFamilyOfProvider('openrouter/xyz'), isNull);
      // 闲时是母套餐的派生入口：仍按母套餐（个人版）查，行为不变。
      expect(
        inferEntPlanKind(currentProvider: 'account:bigmodel-offpeak-idle-plan'),
        'individual-coding-plan',
      );
    });

    test('已有会话里挂起选了别的套餐的模型：立刻按挂起的套餐查', () {
      expect(
        inferEntPlanKind(
          currentProvider: 'account:bigmodel-individual-coding-plan',
          draftProvider: 'account:bigmodel-start-plan',
        ),
        'start-plan',
      );
    });
  });

  group('账号家族：与档位同一条优先级链（挂起选择 → 当前会话 → 其余会话）', () {
    test('当前会话定家族：另有 Z.AI 会话排在前面也不串', () {
      expect(
        inferEntFamily(
          currentProvider: 'account:bigmodel-individual-coding-plan',
          allProviders: ['account:zai-individual-coding-plan'],
        ),
        'bigmodel',
      );
      expect(
        inferEntFamily(
          currentProvider: 'account:zai-start-plan',
          allProviders: ['account:bigmodel-start-plan'],
        ),
        'zai',
      );
    });

    test('挂起的模型选择优先，其次当前会话，再扫其余会话，默认 bigmodel', () {
      expect(
        inferEntFamily(
          currentProvider: '',
          draftProvider: 'account:zai-start-plan',
        ),
        'zai',
      );
      expect(
        inferEntFamily(allProviders: ['account:zai-individual-coding-plan']),
        'zai',
      );
      expect(inferEntFamily(), 'bigmodel');
    });
  });

  group('额度行口径', () {
    test('工具调用取每月那条（TIME_LIMIT unit=5 number=1）；只有一条且不带 unit 的旧形态才兜底', () {
      const monthlyTool = {
        'type': 'TIME_LIMIT',
        'unit': 5,
        'number': 1,
        'percentage': 20,
      };
      // 官方契约里工具类只有每月一种；带别的 unit 的 TIME_LIMIT 不是它。
      const otherTool = {
        'type': 'TIME_LIMIT',
        'unit': 6,
        'number': 1,
        'percentage': 90,
      };
      // 旧形态（官方端到端夹具的形状）：一条 TIME_LIMIT，不带 unit/number。
      const legacyTool = {'type': 'TIME_LIMIT', 'remaining': 5, 'percentage': 10};
      expect(monthlyToolQuotaLimit([otherTool, monthlyTool]), monthlyTool);
      expect(monthlyToolQuotaLimit([legacyTool]), legacyTool);
      expect(monthlyToolQuotaLimit([otherTool]), isNull, reason: '带 unit 6 的不是每月那条');
      expect(
        monthlyToolQuotaLimit([otherTool, legacyTool]),
        isNull,
        reason: '多条都对不上＝歧义，不显示（官方：不得用下标兜底）',
      );
      expect(monthlyToolQuotaLimit(null), isNull);
    });

    test('剩余百分比：缺失为 null（显示 --）；一律保留一位小数', () {
      expect(quotaRemainingOrNull({'percentage': 40}), 60);
      expect(quotaRemainingOrNull({'percentage': '40'}), 60, reason: '字符串形态按数字解析');
      expect(quotaRemainingOrNull({'remaining': 5}), isNull);
      expect(quotaRemainingOrNull({'percentage': double.nan}), isNull);
      // 用量卡的百分比都显示一位小数（此前
      // 照官方「≥10 取整、<10 留一位小数」，同一张卡里有的带小数有的不带）。
      expect(formatQuotaPercent(42), '42.0');
      expect(formatQuotaPercent(35.17), '35.2');
      expect(formatQuotaPercent(100), '100.0');
      expect(formatQuotaPercent(9.6), '9.6', reason: '取整会读成 10');
      expect(formatQuotaPercent(9.96), '10.0');
      expect(formatQuotaPercent(9), '9.0');
      expect(formatQuotaPercent(0.4), '0.4', reason: '取整会读成 0＝已用尽');
      expect(formatQuotaPercent(0), '0.0');
      expect(formatQuotaPercent(120), '100.0', reason: '越界钳到 100');
      expect(formatQuotaPercent(null), '--');
    });

    test('其余会话兜底：家族与档位出自同一个 provider', () {
      const others = [
        'account:zai-individual-coding-plan',
        'account:bigmodel-start-plan',
      ];
      expect(inferPlanKind(currentProvider: 'custom-api', allProviders: others), 'start-plan');
      expect(
        inferPlanFamily(currentProvider: 'custom-api', allProviders: others),
        'bigmodel',
        reason: '档位取自 bigmodel 的 Start Plan，家族不能是另一场的 zai',
      );
    });

    test('Start Plan 余额桶：标签列出桶里全部模型名，空桶不画（官方口径）', () {
      Map<String, dynamic> bucket(String type, List<Map<String, dynamic>> details,
              {int total = 1000, int remaining = 400}) => {
            'type': type,
            'unit': total,
            'number': total,
            'usage': total - remaining,
            'currentValue': total - remaining,
            'remaining': remaining,
            'percentage': remaining / total,
            'usageDetails': details,
          };
      final windows = extractStartPlanWindows({
        'quota': {
          'level': 'Start',
          'limits': [
            bucket('ent-a', [
              {'modelCode': 'glm-5.4', 'displayName': 'GLM-5.4', 'usage': 0},
              {'modelCode': 'model:glm-5-turbo', 'usage': 0},
              {'modelCode': 'web-reader', 'usage': 0},
              {'modelCode': 'glm-5.4', 'displayName': 'glm-5.4', 'usage': 0},
            ]),
            bucket('ent-empty', [], total: 0, remaining: 0),
          ],
        },
      });
      expect(windows.map((w) => w.label), ['GLM-5.4 / GLM-5Turbo / Web Reader'],
          reason: '全部模型名依次列出、同名去重；总量与剩余都是 0 的空桶不画');
      expect(windows.single.remainingPercent, closeTo(40, 0.01));
      expect(
        extractStartPlanWindows({
          'quota': {
            'level': 'Start',
            'limits': [bucket('ent-b', [], total: 500, remaining: 100)],
          },
        }).single.label,
        'ent-b',
        reason: '一个模型名都没有时用桶的 type',
      );
    });

    test('拿不到额度时按官方四档给原因', () {
      expect(planQuotaUnavailableHint('not_configured'), '未找到已连接的编程套餐账号。');
      expect(planQuotaUnavailableHint(' not_authenticated '), '登录后查看剩余额度。');
      expect(planQuotaUnavailableHint('no_plan'), '暂无有效编程套餐');
      expect(planQuotaUnavailableHint('unavailable'), '暂无可展示的权益数据。');
      expect(planQuotaUnavailableHint(''), '暂无可展示的权益数据。');
    });
  });

  group('用量详情卡', () {
    testWidgets('Coding Plan：5 小时之外补上每周档；工具调用取每月那条', (tester) async {
      await tester.pumpWidget(
        _host(
          ContextDetailsCard(
            state: ConversationState(),
            entitlement: _codingSnapshot(),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('剩余额度'), findsOneWidget);
      // 叫法与官方悬停卡一致（2026-12-06 用户拍板三处统一）。带重置时间的行
      // 时间跟在名称后面；不带时间的行只有名称。
      final fiveHourLabel = find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText().startsWith('5 小时'),
      );
      expect(fiveHourLabel, findsOneWidget);
      expect(
        tester.widget<RichText>(fiveHourLabel).text.toPlainText(),
        matches(RegExp(r'^5 小时 · (\d\d:\d\d|\d\d-\d\d \d\d:\d\d)$')),
        reason: '当日只给时分、非当日给日期＋时分',
      );
      expect(find.text('每周'), findsOneWidget, reason: '夹具里每周档没有重置时间');
      expect(find.text('工具调用'), findsOneWidget);
      for (final old in ['5小时额度', '每周额度']) {
        expect(find.text(old), findsNothing, reason: '旧叫法不应再出现：$old');
      }
      expect(find.text('42.0%'), findsOneWidget, reason: '5 小时：100-58');
      expect(find.text('70.0%'), findsOneWidget, reason: '每周：100-30');
      expect(find.text('80.0%'), findsOneWidget, reason: '工具调用取每月档：100-20');
      expect(find.text('10.0%'), findsNothing, reason: '每周工具档不再被当成每月的');

      // 百分比四行右缘成一条直线——带不带重置时间都一样（2026-12-06 用户
      // 拍板：重置时间挪到名称旁；此前时间跟在数值后，数值右缘参差）。
      final rights = <double>{
        for (final t in ['42.0%', '70.0%', '80.0%']) tester.getRect(find.text(t)).right,
      };
      expect(rights, hasLength(1), reason: '百分比右缘对齐：$rights');

      // 数值用前景色；重置时间小一号次级色（官方悬停卡口径）。此前数值染成
      // 分类色：浅色橙 ≈3.0:1、紫 ≈3.3:1，深色紫 ≈3.0:1，不达正文门槛。
      final colors = tester.element(find.byType(ContextDetailsCard)).colors;
      TextStyle leafStyle(RichText rich) {
        var span = rich.text as TextSpan;
        var style = span.style;
        while (span.children?.length == 1) {
          span = span.children!.single as TextSpan;
          style = style?.merge(span.style) ?? span.style;
        }
        return style ?? const TextStyle();
      }

      final valueRich = tester.widget<RichText>(
        find.descendant(of: find.text('42.0%'), matching: find.byType(RichText)),
      );
      expect(leafStyle(valueRich).color, colors.foreground);
      expect(leafStyle(valueRich).fontWeight, FontWeight.w600);
      // 下钻到「名称｜重置时间」那一层（样式可能包一层只带样式的 span）。
      var rowSpan = tester.widget<RichText>(fiveHourLabel).text as TextSpan;
      while (rowSpan.children!.length == 1) {
        rowSpan = rowSpan.children!.single as TextSpan;
      }
      final parts = rowSpan.children!.cast<TextSpan>().toList();
      expect(parts, hasLength(2));
      expect(parts.first.text, '5 小时');
      expect(parts.last.text, startsWith(' · '), reason: '重置时间跟在名称后');
      expect(parts.last.style!.fontSize, AppType.uiXs);
      expect(parts.last.style!.fontWeight, FontWeight.w400);
      expect(parts.last.style!.color, colors.foregroundSubtle);
      // 分类色只留在进度条上（5 小时／每周／工具三条，3px 高），按序对官方配色。
      final cardContext = tester.element(find.byType(ContextDetailsCard));
      final series = cardContext.charts.series;
      final barColors = [
        for (final w in tester.widgetList<LinearProgressIndicator>(
          find.descendant(
            of: find.byType(ContextDetailsCard),
            matching: find.byType(LinearProgressIndicator),
          ),
        ))
          if (w.minHeight == 3)
            (w.valueColor as AlwaysStoppedAnimation<Color?>).value,
      ];
      expect(barColors, [series[0], series[1], series[2]]);
      expect(barColors, isNot(contains(colors.foreground)));
    });

    testWidgets('重置时间：当日只给时分，非当日给日期＋时分（显示到几点几分）', (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day, 23, 59);
      final otherDay = DateTime(now.year, now.month, now.day, 9, 5)
          .add(const Duration(days: 3));
      String two(int v) => v.toString().padLeft(2, '0');
      await tester.pumpWidget(
        _host(
          ContextDetailsCard(
            state: ConversationState(),
            planKind: 'individual-coding-plan',
            entitlement: {
              'quota': {
                'limits': [
                  {
                    'type': 'TOKENS_LIMIT',
                    'unit': 3,
                    'number': 5,
                    'percentage': 58,
                    'nextResetTime': today.millisecondsSinceEpoch,
                  },
                  {
                    'type': 'TOKENS_LIMIT',
                    'unit': 6,
                    'percentage': 30,
                    'nextResetTime': otherDay.millisecondsSinceEpoch,
                  },
                ],
              },
            },
          ),
        ),
      );
      await tester.pump();

      String labelText(String prefix) => tester
          .widget<RichText>(
            find.byWidgetPredicate(
              (w) =>
                  w is RichText && w.text.toPlainText().startsWith(prefix),
            ),
          )
          .text
          .toPlainText();
      expect(labelText('5 小时'), '5 小时 · ${two(today.hour)}:${two(today.minute)}');
      expect(
        labelText('每周'),
        '每周 · ${two(otherDay.month)}-${two(otherDay.day)} '
            '${two(otherDay.hour)}:${two(otherDay.minute)}',
        reason: '重置时间显示到几点几分',
      );
    });

    testWidgets('ZCode MCP 进度条用官方第 5 号图表色（与用量页、速览三处一致）', (tester) async {
      await tester.pumpWidget(
        _host(
          ContextDetailsCard(
            state: ConversationState(),
            entitlement: {
              'quota': {
                'limits': [
                  {'type': 'TOKENS_LIMIT', 'unit': 3, 'number': 5, 'percentage': 40},
                ],
              },
              'mcpQuota': {
                'aggregate': {'percentage': 5},
              },
            },
          ),
        ),
      );
      await tester.pump();

      expect(find.text('ZCode MCP'), findsOneWidget);
      expect(find.text('95.0%'), findsOneWidget);
      final series = tester.element(find.byType(ContextDetailsCard)).charts.series;
      final bars = [
        for (final w in tester.widgetList<LinearProgressIndicator>(
          find.descendant(
            of: find.byType(ContextDetailsCard),
            matching: find.byType(LinearProgressIndicator),
          ),
        ))
          if (w.minHeight == 3) (w.valueColor as AlwaysStoppedAnimation<Color?>).value,
      ];
      expect(bars, [series[0], series[4]]);
    });

    testWidgets('剩余不足一成留一位小数；拿不到 percentage 的档显示 --（官方口径）', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          ContextDetailsCard(
            state: ConversationState(),
            entitlement: {
              'quota': {
                'limits': [
                  // 已用 90.4% → 剩余 9.6%：一律取整会读成「10%」。
                  {'type': 'TOKENS_LIMIT', 'unit': 3, 'number': 5, 'percentage': 90.4},
                  // 缺 percentage：此前显示「0%」，读起来像已用尽。
                  {'type': 'TOKENS_LIMIT', 'unit': 6},
                ],
              },
            },
          ),
        ),
      );
      expect(find.text('9.6%'), findsOneWidget);
      expect(find.text('10.0%'), findsNothing);
      expect(find.text('--'), findsOneWidget, reason: '拿不到数值的档按官方显示 --');
      expect(tester.takeException(), isNull);
    });

    testWidgets('团队版按同一套四档画（Z.AI 团队的 CREDIT_LIMIT 等价 TOKENS_LIMIT）', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          ContextDetailsCard(
            state: ConversationState(),
            planKind: 'team-coding-plan',
            entitlement: {
              'quota': {
                'limits': [
                  {
                    'type': 'CREDIT_LIMIT',
                    'unit': 3,
                    'number': 5,
                    'percentage': 10,
                  },
                ],
              },
            },
          ),
        ),
      );
      await tester.pump();

      expect(find.text('剩余额度'), findsOneWidget);
      expect(find.text('5 小时'), findsOneWidget);
      expect(find.text('90.0%'), findsOneWidget);
    });

    testWidgets('Start Plan：按模型分组的余额桶逐条显示（此前整段额度不出现）', (tester) async {
      await tester.pumpWidget(
        _host(
          ContextDetailsCard(
            state: ConversationState(),
            planKind: 'start-plan',
            entitlement: _startSnapshot(),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('今日余额'), findsOneWidget);
      // 模型名后面跟着该桶的重置时间（名称旁，小一号次级色）。
      expect(find.textContaining('GLM-5.4'), findsOneWidget);
      expect(find.textContaining('GLM-5.3'), findsOneWidget);
      expect(find.text('40.0%'), findsOneWidget);
      expect(find.text('20.0%'), findsOneWidget);
      expect(find.text('5 小时'), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is RichText &&
              RegExp(r'^GLM-5\.4 · (\d\d:\d\d|\d\d-\d\d \d\d:\d\d)$')
                  .hasMatch(w.text.toPlainText()),
        ),
        findsOneWidget,
        reason: 'Start Plan 余额桶的重置时间同样跟在模型名后面',
      );
    });

    testWidgets('拿不到额度时说原因；自定义 API provider 不出声；拉取失败另说一句', (tester) async {
      Future<void> show(
        String? kind,
        Map<String, dynamic>? entitlement, {
        bool failed = false,
      }) async {
        await tester.pumpWidget(
          _host(
            ContextDetailsCard(
              state: ConversationState(),
              planKind: kind,
              entitlement: entitlement,
              entitlementFailed: failed,
            ),
          ),
        );
        await tester.pump();
      }

      // 每一档原因上方都保留「剩余额度」小标题——只剩一行灰字像卡片脚注。
      await show('individual-coding-plan', {'unavailableReason': 'no_plan'});
      expect(find.text('暂无有效编程套餐'), findsOneWidget);
      expect(find.text('剩余额度'), findsOneWidget);
      await show('individual-coding-plan', {
        'unavailableReason': 'not_authenticated',
      });
      expect(find.text('登录后查看剩余额度。'), findsOneWidget);
      expect(find.text('剩余额度'), findsOneWidget);
      await show('team-coding-plan', {'unavailableReason': 'not_configured'});
      expect(find.text('未找到已连接的编程套餐账号。'), findsOneWidget);
      expect(find.text('剩余额度'), findsOneWidget);
      await show('start-plan', {'unavailableReason': 'unavailable'});
      expect(find.text('暂无可展示的权益数据。'), findsOneWidget);
      expect(find.text('今日余额'), findsOneWidget, reason: 'Start Plan 的标题同样保留');
      await show('individual-coding-plan', null, failed: true);
      expect(find.text('额度获取失败，稍后自动重试'), findsOneWidget);
      expect(find.text('剩余额度'), findsOneWidget);

      // 自定义 API provider：没有「套餐额度」可言，不出声。
      await show(null, {'unavailableReason': 'no_plan'});
      expect(
        find.byKey(const ValueKey('quota-unavailable-hint')),
        findsNothing,
      );
      expect(find.text('暂无有效编程套餐'), findsNothing);
    });

    testWidgets('英文：新增文案全部命中词表', (tester) async {
      L10n.setTestLocale('en-US');
      L10n.collectMissing = true;
      addTearDown(() => L10n.collectMissing = false);
      await tester.pumpWidget(
        _host(
          Column(
            children: [
              ContextDetailsCard(
                state: ConversationState(),
                entitlement: _codingSnapshot(),
              ),
              ContextDetailsCard(
                state: ConversationState(),
                planKind: 'start-plan',
                entitlement: _startSnapshot(),
              ),
              ContextDetailsCard(
                state: ConversationState(),
                planKind: 'individual-coding-plan',
                entitlementFailed: true,
              ),
              ContextDetailsCard(
                state: ConversationState(),
                planKind: 'individual-coding-plan',
                entitlement: const {'unavailableReason': 'no_plan'},
              ),
            ],
          ),
        ),
      );
      await tester.pump();

      // 额度名用官方英文（5 hours / Weekly / Tool calls / ZCode MCP）。
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is RichText &&
              RegExp(r'^5 hours · (\d\d:\d\d|\d\d-\d\d \d\d:\d\d)$')
                  .hasMatch(w.text.toPlainText()),
        ),
        findsOneWidget,
      );
      expect(find.text('Weekly'), findsOneWidget);
      expect(find.text('Weekly quota'), findsNothing);
      expect(find.text('5-hour quota'), findsNothing);
      expect(find.text("Today's balance"), findsOneWidget);
      expect(
        find.text('Could not load plan usage. Retrying automatically later.'),
        findsOneWidget,
      );
      expect(find.text('No active Coding Plan'), findsOneWidget);
      expect(L10n.missingTranslations, isEmpty);
    });
  });
}
