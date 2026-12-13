// 设计守卫测试（渲染层，2026-10-20 首版报告模式；同日批次修复后转正为
// 断言闸门）
//
// 机制来源：impeccable 的"确定性检测+改动即触发"思路（refs-scan.md §G）。
// 在折叠态 375×806 + 字号放大 1.3 倍下真实构建守卫范围内的页面/组件，
// 用代码遍历断言两类规则：可点元素命中区域 ≥48dp、布局溢出。
//
// 断言闸门纪律（design-audit-2026-10-20.md §六/§七）：
// - 批次 0 修订了测量口径（真实命中区，跳过框架垫层内部件）并清洗了
//   假阳性基线后，本文件从"只报告"转为"发现即失败"。
// - 合法小目标的豁免走 _touchExemptions（场景 → 理由），新增豁免须在
//   audit 文档留痕，禁止通过注释断言来临时放行。
// - 发现明细仍写 供排障。
//
// 范围说明：会话页依赖连接栈（ConversationState）无法在测试环境独立
// 搭建——本轮守卫范围=设置页族/用量页/任务中心/归档页/台账页/自动化页/
// 子代理页 + 纯组件（MarkdownView/QuotaBanner/ComposerPanels）。会话页
// 族的渲染层守卫待组件可测性改造后补。

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/official_account_quota.dart';
import 'package:zpocket/state/account_store.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/marketing_controller.dart';
import 'package:zpocket/state/ui_prefs.dart';
import 'package:zpocket/state/welfare_center_controller.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/marketing_client.dart';
import 'package:zpocket/transport/project_tree.dart';
import 'package:zpocket/ui/archived_tasks_page.dart';
import 'package:zpocket/ui/automation_page.dart';
import 'package:zpocket/ui/composer_panels.dart';
import 'package:zpocket/ui/marketing_claim_card.dart';
import 'package:zpocket/ui/markdown_view.dart';
import 'package:zpocket/ui/notify_ledger_page.dart';
import 'package:zpocket/ui/quota_banner.dart';
import 'package:zpocket/ui/settings_conversation_page.dart';
import 'package:zpocket/ui/settings_notifications_page.dart';
import 'package:zpocket/ui/settings_accounts_page.dart';
import 'package:zpocket/ui/settings_page.dart';
import 'package:zpocket/ui/settings_welfare_page.dart';

import 'account_wiring_fixture.dart';

import 'package:zpocket/ui/settings_voice_page.dart';
import 'package:zpocket/ui/subagents_page.dart';
import 'package:zpocket/ui/task_center_page.dart';
import 'package:zpocket/ui/usage_page.dart';

const _minTouch = 48.0; // Material 触控下限（安卓）
const _textScale = 1.3; // 华为大字体常见档
const _compact = Size(375, 806); // 折叠屏折叠态外屏

/// 已裁决豁免（触控目标：label 关键字 → 理由）。新增须在
/// 留痕（2026-10-24 归档后豁免
/// 留痕仍落该文件），禁止注释断言临时放行。
/// - ModelSheet 行 40dp：用户 2026-10-26 真机验收两轮拍板紧凑布局
///   （参考同类 AI 应用→二轮再收紧）；40 低于 44 触控下限，豁免留痕
const Map<String, String> _touchExemptions = {
  '[触控<48.0] ModelSheet': '模型行 40dp 紧凑二档（用户 2026-10-26 两轮拍板）',
  '[触控<48.0] SubagentModelSheet':
      '子代理模型行 40dp（与 composer ModelSheet 同档同源豁免，1.0.9 验收）',
};

final _findings = <String>[];

