// 发布前审查修复回归（传输层 / 状态层 / 本地化）：
// - 前快照工作流帧缓冲与 state.updated 补丁缓冲：只回放不早于快照的帧、
//   换投影丢弃、条数有界、整份工作流状态到达即清空帧缓冲；
// - 福利台账初始化：加载完成后才对外发布，在飞任务合并，加载中途宿主
//   销毁就地收尾；真实磁盘台账复现「加载窗口内删号」；
// - 测试网络策略：全部默认直连传输对非回环地址零网络，回环（本机假
//   服务）放行；
// - 本地化小工具与新词条。
import 'dart:async';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/external_quota.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/official_account_quota.dart';
import 'package:zpocket/core/remote_banner_image.dart';
import 'package:zpocket/core/test_network_policy.dart';
import 'package:zpocket/core/update_check.dart';
import 'package:zpocket/core/update_download.dart';
import 'package:zpocket/core/voice_refine.dart';
import 'package:zpocket/state/account_store.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/marketing_controller.dart';
import 'package:zpocket/state/marketing_offline_client.dart';
import 'package:zpocket/state/profile_store.dart';
import 'package:zpocket/state/ui_prefs.dart';
import 'package:zpocket/state/welfare_center_controller.dart';
import 'package:zpocket/state/welfare_notify_ledger.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/marketing_client.dart';

Map<String, dynamic> _workflowUpdated(String runId, {String status = 'running'}) => {
  'op': 'workflowRun.updated',
  'runId': runId,
  'revision': 2,
  'run': {
    'status': status,
    'usage': const <String, dynamic>{},
    'lastEventSequence': 1,
    'currentPhase': 'phase-a',
  },
};

Map<String, dynamic> _deltaFrame(int fromSeq, int toSeq, List<Map<String, dynamic>> deltas) => {
  'fromSeq': fromSeq,
  'toSeq': toSeq,
  'payload': {'kind': 'deltas', 'deltas': deltas},
};

Map<String, dynamic> _snapshotFrame({
  required int toSeq,
  required List<Map<String, dynamic>> runs,
  String logEpoch = 'ep-fix',
}) => {
  'toSeq': toSeq,
  'payload': {
    'kind': 'snapshot',
    'snapshot': {
      'logEpoch': logEpoch,
      'revision': toSeq,
      'control': const {'phase': 'running'},
      'rows': const {'firstRowId': 1, 'totalCount': 0, 'window': []},
      'workflowRuns': {'revision': toSeq, 'runs': runs},
    },
  },
};

Map<String, dynamic> _reducedRun(String runId, String status) => {
  'runId': runId,
  'status': status,
  'usage': const {},
  'lastEventSequence': 3,
  'currentPhase': 'done',
};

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

/// 加载可挂起的台账：挂起期间 AppState 是否提前对外发布半初始化对象，
/// 正是初始化竞态的观测点。
class _GatedLedger extends WelfareNotifyStore {
  _GatedLedger() : super.inMemory();

  bool armed = false;
  int loadCalls = 0;
  final loadEntered = Completer<void>();
  final loadGate = Completer<void>();

  @override
  Future<void> load() async {
    loadCalls++;
    if (armed) {
      armed = false;
      if (!loadEntered.isCompleted) loadEntered.complete();
      await loadGate.future;
    }
    await super.load();
  }
}

/// 真实磁盘台账 + 可挂起的 load：复现「加载窗口内删号」的真实时序——
/// 内存表尚空、磁盘上有旧记录。
class _GatedDiskLedger extends WelfareNotifyStore {
  _GatedDiskLedger(super.baseDir);

  bool armed = false;
  bool closed = false;
  int loadCalls = 0;
  final loadEntered = Completer<void>();
  final loadGate = Completer<void>();

  @override
  Future<void> load() async {
    loadCalls++;
    if (armed) {
      armed = false;
      if (!loadEntered.isCompleted) loadEntered.complete();
      await loadGate.future;
    }
    await super.load();
  }

  @override
  Future<void> close() async {
    closed = true;
    await super.close();
  }
}

