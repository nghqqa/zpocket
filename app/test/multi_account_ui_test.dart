// 多账号 UI 覆盖（覆盖硬门配套）：账号管理页旅程
// （清单/当前标记/设为当前/删除守卫）、任务中心 device-not-owned 诊断+
// 换账号动作、档案卡多账号徽标、设备列表按账号拉取的错误态渲染。
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/state/account_store.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/app_state_scope.dart';
import 'package:zpocket/state/profile_store.dart';
import 'package:zpocket/transport/relay_v2.dart';
import 'package:zpocket/transport/z_transport.dart';
import 'package:zpocket/ui/device_list_page.dart';
import 'package:zpocket/ui/profiles_sheet.dart';
import 'package:zpocket/ui/settings_accounts_page.dart';
import 'package:zpocket/ui/task_center_page.dart';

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
  }) async =>
      data[key];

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
  }) async =>
      data.remove(key);
}

String _jwt(String sub) {
  String b64(Map m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${b64({'alg': 'none'})}.${b64({'sub': sub})}.${b64({'s': 1})}';
}

AccountV2Profile _v2(String sid, String accountId) => AccountV2Profile(
      deviceSid: sid,
      accountId: accountId,
      label: '桌面-$sid',
      addedAt: DateTime.fromMillisecondsSinceEpoch(1700000000000),
    );

class _MultiAccountApp extends AppState {
  _MultiAccountApp(_MemStorage mem)
    : super(
        store: ProfileStore(storage: mem),
        accountStore: AccountStore(storage: mem),
      );

  @override
  LinkPhase get phase => LinkPhase.online;

  @override
  List<DeviceProfile> profiles = const [];

  DeviceProfile? activated;

  @override
  Future<void> activate(DeviceProfile profile) async {
    activated = profile;
    activeProfile = profile;
    // 真实注册表在激活收尾统一同步当前账号（_syncCurrentAccount）：「当前
    // 账号」跟着「当前电脑」走。页面不再自己写指针——否则激活失败时指针
    // 已切、电脑没切，两个「当前」又分叉。
    final accountId = (profile as AccountV2Profile).accountId;
    if (accountId != null) await accountStore.setLastUsed(accountId);
    notifyListeners();
  }

  // 设备清单取得到（两台电脑各自在线、还绑在原账号下）：「设为当前」以最新
  // 清单为准，目标账号的清单没取到时会中止并提示（account_wiring_test 有
  // 专例）。测试环境没有网络，不桩的话清单恒取不到。
  @override
  Future<DesktopOverview> desktopOverview({bool force = false}) async =>
      DesktopOverview(
        bySid: const {
          'sid-a': DesktopTarget(
            kind: DesktopTargetKind.onlineBound,
            accountId: 'acc-a',
            deviceSid: 'sid-a',
            accountIds: ['acc-a'],
          ),
          'sid-b': DesktopTarget(
            kind: DesktopTargetKind.onlineBound,
            accountId: 'acc-b',
            deviceSid: 'sid-b',
            accountIds: ['acc-b'],
          ),
        },
        complete: true,
        at: DateTime(2026),
      );

  Future<void> seed() async {
    await accountStore.save(jwt: _jwt('acc-a'), provider: 'bigmodel');
    await accountStore.save(jwt: _jwt('acc-b'), provider: 'zai');
    // 添加不再自动切当前——显式设为当前（复现
    // 「后登录的账号成为当前」的现实路径：用户在账号管理点「设为当前」）。
    await accountStore.setLastUsed('acc-b');
    final ps = store;
    await ps.upsertProfile(_v2('sid-a', 'acc-a'));
    await ps.upsertProfile(_v2('sid-b', 'acc-b'));
    profiles = await ps.listProfiles();
  }
}

class _DiagApp extends AppState {
  @override
  LinkPhase get phase => LinkPhase.error;

  @override
  List<DeviceProfile> profiles = const [];
}

Future<void> _pump(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(child);
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  // account-wiring-1（2026-11-28）：账号管理页改为账号↔电脑连线图。
  // 语义变化（用户拍板）：「设为当前」从行内 chip 收进账号块的弹层（块上
  // 仍写「设为当前 ›」作提示）——整块 ≥48dp 才 compliant；删除仍经确认框。
  testWidgets('账号管理页：连线图分组/当前标记/设为当前/删除守卫', (tester) async {
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    final app = _MultiAccountApp(_MemStorage());
    await app.seed();
    await _pump(
      tester,
      AppStateScope(
        app: app,
        child: const MaterialApp(home: SettingsAccountsPage()),
      ),
    );

    // 两个账号各一块；各自的电脑落在同一行组（连线图的分组）。
    expect(find.byKey(const ValueKey('account-acc-a')), findsOneWidget);
    expect(find.byKey(const ValueKey('account-acc-b')), findsOneWidget);
    expect(find.byKey(const ValueKey('computer-sid-a')), findsOneWidget);
    expect(find.byKey(const ValueKey('computer-sid-b')), findsOneWidget);
    // acc-b（显式设为当前）＝当前账号；非当前账号块写「设为当前 ›」。
    expect(find.text('当前账号'), findsOneWidget);
    expect(find.text('设为当前 ›'), findsOneWidget,
        reason: '内部 id 不再直出，块上是动作提示');

    // 设为当前：点账号块 → 弹层 → 「设为当前」。
    await tester.tap(find.byKey(const ValueKey('account-menu-acc-a')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('account-use-acc-a')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // lastUsed 已持久翻转，且当前电脑也切到该账号名下——两个「当前」
    // 不再是互不跟随的两套指针。
    expect(await app.accountStore.lastUsedAccountId, 'acc-a');
    expect(app.activated?.deviceSid, 'sid-a');

    // 删除守卫：绑定电脑数提示出现在确认框。
    await tester.tap(find.byKey(const ValueKey('account-menu-acc-a')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('删除账号'), findsOneWidget, reason: '账号操作弹层已展开');
    await tester.tap(find.text('删除账号').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('台电脑档案'), findsOneWidget,
        reason: '删除账号须提示其名下电脑档案后果');
    expect(find.byKey(const ValueKey('account-remove-ok')), findsOneWidget);
  });

  // 大字号下账号行被「设为当前」+双图标挤到标题
  // 断词（bigm/odel）、副标题不可读。连线图的账号块是固定列宽的紧凑块——
  // 1.3× 字号下标题仍单行、整页无溢出异常。
  testWidgets('账号块 1.3× 字号：标题不断词不溢出', (tester) async {
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    final app = _MultiAccountApp(_MemStorage());
    await app.seed();
    await _pump(
      tester,
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
        child: AppStateScope(
          app: app,
          child: const MaterialApp(home: SettingsAccountsPage()),
        ),
      ),
    );

    expect(tester.takeException(), isNull, reason: '整页无布局异常');
    final title = find.descendant(
      of: find.byKey(const ValueKey('account-acc-a')),
      matching: find.text('bi·acc-'),
    );
    expect(title, findsOneWidget, reason: '账号标题统一走 displayName（不断词）');
    final rp = tester.renderObject<RenderParagraph>(title);
    // 单行判定：1.3×（13×1.3≈16.9）单行高度远低于 30；断词两行则 ~44。
    expect(
      rp.size.height,
      lessThan(30),
      reason: '标题单行完整（不再 bigm/odel 断词）',
    );
    // 精确匹配（底部说明段也含「设为当前」四个字，textContaining 会误命中）。
    expect(find.text('设为当前 ›'), findsOneWidget, reason: '动作提示在场');
  });

  testWidgets('任务中心：device-not-owned 诊断带「换账号重连」动作',
      (tester) async {
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    final app = _DiagApp();
    app.updateRelayFailure('device-not-owned', null);
    await _pump(
      tester,
      AppStateScope(
        app: app,
        child: const MaterialApp(home: TaskCenterPage()),
      ),
    );
    expect(find.text('这台电脑属于另一个账号'), findsOneWidget,
        reason: '专属诊断文案（多账号批）');
    expect(
      find.byKey(const ValueKey('switch-account-retry')),
      findsOneWidget,
      reason: '死路改引导：换账号动作在场',
    );
  });

  testWidgets('档案卡：多账号时显示所属账号徽标', (tester) async {
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    final app = _MultiAccountApp(_MemStorage());
    await app.seed();
    await _pump(
      tester,
      AppStateScope(
        app: app,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                key: const ValueKey('open'),
                onPressed: () => showProfilesSheet(context),
                child: const Text('开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open')));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // 两台电脑各自带账号徽标（短标签=provider 前 2+id 前 4）。
    expect(find.text('bi·acc-'), findsOneWidget, reason: 'acc-a 徽标');
    expect(find.text('za·acc-'), findsOneWidget, reason: 'acc-b 徽标');
    expect(find.text('桌面-sid-a'), findsOneWidget);
    expect(find.text('桌面-sid-b'), findsOneWidget);
  });

  testWidgets('设备列表：指定账号拉取，不可达中继出错误态（不崩）',
      (tester) async {
    tester.view.physicalSize = const Size(375, 806);
    tester.view.devicePixelRatio = 1.0;
    final app = _MultiAccountApp(_MemStorage());
    await app.seed();
    final prev = relayV2EndpointOverride;
    relayV2EndpointOverride = 'http://127.0.0.1:1';
    try {
      await _pump(
        tester,
        AppStateScope(
          app: app,
          child: const MaterialApp(home: DeviceListPage(accountId: 'acc-b')),
        ),
      );
      expect(find.textContaining('加载失败，请重试'), findsOneWidget,
          reason: '按账号拉取的失败态可读呈现（accountId=acc-b 路径；优化批 #3 人话映射）');
      expect(tester.takeException(), isNull);
    } finally {
      relayV2EndpointOverride = prev;
    }
  });
}