void main() {
  tearDownAll(() {
    if (_findings.isEmpty) return;
    final f = File('../tools/logs/design-guard-findings.txt');
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(
      '# design_guard 发现明细（报告模式，${DateTime.now()}）\n'
      '${_findings.map((e) => '- $e').join('\n')}\n',
    );
    // ignore: avoid_print
    print('[design_guard] ${_findings.length} 条发现已写入 ${f.path}');
  });

  testWidgets('守卫·设置页', (tester) async {
    await _guard(tester, 'SettingsPage', const SettingsPage());

  // account-wiring-1：账号与电脑连线图（种子三账号四电脑；空态由
  // SettingsPage 场景同构覆盖不了——这里连账号块/电脑行/刷新钮的触控
  // 与 1.3 字号溢出一起扫）。
  await _guard(tester, 'SettingsAccountsPage', const SettingsAccountsPage(),
      appState: () async {
    final app = WiringApp();
    await app.seed(withOrphan: true);
    return app;
  });
  });

  testWidgets('守卫·设置-对话子页', (tester) async {
    await _guard(
      tester,
      'SettingsConversationPage',
      const SettingsConversationPage(),
    );
  });

  testWidgets('守卫·设置-通知子页', (tester) async {
    await _guard(
      tester,
      'SettingsNotificationsPage',
      const SettingsNotificationsPage(),
    );
  });

  testWidgets('守卫·设置-语音子页', (tester) async {
    await _guard(tester, 'SettingsVoicePage', const SettingsVoicePage());
  });

  testWidgets('守卫·设置-福利中心', (tester) async {
    await _guard(
      tester,
      'SettingsWelfarePage',
      const SettingsWelfarePage(),
      appState: _buildGuardWelfareApp,
    );
  });

  testWidgets('守卫·设置-福利中心（默认关闭态）', (tester) async {
    await _guard(
      tester,
      'SettingsWelfarePageDisabled',
      const SettingsWelfarePage(),
    );
  });

  testWidgets('守卫·用量页', (tester) async {
    await _guard(tester, 'UsagePage', const UsagePage());
  });

  testWidgets('守卫·任务中心', (tester) async {
    await _guard(tester, 'TaskCenterPage', const TaskCenterPage());
  });

  testWidgets('守卫·归档任务页', (tester) async {
    await _guard(tester, 'ArchivedTasksPage', const ArchivedTasksPage());
  });

  testWidgets('守卫·通知台账页', (tester) async {
    await _guard(tester, 'NotifyLedgerPage', const NotifyLedgerPage());
  });

  testWidgets('守卫·自动化页', (tester) async {
    await _guard(tester, 'AutomationPage', const AutomationPage());
  });

  testWidgets('守卫·子代理页', (tester) async {
    await _guard(tester, 'SubagentsPage', const SubagentsPage());
  });

  // 早前批次：首页领取卡（文字兜底形态——图片态属数据内容，
  // 触控/溢出守卫只看结构）。假控制器在 _GuardMarketingApp。
  testWidgets('守卫·领取卡', (tester) async {
    await _guardSheetLike(
      tester,
      'MarketingClaimCard',
      null,
      page: const Scaffold(body: Column(children: [MarketingClaimCard()])),
      app: _GuardMarketingApp(),
    );
  });

  testWidgets('守卫·MarkdownView（含宽表格/代码块/长段落）', (tester) async {
    await _guard(
      tester,
      'MarkdownView',
      const MarkdownView(data: _markdownSample),
    );
  });

  testWidgets('守卫·QuotaBanner（低额度态）', (tester) async {
    await _guard(
      tester,
      'QuotaBanner',
      QuotaBanner(
        state: const QuotaBannerState(
          exhausted: false,
          bucketId: 'guard',
          periodStart: 1,
          periodEnd: 2,
          ratio: 0.08,
        ),
        dismissedKeys: const {},
        onDismiss: () {},
      ),
    );
  });

  testWidgets('守卫·ComposerPanels（候选面板）', (tester) async {
    await _guard(
      tester,
      'ComposerPanels',
      ComposerPanels(
        slashCandidates: const [
          {'kind': 'command', 'name': 'read', 'description': '读取文件'},
          {'kind': 'command', 'name': 'remember', 'description': '记忆'},
        ],
        fileCandidates: const [],
        onPick: (_) {},
        onClose: null,
      ),
    );
  });

  testWidgets('守卫·模型弹层（竖向列表行，H14 扩面 2026-10-25）', (tester) async {
    await _guardSheetLike(tester, 'ModelSheet', (context) async {
      await showModelSheet(
        context,
        sessionId: null,
        state: ConversationState(),
      );
    }, app: _GuardCatalogApp());
  });

  testWidgets('守卫·子代理模型分组弹层（1.0.9 验收：触控/1.3 字号遍历）', (tester) async {
    await _guardSheetLike(tester, 'SubagentModelSheet', (context) async {
      await showSubagentModelSheet(
        context,
        catalog: const [
          {
            'value': 'zai-plan/glm-5.3',
            'name': 'GLM-5.3',
            'modelProviderId': 'account:individual-coding-plan-zai',
            'modelAccessMode': 'individual-coding-plan',
            'modelAccessAccountType': 'zai',
            'modelAccessType': 'zhipu-account',
            'modelSupportsImage': true, // 套餐 GLM-5.3：官方展示例外不标
          },
          {
            'value': 'bigmodel-api/glm-5.3',
            'name': 'GLM-5.3',
            'modelProviderId': 'bigmodel-api',
            'modelAccessType': 'api-key',
            'modelSupportsImage': true, // 行内「视觉」标签入守卫遍历
          },
        ],
        currentValue: null,
      );
    });
  });

  testWidgets('英文·SubagentModelSheet 无未翻译项', (tester) async {
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    addTearDown(L10n.resetForTest);
    await _guardSheetLike(tester, 'SubagentModelSheet', (context) async {
      await showSubagentModelSheet(
        context,
        catalog: const [
          {
            'value': 'p/m',
            'name': 'Model',
            'modelAccessType': 'api-key',
            'modelSupportsImage': true, // 「视觉」→ Vision 入缺译守卫
          },
        ],
        currentValue: null,
      );
    });
    _expectNoMissing('SubagentModelSheet');
  });

  testWidgets('守卫·任务中心（「任务」内联分支，H13/H14 扩面 2026-10-25）', (tester) async {
    await _guardSheetLike(
      tester,
      'TaskCenterUnclassified',
      null,
      page: const TaskCenterPage(),
      app: _GuardTasksApp(),
    );
  });

  for (final entry in <String, Widget>{
    'SettingsPage': const SettingsPage(),
    'SettingsConversationPage': const SettingsConversationPage(),
    'SettingsNotificationsPage': const SettingsNotificationsPage(),
    'SettingsVoicePage': const SettingsVoicePage(),
    'UsagePage': const UsagePage(),
    'TaskCenterPage': const TaskCenterPage(),
    'ArchivedTasksPage': const ArchivedTasksPage(),
    'NotifyLedgerPage': const NotifyLedgerPage(),
    'AutomationPage': const AutomationPage(),
    'SubagentsPage': const SubagentsPage(),
  }.entries) {
    testWidgets('英文·${entry.key} 无未翻译项', (tester) async {
      L10n.resetForTest();
      L10n.setTestLocale('en-US');
      L10n.collectMissing = true;
      await _guard(tester, entry.key, entry.value);
      _expectNoMissing(entry.key);
    });
  }

  testWidgets('英文·MarkdownView 保持正文原文且无未翻译项', (tester) async {
    L10n.resetForTest();
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    await _guard(
      tester,
      'MarkdownView',
      const MarkdownView(data: _markdownSample),
    );
    _expectNoMissing('MarkdownView');
  });

  testWidgets('英文·QuotaBanner 无未翻译项', (tester) async {
    L10n.resetForTest();
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    await _guard(
      tester,
      'QuotaBanner',
      QuotaBanner(
        state: const QuotaBannerState(
          exhausted: false,
          bucketId: 'guard',
          periodStart: 1,
          periodEnd: 2,
          ratio: 0.08,
        ),
        dismissedKeys: const {},
        onDismiss: () {},
      ),
    );
    _expectNoMissing('QuotaBanner');
  });

  testWidgets('英文·ComposerPanels 无未翻译项', (tester) async {
    L10n.resetForTest();
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    await _guard(
      tester,
      'ComposerPanels',
      ComposerPanels(
        slashCandidates: const [
          {'kind': 'command', 'name': 'read', 'description': '读取文件'},
          {'kind': 'command', 'name': 'remember', 'description': '记忆'},
        ],
        fileCandidates: const [],
        onPick: (_) {},
        onClose: null,
      ),
    );
    _expectNoMissing('ComposerPanels');
  });

  testWidgets('英文·ModelSheet 无未翻译项', (tester) async {
    L10n.resetForTest();
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    await _guardSheetLike(tester, 'ModelSheet', (context) async {
      await showModelSheet(
        context,
        sessionId: null,
        state: ConversationState(),
      );
    }, app: _GuardCatalogApp());
    _expectNoMissing('ModelSheet');
  });

  testWidgets('英文·TaskCenterUnclassified 无未翻译项', (tester) async {
    L10n.resetForTest();
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    await _guardSheetLike(
      tester,
      'TaskCenterUnclassified',
      null,
      page: const TaskCenterPage(),
      app: _GuardTasksApp(),
    );
    _expectNoMissing('TaskCenterUnclassified');
  });

  // 英文枚举扩面——兜底文案（无 title/desc/
  // buttonText 的投放）+错误三档也须零未命中。
  testWidgets('英文·MarketingClaimCard 兜底与错误档无未翻译项', (tester) async {
    L10n.resetForTest();
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    final app = _GuardMarketingApp(bare: true);
    (app.marketing as _GuardMarketingController).errorKind =
        MarketingClaimError.uncertain;
    await _guardSheetLike(
      tester,
      'MarketingClaimCardFallback',
      null,
      page: const Scaffold(body: Column(children: [MarketingClaimCard()])),
      app: app,
    );
    _expectNoMissing('MarketingClaimCardFallback');
  });

  // 早前批次：收起条（整条可点展开+X dismiss）触控/溢出守卫——存在性
  // 断言防空转假绿（审查发现）+夹具走真实 collapse 路径。
  testWidgets('守卫·领取卡收起条', (tester) async {
    // 存在性预检（审查发现：_guardSheetLike 尾部卸载树，断言须在其前
    // 自行泵一次——防「量了个空树」的空转假绿）。
    final preApp = _GuardMarketingApp(collapsed: true);
    addTearDown(preApp.dispose);
    await tester.pumpWidget(
      AppStateScope(
        app: preApp,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(body: Column(children: [MarketingClaimCard()])),
        ),
      ),
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey('marketing-claim-collapsed')),
      findsOneWidget,
      reason: '守卫必须量到真实渲染的收起条，而非空转通过',
    );
    // 夹具带服务端 title——薄栏按 规则优先展示 title（非窄档）。
    expect(find.text('限时福利'), findsOneWidget);
    await _guardSheetLike(
      tester,
      'MarketingClaimCardCollapsed',
      null,
      page: const Scaffold(body: Column(children: [MarketingClaimCard()])),
      app: _GuardMarketingApp(collapsed: true),
    );
  });

  // 早前批次（审查发现）：收起条英文枚举（collectMissing 走薄栏文案）。
  testWidgets('英文·MarketingClaimCardCollapsed 无未翻译项', (tester) async {
    L10n.resetForTest();
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    await _guardSheetLike(
      tester,
      'MarketingClaimCardCollapsedEn',
      null,
      page: const Scaffold(body: Column(children: [MarketingClaimCard()])),
      app: _GuardMarketingApp(collapsed: true),
    );
    _expectNoMissing('MarketingClaimCardCollapsedEn');
  });

  testWidgets('英文·MarketingClaimCard 无未翻译项', (tester) async {
    L10n.resetForTest();
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    await _guardSheetLike(
      tester,
      'MarketingClaimCard',
      null,
      page: const Scaffold(body: Column(children: [MarketingClaimCard()])),
      app: _GuardMarketingApp(),
    );
    _expectNoMissing('MarketingClaimCard');
  });

  testWidgets('英文·SettingsWelfarePage 无未翻译项', (tester) async {
    L10n.resetForTest();
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    await _guard(
      tester,
      'SettingsWelfarePage',
      const SettingsWelfarePage(),
      appState: _buildGuardWelfareApp,
    );
    _expectNoMissing('SettingsWelfarePage');
  });

  testWidgets('英文·SettingsWelfarePage（关闭态）无未翻译项', (tester) async {
    L10n.resetForTest();
    L10n.setTestLocale('en-US');
    L10n.collectMissing = true;
    await _guard(
      tester,
      'SettingsWelfarePageDisabled',
      const SettingsWelfarePage(),
    );
    _expectNoMissing('SettingsWelfarePageDisabled');
  });
}