/// 不出网的 HttpClient 桩：任何请求入口被调用即计数（策略放行与否的观测点）。
class _NoNetworkClient implements HttpClient {
  int requests = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #getUrl ||
        invocation.memberName == #postUrl) {
      requests++;
    }
    return null;
  }
}

Future<void> _until(bool Function() test, String reason) async {
  for (var i = 0; i < 500 && !test(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(test(), isTrue, reason: reason);
}

MarketingController _controller(Uri origin) => MarketingController(
  accountIdProvider: () async => 'acc-net',
  jwtProvider: (_) async => 'jwt-fake',
  deviceMidProvider: () async => 'mid-fake',
  localeProvider: () => 'zh-CN',
  appVersionProvider: () async => '0.0.0',
  platformProvider: () => 'android',
  originProvider: () => origin,
);

void main() {
  group('前快照工作流帧缓冲', () {
    test('比快照旧的缓冲帧不回放：快照已移除的 run 不复活', () {
      final st = ConversationState();
      st.applyFrame(
        _deltaFrame(0, 1, [
          _workflowUpdated('run-x'),
        ]),
        onGap: () {},
      );
      st.applyFrame(
        _snapshotFrame(toSeq: 2, runs: const []),
        onGap: () {},
      );
      expect(
        st.workflowRunsList.map((r) => r['runId']),
        isEmpty,
        reason: '快照（权威基底）已不含 run-x，更早的缓冲帧不得把它复活',
      );
    });

    test('不早于快照的缓冲帧照常回放（快照后到达的 run 保留）', () {
      final st = ConversationState();
      st.applyFrame(
        _deltaFrame(0, 3, [_workflowUpdated('run-y')]),
        onGap: () {},
      );
      st.applyFrame(
        _snapshotFrame(toSeq: 2, runs: const []),
        onGap: () {},
      );
      expect(
        st.workflowRunsList.map((r) => r['runId']),
        ['run-y'],
      );
    });

    test('换投影（logEpoch 不一致）的缓冲帧整体丢弃', () {
      final st = ConversationState()..logEpoch = 'ep-old';
      st.applyFrame(
        _deltaFrame(0, 1, [_workflowUpdated('run-x')]),
        onGap: () {},
      );
      st.applyFrame(
        _snapshotFrame(toSeq: 1, runs: const [], logEpoch: 'ep-new'),
        onGap: () {},
      );
      expect(
        st.workflowRunsList,
        isEmpty,
        reason: '上一个投影的帧叠加到新快照会把已删 run 带回来',
      );
    });

    test('缓冲条数有界：超限丢最旧，长时间并行工作流不无限累积', () {
      final st = ConversationState();
      for (var i = 1; i <= 300; i++) {
        st.applyFrame(
          _deltaFrame(i - 1, i, [_workflowUpdated('run-$i')]),
          onGap: () {},
        );
      }
      st.applyFrame(
        _snapshotFrame(toSeq: 1, runs: const []),
        onGap: () {},
      );
      final ids = st.workflowRunsList.map((r) => r['runId']).toSet();
      expect(st.workflowRunsList, hasLength(256));
      expect(ids.contains('run-1'), isFalse, reason: '最旧的帧被丢弃');
      expect(ids.contains('run-300'), isTrue, reason: '最新的帧保留');
    });

    test('整份工作流状态先于快照到达：缓冲的旧帧清空，不翻回旧状态', () {
      final st = ConversationState();
      st.applyFrame(
        _deltaFrame(0, 1, [_workflowUpdated('run-x')]),
        onGap: () {},
      );
      st.applyFrame(
        _deltaFrame(1, 2, [
          {
            'op': 'state.updated',
            'patch': {
              'workflowRuns': {
                'revision': 5,
                'runs': [_reducedRun('run-z', 'completed')],
              },
            },
          },
        ]),
        onGap: () {},
      );
      st.applyFrame(
        _snapshotFrame(toSeq: 1, runs: const []),
        onGap: () {},
      );
      expect(
        st.workflowRunsList.map((r) => r['runId']),
        ['run-z'],
        reason: '整份状态（较新）已覆盖缓冲帧，缓冲的 run-x 不得再叠加',
      );
    });
  });

  group('前快照补丁缓冲', () {
    Map<String, dynamic> stateUpdated(Map<String, dynamic> patch) =>
        {'op': 'state.updated', 'patch': patch};

    Map<String, dynamic> fullWorkflow(String runId) => {
      'workflowRuns': {
        'revision': 1,
        'runs': [_reducedRun(runId, 'completed')],
      },
    };

    test('早于快照的补丁不叠加：快照此后改掉的字段不翻回旧值', () {
      final st = ConversationState();
      st.applyFrame(
        _deltaFrame(0, 1, [stateUpdated({'title': '旧标题'})]),
        onGap: () {},
      );
      final snap = _snapshotFrame(toSeq: 5, runs: const []);
      ((snap['payload'] as Map)['snapshot'] as Map)['title'] = '新标题';
      st.applyFrame(snap, onGap: () {});
      expect(
        st.snapshot?['title'],
        '新标题',
        reason: '快照（toSeq=5）比补丁（toSeq=1）新，旧标题不得盖回去',
      );
    });

    test('不早于快照的补丁照常合并（快照落地后才生成的更新不丢）', () {
      final st = ConversationState();
      st.applyFrame(
        _deltaFrame(0, 3, [stateUpdated({'title': '补丁标题'})]),
        onGap: () {},
      );
      st.applyFrame(_snapshotFrame(toSeq: 2, runs: const []), onGap: () {});
      expect(
        st.snapshot?['title'],
        '补丁标题',
        reason: '补丁比快照新，丢了=config/queue/control 更新静默丢失',
      );
    });

    test('前快照的整份 workflowRuns 补丁早于快照：已移除的 run 不复活', () {
      final st = ConversationState();
      st.applyFrame(
        _deltaFrame(0, 1, [stateUpdated(fullWorkflow('run-old'))]),
        onGap: () {},
      );
      st.applyFrame(_snapshotFrame(toSeq: 5, runs: const []), onGap: () {});
      expect(
        st.workflowRunsList.map((r) => r['runId']),
        isEmpty,
        reason: '整份状态经补丁到达同样绕不过新旧守卫',
      );
    });

    test('旧整份状态补丁被丢弃后，晚于快照的工作流帧仍回放到权威基底', () {
      final st = ConversationState();
      st.applyFrame(
        _deltaFrame(0, 1, [stateUpdated(fullWorkflow('run-old'))]),
        onGap: () {},
      );
      st.applyFrame(
        _deltaFrame(1, 6, [_workflowUpdated('run-new')]),
        onGap: () {},
      );
      st.applyFrame(_snapshotFrame(toSeq: 5, runs: const []), onGap: () {});
      expect(
        st.workflowRunsList.map((r) => r['runId']),
        ['run-new'],
        reason: '旧的整份状态丢弃、比快照新的帧照常回放',
      );
    });

    test('换投影（logEpoch 不一致）的前快照补丁整体丢弃', () {
      final st = ConversationState()..logEpoch = 'ep-old';
      st.applyFrame(
        _deltaFrame(0, 1, [stateUpdated({'title': '上一个投影的标题'})]),
        onGap: () {},
      );
      st.applyFrame(
        _snapshotFrame(toSeq: 1, runs: const [], logEpoch: 'ep-new'),
        onGap: () {},
      );
      expect(st.snapshot?['title'], isNull);
    });

    test('补丁缓冲条数有界：超限丢最旧', () {
      final st = ConversationState();
      for (var i = 1; i <= 100; i++) {
        st.applyFrame(
          _deltaFrame(i - 1, i, [
            stateUpdated({
              'n': i,
              if (i == 36) 'dropped': 36,
              if (i == 37) 'kept': 37,
            }),
          ]),
          onGap: () {},
        );
      }
      // 快照（toSeq=1）比全部补丁都旧：留存的补丁全部回放，丢的只能是超限。
      st.applyFrame(_snapshotFrame(toSeq: 1, runs: const []), onGap: () {});
      expect(st.snapshot?['n'], 100, reason: '最新的补丁保留');
      expect(
        st.snapshot?['dropped'],
        isNull,
        reason: '上限 64：第 36 条及更早的被丢弃',
      );
      expect(st.snapshot?['kept'], 37, reason: '第 37 条起保留');
    });
  });

  group('福利台账初始化竞态', () {
    test('加载完成前不对外发布半初始化对象；在飞期间删号仍清掉磁盘台账', () async {
      final prefs = UiPrefs(storage: _MemStorage());
      await prefs.load();
      final accounts = AccountStore(storage: _MemStorage());
      final accId = await accounts.save(
        jwt: 'jwt-race',
        provider: 'bigmodel',
        identity: 'acc-race',
        setActive: true,
      );
      final ledger = _GatedLedger();
      await ledger.load();
      ledger.ensureSeen(accId, 'cmp-leftover', 1764550000000);
      expect(ledger.recordFor(accId, 'cmp-leftover'), isNotNull);

      final app = AppState(
        store: ProfileStore(storage: _MemStorage()),
        accountStore: accounts,
        uiPrefs: prefs,
        welfareNotifyStore: ledger,
      );
      addTearDown(app.dispose);
      await app.load();
      expect(app.welfareNotifyStore, isNull, reason: '关闭态冷启动不加载台账');
      app.ensureWelfareCenter();

      // 删号触发台账补初始化（fire-and-forget）：加载被挂起期间……
      ledger.armed = true;
      unawaited(app.removeAccount(accId));
      await ledger.loadEntered.future;
      expect(
        app.welfareNotifyStore,
        isNull,
        reason: '加载窗口内不得发布内存表尚空的半初始化对象',
      );

      // ……放行加载后，删号清理必须落在已加载的台账上。
      ledger.loadGate.complete();
      await _until(
        () => app.welfareNotifyStore != null && ledger.recordFor(accId, 'cmp-leftover') == null,
        '台账加载完成后删号清理未落地（已删账号的记录复活）',
      );
    });

    test('真实磁盘台账：加载窗口内删号，磁盘旧记录不得随加载合并复活，清理须落盘', () async {
      final dir = await Directory.systemTemp.createTemp('zp-welfare-race-');
      addTearDown(() async {
        try {
          await dir.delete(recursive: true);
        } catch (_) {}
      });
      final prefs = UiPrefs(storage: _MemStorage());
      await prefs.load();
      final accounts = AccountStore(storage: _MemStorage());
      final accId = await accounts.save(
        jwt: 'jwt-race',
        provider: 'bigmodel',
        identity: 'acc-race',
        setActive: true,
      );
      // 磁盘上预置该账号的一条台账（近期，避免被过期清理）。
      final seed = WelfareNotifyStore(dir);
      await seed.load();
      seed.ensureSeen(
        accId,
        'cmp-leftover',
        DateTime.now().millisecondsSinceEpoch - const Duration(hours: 1).inMilliseconds,
      );
      await seed.close();

      final ledger = _GatedDiskLedger(dir);
      final app = AppState(
        store: ProfileStore(storage: _MemStorage()),
        accountStore: accounts,
        uiPrefs: prefs,
        welfareNotifyStore: ledger,
      );
      addTearDown(app.dispose);
      await app.load();
      app.ensureWelfareCenter();

      ledger.armed = true;
      unawaited(app.removeAccount(accId));
      await ledger.loadEntered.future;
      expect(
        app.welfareNotifyStore,
        isNull,
        reason: '加载窗口内不得对外发布内存表尚空的半初始化对象',
      );

      ledger.loadGate.complete();
      await _until(
        () =>
            app.welfareNotifyStore != null &&
            ledger.recordFor(accId, 'cmp-leftover') == null,
        '磁盘旧记录随加载合并复活（已删账号的福利台账复活）',
      );
      await ledger.close();
      final onDisk = WelfareNotifyStore(dir);
      await onDisk.load();
      expect(
        onDisk.recordFor(accId, 'cmp-leftover'),
        isNull,
        reason: '删号清理须落盘，重启后不得复活',
      );
      await onDisk.close();
    });

    test('加载中途宿主销毁：不对外发布，台账就地关闭', () async {
      final dir = await Directory.systemTemp.createTemp('zp-welfare-dispose-');
      addTearDown(() async {
        try {
          await dir.delete(recursive: true);
        } catch (_) {}
      });
      final prefs = UiPrefs(storage: _MemStorage());
      await prefs.load();
      final accounts = AccountStore(storage: _MemStorage());
      final ledger = _GatedDiskLedger(dir);
      final app = AppState(
        store: ProfileStore(storage: _MemStorage()),
        accountStore: accounts,
        uiPrefs: prefs,
        welfareNotifyStore: ledger,
      );
      await app.load();
      app.ensureWelfareCenter();

      // 开总开关会等待台账初始化：加载挂起期间宿主销毁。
      ledger.armed = true;
      final enabling = app.setWelfareEnabled(true, checkNotifications: false);
      await ledger.loadEntered.future;
      app.dispose();
      ledger.loadGate.complete();
      await _until(() => ledger.closed, '宿主销毁后加载完成，台账未就地关闭');
      await enabling;
      expect(
        app.welfareNotifyStore,
        isNull,
        reason: '宿主已销毁不得再对外发布',
      );
    });

    test('并发触发初始化并入同一在飞任务：台账只加载一次', () async {
      final prefs = UiPrefs(storage: _MemStorage());
      await prefs.load();
      final accounts = AccountStore(storage: _MemStorage());
      final first = await accounts.save(
        jwt: 'jwt-race',
        provider: 'bigmodel',
        identity: 'acc-race-a',
        setActive: true,
      );
      final second = await accounts.save(
        jwt: 'jwt-race',
        provider: 'bigmodel',
        identity: 'acc-race-b',
      );
      final ledger = _GatedLedger();
      await ledger.load();
      final loadsBefore = ledger.loadCalls;
      ledger.ensureSeen(first, 'cmp-a', DateTime.now().millisecondsSinceEpoch);
      ledger.ensureSeen(second, 'cmp-b', DateTime.now().millisecondsSinceEpoch);
      final app = AppState(
        store: ProfileStore(storage: _MemStorage()),
        accountStore: accounts,
        uiPrefs: prefs,
        welfareNotifyStore: ledger,
      );
      addTearDown(app.dispose);
      await app.load();
      app.ensureWelfareCenter();

      ledger.armed = true;
      unawaited(app.removeAccount(first));
      unawaited(app.removeAccount(second));
      await ledger.loadEntered.future;
      // 让第二个调用走到初始化入口：此时第一个仍在飞。
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(
        ledger.loadCalls,
        loadsBefore + 1,
        reason: '在飞期间再次触发应并入同一任务',
      );

      ledger.loadGate.complete();
      await _until(
        () =>
            app.welfareNotifyStore != null &&
            ledger.recordFor(first, 'cmp-a') == null &&
            ledger.recordFor(second, 'cmp-b') == null,
        '加载完成后两个账号的清理都须落地',
      );
      expect(ledger.loadCalls, loadsBefore + 1);
    });
  });

  group('测试网络策略', () {
    test('非回环地址默认传输零网络；回环（本机假服务）放行', () {
      expect(runningUnderFlutterTest, isTrue);
      expect(
        directOriginAllowedByDefault(Uri.parse('https://zcode.z.ai')),
        isFalse,
      );
      expect(
        directOriginAllowedByDefault(Uri.parse('http://127.0.0.1:8080')),
        isTrue,
      );
      expect(
        directOriginAllowedByDefault(Uri.parse('http://localhost:8080')),
        isTrue,
      );
      expect(
        directOriginAllowedByDefault(Uri.parse('http://[::1]:8080')),
        isTrue,
      );
    });

    test('营销控制器未注入假客户端：生产地址不建立网络连接，回环照常直连', () async {
      var created = 0;
      await HttpOverrides.runZoned(() async {
        await _controller(Uri.parse('https://zcode.z.ai')).pull(force: true);
        expect(created, 0, reason: '测试不得带测试凭据访问生产端点');

        await _controller(Uri.parse('http://127.0.0.1:9/')).pull(force: true);
        expect(created, 1, reason: '本机回环契约测试仍走真实客户端');
      }, createHttpClient: (_) {
        created++;
        throw const SocketException('blocked by test');
      });
    });

    test('福利中心未注入假客户端：生产地址同样零网络', () async {
      var created = 0;
      await HttpOverrides.runZoned(() async {
        final accounts = AccountStore(storage: _MemStorage());
        await accounts.save(
          jwt: 'jwt-fake',
          provider: 'bigmodel',
          identity: 'acc-net',
          setActive: true,
        );
        final ledger = WelfareNotifyStore.inMemory();
        await ledger.load();
        final center = WelfareCenterController(
          accountStore: accounts,
          notifyStoreProvider: () => ledger,
          startPlanClient: OfficialStartPlanDirectClient(
            httpGet: (_, _) async => (
              statusCode: 200,
              body: '{"code":0,"data":{"plans":[],"balances":[]}}',
            ),
          ),
          originProvider: () => Uri.parse('https://zcode.z.ai'),
          deviceMidProvider: () async => 'mid-fake',
          localeProvider: () => 'zh-CN',
          appVersionProvider: () async => '0.0.0',
          platformProvider: () => 'android',
          featureEnabledProvider: () => true,
        );
        addTearDown(center.dispose);
        await center.refreshAll(forceBalance: true);
        expect(created, 0);
      }, createHttpClient: (_) {
        created++;
        throw const SocketException('blocked by test');
      });
    });

    test('Start Plan 额度直连客户端：默认传输在测试环境不访问官方服务', () async {
      var created = 0;
      late Map<String, dynamic> snap;
      await HttpOverrides.runZoned(() async {
        snap = await OfficialStartPlanDirectClient().fetch(
          accountId: 'acc-net',
          jwt: 'jwt-fake',
          force: true,
        );
      }, createHttpClient: (_) {
        created++;
        throw const SocketException('blocked by test');
      });
      expect(created, 0);
      expect(snap['unavailableReason'], 'unavailable', reason: '按网络不可达归入「暂不可用」');
    });

    test('零网络客户端：所有请求按暂不可用失败', () async {
      final client = OfflineMarketingApiClient();
      Future<void> expectUnavailable(Future<void> Function() call) async {
        try {
          await call();
          fail('应抛 MarketingUnavailable');
        } on MarketingUnavailable {
          // 预期
        }
      }

      await expectUnavailable(client.touch);
      await expectUnavailable(client.captchaConfig);
      await expectUnavailable(
        () => client.claim('plan', captchaVerifyParam: 'p'),
      );
      await expectUnavailable(() => client.reportAction('cmp', confirm: true));
    });

    test('营销配图：非回环地址不建立网络连接即放弃，回环照常走真实客户端', () async {
      var created = 0;
      await HttpOverrides.runZoned(() async {
        final image = RemoteBannerImage(urlPolicy: (_) => true);
        final cacheKey = 'policy-${DateTime.now().microsecondsSinceEpoch}';
        expect(
          await image.fetch(
            cacheKey: cacheKey,
            src: Uri.parse('https://assets.example.invalid/a.png'),
            sha256Hex: '00',
          ),
          isNull,
        );
        expect(created, 0, reason: '测试环境默认传输不得访问非回环地址');
        await image.fetch(
          cacheKey: cacheKey,
          src: Uri.parse('http://127.0.0.1:9/a.png'),
          sha256Hex: '00',
        );
        expect(created, 1, reason: '回环（本机假服务）照常放行');
        image.close();
      }, createHttpClient: (_) {
        created++;
        throw const SocketException('blocked by test');
      });
    });

    test('更新检查：未覆盖基址时按网络不可达处理，不建立连接', () async {
      debugUpdateApiBaseOverride = null;
      addTearDown(() => debugUpdateApiBaseOverride = null);
      var created = 0;
      Object? error;
      await HttpOverrides.runZoned(() async {
        try {
          await fetchLatestRelease();
        } catch (e) {
          error = e;
        }
      }, createHttpClient: (_) {
        created++;
        throw const SocketException('blocked by test');
      });
      expect(created, 0);
      expect(error, isA<UpdateCheckException>());
      expect(
        (error! as UpdateCheckException).reason,
        'network-disabled',
        reason: '调用方按既有异常类型静默处理',
      );
    });

    test('更新包下载：非回环的直连与镜像都不发起请求', () async {
      final client = _NoNetworkClient();
      final download = UpdateDownload(client: client);
      Object? error;
      try {
        await download.download(
          'https://downloads.example.invalid/app.apk',
          File('${Directory.systemTemp.path}${Platform.pathSeparator}zp-no-net.apk'),
        );
      } catch (e) {
        error = e;
      }
      expect(error, isA<UpdateDownloadException>());
      expect(
        (error! as UpdateDownloadException).reason,
        'network-disabled',
      );
      expect(client.requests, 0, reason: '策略判定先于任何请求');
      download.dispose();
    });

    test('外部额度：未注入传输时默认传输不访问非回环地址', () async {
      var created = 0;
      final results = await HttpOverrides.runZoned(
        () => ExternalQuotaClient().fetchAll({
          'kimi_coding': const ExternalQuotaProviderConfig(
            providerId: 'kimi_coding',
            apiKey: 'sk-key',
          ),
        }),
        createHttpClient: (_) {
          created++;
          throw const SocketException('blocked by test');
        },
      );
      expect(created, 0);
      expect(results.single.ok, isFalse, reason: '按网络不可达归入失败快照');
    });

    test('语音整理：未覆盖端点时不建立连接，按失败退回原文', () async {
      debugRefineEndpointOverride = null;
      addTearDown(() => debugRefineEndpointOverride = null);
      var created = 0;
      final out = await HttpOverrides.runZoned(
        () => refineDictation(apiKey: 'k', raw: '帮我改一下这个文件'),
        createHttpClient: (_) {
          created++;
          throw const SocketException('blocked by test');
        },
      );
      expect(created, 0);
      expect(out, '帮我改一下这个文件');
    });
  });

  group('本地化小工具与新词条', () {
    tearDown(L10n.resetForTest);

    test('括号 / 顿号 / 撤销标签按界面语言切换', () {
      L10n.resetForTest();
      L10n.setTestLocale('zh-CN');
      expect(l10nParens('已截断'), '（已截断）');
      expect(l10nJoinNames(['a.dart', 'b.dart']), 'a.dart、b.dart');
      expect(fileRewindUndoneLabel(), '已撤销');

      L10n.setTestLocale('en-US');
      expect(l10nParens('truncated'), ' (truncated)');
      expect(l10nJoinNames(['a.dart', 'b.dart']), 'a.dart, b.dart');
      expect(fileRewindUndoneLabel(), 'Undone');
    });

    test('本批新增文案全部入英文词表', () {
      L10n.resetForTest();
      L10n.setTestLocale('en-US');
      L10n.collectMissing = true;
      const added = [
        '子智能体定义文件将被删除，不可恢复。',
        '刷新失败，显示的是之前加载的结果',
        '当前桌面端版本不支持「跟随主模型」（需 ZCode 4.1.2 及以上）',
        '结果未知：无法确认编辑是否已生效，请核对会话与文件',
        '新任务已创建，可重试或删除',
        '附件上传已中断',
      ];
      for (final s in added) {
        expect(tr(s), isNot(s), reason: '缺译：$s');
        expect(hasCjk(tr(s)), isFalse, reason: '英文模式残留中文：$s');
      }
      expect(L10n.missingTranslations, isEmpty);
    });
  });
}
