// 真字体渲染采集：等待桌面态的连接状态横幅＋首页缓存条（2026-11-28 桌面
// 目标解析），浅/深/宽屏，供人工目检。
// 游览/金样管线用的是方块字，文字层不可签收；本文件在字体可得的机器上
// 加载系统中日韩字体渲成 PNG，字体不可得（CI）时整体跳过采集、断言照常。
// 必须与含真实网络请求的测试分文件：testWidgets 一旦初始化测试绑定，
// 整个测试文件里的 HttpClient 都会被替换成恒回 400 的假客户端。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/marketing_controller.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/z_transport.dart';
import 'package:zpocket/ui/task_center_page.dart';

import 'real_font_snapshot.dart';

class _FakeConversation implements ConversationTransport {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _HomeBridge implements BridgeSession {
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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 首页夹具：等待桌面态＋缓存任务＋指定解析结论。
class _ReviewApp extends AppState {
  _ReviewApp(this.homeTarget)
    : profiles = [
        AccountV2Profile(
          deviceSid: 'sid-old',
          deviceMid: 'mid-home',
          accountId: 'acc-a',
          label: '家里',
          addedAt: DateTime(2026),
        ),
      ];

  @override
  final List<DeviceProfile> profiles;
  @override
  bool get loaded => true;
  @override
  LinkPhase get phase => LinkPhase.waitingDesktop;
  @override
  DesktopTarget? get desktopTarget => homeTarget;
  final DesktopTarget? homeTarget;
  @override
  Future<bool> reconnectDesktopToTarget() async => true;
  @override
  Future<DesktopTarget?> recheckDesktopTarget() async => homeTarget;
  @override
  ConversationTransport get conversation => _FakeConversation();
  @override
  BridgeSession? get bridge => _HomeBridge();
  @override
  String? get activeProjectId => 'p1';
  @override
  Map<String, dynamic>? get activeWorkspace => const {
    'workspacePath': r'D:\示例项目A',
    'label': '示例项目A',
  };
  @override
  List<Map<String, dynamic>> get sidebarProjects => const [
    {'id': 'p1', 'name': '示例项目A'},
    {'id': '__conversations__', 'name': '任务'},
  ];
  @override
  List<Map<String, dynamic>> get projectTasks => _tasks;
  @override
  List<Map<String, dynamic>> get workspaceTasks => _tasks;
  @override
  List<Map<String, dynamic>> get unclassifiedTasks => const [];
}

/// 主页领取卡插槽：无卡、不拉取。
class _IdleMarketing extends MarketingController {
  _IdleMarketing()
    : super(
        accountIdProvider: () async => 'acc-review',
        jwtProvider: (id) async => 'jwt',
        deviceMidProvider: () async => 'mid',
        localeProvider: () => 'zh-CN',
        appVersionProvider: () async => '0',
        platformProvider: () => 'android',
        originProvider: () => Uri.parse('https://zcode.z.ai'),
      );

  @override
  Future<void> ensurePulled() async {}
}

final _now = DateTime.now().millisecondsSinceEpoch;
final _tasks = <Map<String, dynamic>>[
  _task('t1', '示例任务：整理本周会议纪要', _now - 17 * 60000),
  _task('t2', '示例任务：修复登录页样式', _now - 26 * 60000),
  _task('t3', '示例任务：接口联调与回归', _now - 3 * 3600000),
  _task('t4', '示例任务：梳理下季度需求', _now - 5 * 3600000),
];

Map<String, dynamic> _task(String id, String title, int updatedAt) => {
  'taskId': id,
  'title': title,
  'projectId': 'p1',
  'updatedAt': updatedAt,
  'displayStatus': 'completed',
  'workspacePath': r'D:\示例项目A',
};

const _moved = DesktopTarget(
  kind: DesktopTargetKind.movedToAccount,
  accountId: 'acc-b',
  accountLabel: '公司号',
  deviceSid: 'sid-new',
  accountIds: ['acc-b'],
);

void main() {
  setUpAll(loadRealFonts);
  final cases = <String, DesktopTarget?>{
    'moved': _moved,
    'ambiguous': const DesktopTarget(
      kind: DesktopTargetKind.ambiguous,
      accountId: 'acc-b',
      accountIds: ['acc-b'],
    ),
    'offline': const DesktopTarget(
      kind: DesktopTargetKind.offline,
      accountIds: [],
    ),
  };
  for (final brightness in [Brightness.light, Brightness.dark]) {
    final theme = brightness == Brightness.dark ? 'dark' : 'light';
    for (final entry in cases.entries) {
      // 深色只看主形态（换账号）；浅色三态全看。
      if (theme == 'dark' && entry.key != 'moved') continue;
      testWidgets('渲染·等待桌面·${entry.key}（$theme）', (tester) async {
        tester.view.physicalSize = const Size(375, 806);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        final app = _ReviewApp(entry.value)..marketing = _IdleMarketing();
        await tester.pumpWidget(
          RepaintBoundary(
            key: realFontShotKey,
            child: AppStateScope(
              app: app,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: reviewTheme(brightness),
                home: const TaskCenterPage(),
              ),
            ),
          ),
        );
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.byKey(const ValueKey('home-stale-strip')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await snapWithRealFonts(tester, 'desktop-target-${entry.key}-$theme');
      });
    }
  }
  testWidgets('渲染·等待桌面·moved（宽屏双栏左栏）', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final app = _ReviewApp(_moved)..marketing = _IdleMarketing();
    await tester.pumpWidget(
      RepaintBoundary(
        key: realFontShotKey,
        child: AppStateScope(
          app: app,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: reviewTheme(Brightness.light),
            home: const TaskCenterPage(),
          ),
        ),
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('电脑端已切换到账号「公司号」'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: '左栏 232~320dp 不溢出');
    await snapWithRealFonts(tester, 'desktop-target-moved-wide');
  });
}