void _expectNoMissing(String label) {
  expect(
    L10n.missingTranslations,
    isEmpty,
    reason: '$label 英文未命中：${L10n.missingTranslations.join(' | ')}',
  );
  L10n.resetForTest();
}

/// [open] 非空=点按钮开弹层；否则直接守卫 [page]。
Future<void> _guardSheetLike(
  WidgetTester tester,
  String label,
  Future<void> Function(BuildContext context)? open, {
  Widget? page,
  AppState? app,
}) async {
  tester.view.physicalSize = _compact;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final theApp = app ?? (AppState()..loaded = true);
  addTearDown(theApp.dispose);

  final errors = <FlutterErrorDetails>[];
  final before = _findings.length;
  final original = FlutterError.onError;
  FlutterError.onError = errors.add;
  await tester.pumpWidget(
    AppStateScope(
      app: theApp,
      child: MaterialApp(
        theme: buildAppTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(_textScale)),
          child: child!,
        ),
        home: open == null
            ? Scaffold(body: page!)
            : Builder(
                builder: (context) => TextButton(
                  key: const ValueKey('guard-open'),
                  onPressed: () => open(context),
                  child: const Text('开'),
                ),
              ),
      ),
    ),
  );
  if (open != null) {
    await tester.tap(find.byKey(const ValueKey('guard-open')));
  }
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  _collectTouchTargets(tester, label);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 100));
  FlutterError.onError = original;
  for (final e in errors) {
    final s = e.exceptionAsString();
    if (s.contains('overflow') || s.contains('Overflow')) {
      _findings.add('[溢出] $label：$s');
    } else {
      _findings.add('[布局异常·观察] $label：$s');
    }
  }
  final added = _findings
      .sublist(before)
      .where((f) => !_touchExemptions.keys.any(f.contains))
      .toList();
  expect(added, isEmpty, reason: '设计守卫发现：\n${added.join('\n')}');
}

/// 模型弹层目录夹具（扩面）：真 AppState 无栈时目录为空，守卫会
/// 空转——覆写目录源保证行真实构建。
class _GuardCatalogApp extends AppState {
  @override
  LinkPhase get phase => LinkPhase.online;

  @override
  Future<List<dynamic>> modelSelectionOptions() async => [
    ConfigOption.fromMap({
      'id': 'model',
      'name': 'Model',
      'options': [
        for (var i = 0; i < 6; i++)
          {
            'value': 'prov/guard-$i',
            'name': 'Guard $i',
            'modelProviderId': 'prov',
            'modelAccessType': 'api-key',
            // 偶数行带「视觉」标签（纯展示件）：入触控/溢出/1.3 字号
            // 遍历与英文缺译守卫。
            'modelSupportsImage': i.isEven,
          },
      ],
    }),
  ];

  @override
  Future<Map<String, dynamic>?> modelSelectionView() async =>
      const <String, dynamic>{};
}

/// 「任务」内联分支夹具（扩面）：伪项目选中+两卡数据。
class _GuardTasksApp extends AppState {
  @override
  LinkPhase get phase => LinkPhase.online;

  @override
  String? get activeProjectId => conversationsPseudoProjectId;

  @override
  List<Map<String, dynamic>> get unclassifiedTasks => [
    {
      'taskId': 'g1',
      'title': '守卫任务一',
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
      'displayStatus': 'idle',
      'workspacePath': r'C:\guard',
    },
    {
      'taskId': 'g2',
      'title': '守卫任务二',
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
      'displayStatus': 'running',
      'workspacePath': r'C:\guard',
    },
  ];
}

/// 单页守卫流程：折叠态尺寸 + 1.3 字号构建 → 收集溢出异常与触控目标。
/// [appState] 给需要种子数据的页面（account-wiring-1 连线图）——不传时
/// 用空 AppState（空态也是被守卫的面）。
Future<void> _guard(
  WidgetTester tester,
  String label,
  Widget page, {
  Future<AppState> Function()? appState,
}) async {
  tester.view.physicalSize = _compact;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final app = (await appState?.call() ?? AppState())..loaded = true;
  addTearDown(app.dispose);

  final errors = <FlutterErrorDetails>[];
  final original = FlutterError.onError;
  final findingsBeforeGuard = _findings.length;
  FlutterError.onError = errors.add;
  await tester.pumpWidget(
    AppStateScope(
      app: app,
      child: MaterialApp(
        theme: buildAppTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(_textScale)),
          child: child!,
        ),
        home: Scaffold(body: page),
      ),
    ),
  );
  // 有界泵循环（页面可能有异步加载；不用 pumpAndSettle——运行中动画
  // 是无限循环会让它超时）。
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }

  // 页面确实建起来了（守卫有效性前提）——须在拆树之前断言。
  expect(find.byWidget(page), findsOneWidget);

  _collectTouchTargets(tester, label);

  // 收尾：拆树让页面 State.dispose 走到（取消其计时器，防挂尾断言）。
  // 捕获窗口保持到拆树之后（批次 0：拆树期溢出也入账）。
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 100));
  FlutterError.onError = original;

  for (final e in errors) {
    final s = e.exceptionAsString();
    if (s.contains('overflow') || s.contains('Overflow')) {
      _findings.add('[溢出] $label：$s');
    } else {
      _findings.add('[布局异常·观察] $label：$s');
    }
  }

  // 断言闸门（批次修复后转正）：本场景新增发现（豁免外）必须为零。
  final added = _findings
      .sublist(findingsBeforeGuard)
      .where((f) => !_touchExemptions.keys.any(f.contains))
      .toList();
  expect(
    added,
    isEmpty,
    reason:
        '设计守卫发现（详见 tools/logs/design-guard-findings.txt）：\n'
        '${added.join('\n')}',
  );
}

/// 遍历已构建的可点元素，命中区域短边 <48dp 记录。
///
/// 测量口径（2026-10-20 批次 0 修订，依据外部复审 design-audit §六）：
/// 量元素自身 renderBox 只对"app 自己的命中层"成立；框架提供增大
/// 命中机制的内部件（按钮内部 40×40 视觉盒外面套着 _InputPadding 48
/// 垫层——盒内任意落点强制转发子盒中心，SDK button_style_button.dart
/// hitTest；SwitchListTile/ListTile 的整行命中）必须跳过，否则系统性
/// 假阳性。按钮自身（IconButton/TextButton 等）与整行命中分别由
/// 各自的候选条目把关——被 tight 约束压缩的按钮（如 44/36）仍会由
/// 按钮条目如实报告。
void _collectTouchTargets(WidgetTester tester, String label) {
  for (final element in tester.allElements) {
    final widget = element.widget;
    final description = _tapDescription(widget);
    if (description == null) continue;
    if (_coveredByFrameworkHitPadding(element)) continue;
    final ro = element.renderObject;
    if (ro is! RenderBox) continue;
    final size = ro.size;
    if (size.isEmpty) continue;
    final shortSide = size.shortestSide;
    if (shortSide < _minTouch) {
      _findings.add(
        '[触控<$_minTouch] $label：$description 实测 ${size.width.toStringAsFixed(1)}'
        '×${size.height.toStringAsFixed(1)}',
      );
    }
  }
}

/// 该元素是否处于框架的增大命中机制内部（其真实命中区由外层提供）。
/// - 按钮内部件（InkWell/GestureDetector 在 ButtonStyleButton/IconButton
///   之内）：命中区=按钮整体的 _InputPadding 盒，由按钮条目测量；
/// - SwitchListTile / 有 onTap 的 ListTile 之内：整行命中。
bool _coveredByFrameworkHitPadding(Element element) {
  var hit = false;
  element.visitAncestorElements((ancestor) {
    final w = ancestor.widget;
    if (w is IconButton || w is ButtonStyleButton) {
      hit = true;
      return false;
    }
    if (w is SwitchListTile) {
      hit = true;
      return false;
    }
    if (w is ListTile && w.onTap != null) {
      hit = true;
      return false;
    }
    return !hit;
  });
  return hit;
}

/// 返回可点元素的描述；非（本守卫口径下的）可点元素返回 null。
String? _tapDescription(Widget widget) {
  if (widget is IconButton)
    return 'IconButton(${widget.tooltip ?? widget.icon})';
  if (widget is FloatingActionButton) return 'FloatingActionButton';
  if (widget is FilledButton ||
      widget is ElevatedButton ||
      widget is OutlinedButton) {
    return widget.runtimeType.toString();
  }
  if (widget is TextButton) return 'TextButton';
  if (widget is PopupMenuButton) return 'PopupMenuButton';
  if (widget is InkWell) {
    if (widget.onTap == null && widget.onLongPress == null) return null;
    return 'InkWell';
  }
  if (widget is GestureDetector) {
    // 无 tap 类回调的壳（键盘收起 onDrag 等）不算可点目标
    if (widget.onTap == null &&
        widget.onLongPress == null &&
        widget.onDoubleTap == null) {
      return null;
    }
    return 'GestureDetector';
  }
  return null;
}

const _markdownSample = '''
# 标题一

正常段落文字，包含中文与 English mix，以及一段非常长的用来测折行压力的句子，重复：这是一段用于守卫测试的长文本折行样本。

## 标题二

| 列一 | 列二 | 列三 | 列四 |
|---|---|---|---|
| 值值值值值 | 12345 | long-content-here | x |
| 另一行 | 67890 | more | y |

```dart
final answer = 42; // 代码块守卫样本
```

- 列表项一
- 列表项二

> 引用块样本文字。
''';

/// 福利提醒卡守卫夹具（早前批次）：假控制器播种在展卡——拉取/
/// 关闭全 no-op（守卫只看渲染结构），真状态机见 marketing_controller_test。
class _GuardMarketingApp extends AppState {
  _GuardMarketingApp({bool bare = false, bool collapsed = false}) {
    uiPrefs.setWelfareEnabled(true);
    marketing = _GuardMarketingController(bare: bare, collapsed: collapsed);
  }

  @override
  bool get loaded => true;
}

class _GuardMarketingController extends MarketingController {
  _GuardMarketingController({bool bare = false, bool collapsed = false})
    : super(
        accountIdProvider: () async => 'acc-guard',
        jwtProvider: (id) async => 'jwt',
        deviceMidProvider: () async => 'mid',
        localeProvider: () => 'zh-CN',
        appVersionProvider: () async => '0',
        platformProvider: () => 'android',
        originProvider: () => Uri.parse('https://zcode.z.ai'),
      ) {
    card = MarketingCard(
      accountId: 'acc-guard',
      // bare=true：无服务端文案——走本地兜底（官方福利/领取您的专属
      // 福利/领取）——英文枚举必须覆盖这些可翻译回退。
      delivery: bare
          ? const MarketingDelivery(
              campaignId: 'cmp-guard-bare',
              priority: 80,
              position: 'banner',
              claimPlanId: 'plan-guard',
            )
          : const MarketingDelivery(
              campaignId: 'cmp-guard',
              priority: 80,
              position: 'banner',
              title: '限时福利',
              description: '领取您的专属福利',
              buttonText: '领取',
              claimPlanId: 'plan-guard',
            ),
    );
    // 真实路径（审查发现）：播种卡后走 collapse（claiming=false 可收）。
    if (collapsed) collapse(card!);
  }

  @override
  Future<void> ensurePulled() async {}

  @override
  Future<void> dismiss(MarketingCard expected) async {}

  // 私有实验分支：领取入口 no-op（守卫只看渲染结构，不发网络/验证页）。
  @override
  Future<void> claim({
    MarketingCard? expected,
    MarketingCaptchaLauncher? captchaLauncher,
  }) async {}
}

class _GuardWelfareStorage extends FlutterSecureStorage {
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

class _GuardWelfareClient extends MarketingApiClient {
  _GuardWelfareClient(this.accountId)
    : super(
        origin: Uri.parse('https://zcode.z.ai'),
        jwtProvider: () async => 'jwt-$accountId',
        deviceMid: '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
      );

  final String accountId;

  @override
  Future<MarketingTouchSnapshot> touch() async {
    if (accountId == 'guard-1') {
      return const MarketingTouchSnapshot(
        serverTimeMs: 1764550000000,
        language: 'zh-CN',
        deliveries: [
          MarketingDelivery(
            campaignId: 'cmp-guard',
            priority: 90,
            position: 'popup',
            title: '限时福利',
            description: '领取专属额度福利包',
            claimPlanId: 'plan-guard',
          ),
        ],
      );
    }
    throw const MarketingUnavailable('network');
  }

  @override
  void close() {}
}

Future<AppState> _buildGuardWelfareApp() async {
  final accounts = AccountStore(storage: _GuardWelfareStorage());
  await accounts.save(
    jwt: 'jwt-1',
    provider: 'bigmodel',
    identity: 'guard-1',
    setActive: true,
  );
  await accounts.save(
    jwt: 'jwt-2',
    provider: 'bigmodel',
    identity: 'guard-2',
    setActive: false,
  );
  final prefs = UiPrefs(storage: _GuardWelfareStorage());
  await prefs.setWelfareEnabled(true);
  final app = AppState(accountStore: accounts, uiPrefs: prefs)..loaded = true;
  app.welfareCenter = WelfareCenterController(
    accountStore: accounts,
    startPlanClient: OfficialStartPlanDirectClient(
      httpGet: (_, headers) async {
        if (headers['Authorization'] == 'Bearer jwt-1') {
          return const (
            statusCode: 200,
            body:
                '{"code":0,"data":{"server_time":1764550000,"plans":[{"user_plan_id":"up-1","plan_id":"start-plan","name":"Start Plan","status":"active"}],"balances":[{"user_plan_id":"up-1","plan_id":"start-plan","show_name":"Flash","total_units":100,"remaining_units":10,"used_units":90}]}}',
          );
        }
        return const (statusCode: 401, body: '{}');
      },
    ),
    clientBuilder: (id) async => _GuardWelfareClient(id),
    originProvider: () => Uri.parse('https://zcode.z.ai'),
    deviceMidProvider: () async => '0f0b9ee9-3b1c-4a4e-9d2f-6d7c8f9a0b1c',
    localeProvider: () => L10n.resolvedLocale,
    appVersionProvider: () async => '1.0.11-guard',
    platformProvider: () => 'android',
  );
  return app;
}
