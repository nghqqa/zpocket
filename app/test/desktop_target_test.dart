// 桌面目标解析：解析规则（纯函数）、档案改指、
// 注册表编排。行为级红绿（真连接栈×假中继）见
// desktop_target_behavior_test.dart；本文件是冻结栈＋内存仓库的确定性用例。
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/state/account_store.dart';
import 'package:zpocket/state/computer_stack.dart';
import 'package:zpocket/state/desktop_target.dart';
import 'package:zpocket/state/device_stack_registry.dart';
import 'package:zpocket/state/link_phase.dart';
import 'package:zpocket/state/profile_store.dart';
import 'package:zpocket/transport/connection_params.dart';
import 'package:zpocket/transport/relay_client.dart';
import 'package:zpocket/transport/relay_v2.dart';
import 'package:zpocket/transport/z_transport.dart';

AccountV2Profile _profile(
  String sid, {
  String accountId = 'acc-a',
  String? mid = 'mid-home',
  String label = '家里',
}) => AccountV2Profile(
  deviceSid: sid,
  deviceMid: mid,
  accountId: accountId,
  label: label,
  addedAt: DateTime(2026),
);

RelayV2Device _device(
  String sid, {
  String mid = 'mid-home',
  bool online = true,
  String? name = 'DESKTOP-HOME',
}) => RelayV2Device(
  deviceSid: sid,
  deviceMid: mid,
  online: online,
  meta: name == null ? const {} : {'name': name},
);

AccountDeviceList _list(String accountId, List<RelayV2Device> devices) =>
    (accountId: accountId, devices: devices);

Future<bool> _until(bool Function() cond) async {
  final deadline = DateTime.now().add(const Duration(seconds: 3));
  while (DateTime.now().isBefore(deadline)) {
    if (cond()) return true;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  return cond();
}

// ---------------------------------------------------------------- 解析规则

void _resolutionRules() {
  group('resolveDesktopTarget（纯函数）', () {
    test('同 MID 只在另一账号下唯一在线＝电脑端换了账号', () {
      final t = resolveDesktopTarget(
        profile: _profile('sid-old'),
        boundAccountId: 'acc-a',
        lists: [
          _list('acc-a', [_device('sid-old', online: false)]),
          _list('acc-b', [_device('sid-new')]),
        ],
        complete: true,
        accountLabels: const {'acc-a': '示例账号甲', 'acc-b': '公司号'},
      );
      expect(t?.kind, DesktopTargetKind.movedToAccount);
      expect(t?.accountId, 'acc-b');
      expect(t?.accountLabel, '公司号');
      expect(t?.deviceSid, 'sid-new');
      expect(t?.deviceName, 'DESKTOP-HOME');
    });

    test('绑定账号下同 MID 唯一在线但 SID 变了＝桌面重新注册', () {
      final t = resolveDesktopTarget(
        profile: _profile('sid-old'),
        boundAccountId: 'acc-a',
        lists: [
          _list('acc-a', [
            _device('sid-old', online: false),
            _device('sid-new'),
          ]),
        ],
        complete: true,
      );
      expect(t?.kind, DesktopTargetKind.reregistered);
      expect(t?.accountId, 'acc-a');
      expect(t?.deviceSid, 'sid-new');
    });

    test('别的机器在线不算（MID 不同）', () {
      final t = resolveDesktopTarget(
        profile: _profile('sid-old'),
        boundAccountId: 'acc-a',
        lists: [
          _list('acc-a', [_device('sid-other', mid: 'mid-company')]),
        ],
        complete: true,
      );
      expect(t?.kind, DesktopTargetKind.offline);
    });

    test('同 MID 多个在线连接（同账号多开／跨账号）＝需用户选择', () {
      final sameAccount = resolveDesktopTarget(
        profile: _profile('sid-old'),
        boundAccountId: 'acc-a',
        lists: [
          _list('acc-a', [_device('sid-1'), _device('sid-2')]),
        ],
        complete: true,
      );
      expect(sameAccount?.kind, DesktopTargetKind.ambiguous);
      expect(sameAccount?.accountIds, ['acc-a']);
      expect(sameAccount?.deviceSid, isNull, reason: '不替用户挑');

      final acrossAccounts = resolveDesktopTarget(
        profile: _profile('sid-old'),
        boundAccountId: 'acc-a',
        lists: [
          _list('acc-b', [_device('sid-1')]),
          _list('acc-c', [_device('sid-2')]),
        ],
        complete: true,
      );
      expect(acrossAccounts?.kind, DesktopTargetKind.ambiguous);
      expect(acrossAccounts?.accountIds, ['acc-b', 'acc-c']);
      expect(acrossAccounts?.accountId, 'acc-b', reason: '建议打开解析顺序里第一个账号的列表');
    });

    test('所有账号下都不在线＝电脑端没开', () {
      final t = resolveDesktopTarget(
        profile: _profile('sid-old'),
        boundAccountId: 'acc-a',
        lists: [
          _list('acc-a', [_device('sid-old', online: false)]),
          _list('acc-b', []),
        ],
        complete: true,
      );
      expect(t?.kind, DesktopTargetKind.offline);
      expect(t?.accountIds, isEmpty);
    });

    test('目标自己在线＝瞬态，不下结论（哪怕别的账号也有这台机器）', () {
      final t = resolveDesktopTarget(
        profile: _profile('sid-old'),
        boundAccountId: 'acc-a',
        lists: [
          _list('acc-a', [_device('sid-old')]),
          _list('acc-b', [_device('sid-new')]),
        ],
        complete: true,
      );
      expect(t, isNull);
    });

    test('查不全／查不到／没有机器码＝不下结论，绝不误报「不在线」', () {
      final incomplete = resolveDesktopTarget(
        profile: _profile('sid-old'),
        boundAccountId: 'acc-a',
        lists: [
          _list('acc-a', [_device('sid-old', online: false)]),
        ], // acc-b 拉取失败
        complete: false,
      );
      expect(incomplete, isNull);

      expect(
        resolveDesktopTarget(
          profile: _profile('sid-old'),
          boundAccountId: 'acc-a',
          lists: const [],
          complete: true,
        ),
        isNull,
        reason: '一份清单都没取到',
      );
      expect(
        resolveDesktopTarget(
          profile: _profile('sid-old', mid: null),
          boundAccountId: 'acc-a',
          lists: [_list('acc-a', [_device('sid-new')])],
          complete: true,
        ),
        isNull,
        reason: '无机器码认不出同一台机器',
      );
    });

    test('账号未绑定的旧档案：以当前账号为准，命中即同账号重新注册', () {
      final unbound = AccountV2Profile(
        deviceSid: 'sid-old',
        deviceMid: 'mid-home',
        label: '家里',
        addedAt: DateTime(2026),
      );
      expect(unbound.accountId, isNull, reason: '前置：未绑定');
      final t = resolveDesktopTarget(
        profile: unbound,
        boundAccountId: 'acc-b',
        lists: [_list('acc-b', [_device('sid-new')])],
        complete: true,
      );
      expect(t?.kind, DesktopTargetKind.reregistered);
      expect(t?.accountId, 'acc-b');
    });
  });
}

// ------------------------------------------------------------ 档案与存储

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

void _profileAndStore() {
  group('档案改指', () {
    test('AccountV2Profile.retarget：标签/备注/添加时间/工作区记忆随档案走，失效清除', () {
      final old = AccountV2Profile(
        deviceSid: 'sid-old',
        deviceMid: 'mid-home',
        deviceName: 'OLD-NAME',
        appVersion: '3.16.2',
        accountId: 'acc-a',
        label: '家里',
        addedAt: DateTime(2026, 1, 2),
        invalid: true,
        lastWorkspaceKey: 'ws-1',
      );
      final next = old.retarget(
        deviceSid: 'sid-new',
        accountId: 'acc-b',
        deviceName: 'DESKTOP-HOME',
      );
      expect(next.deviceSid, 'sid-new');
      expect(next.accountId, 'acc-b');
      expect(next.deviceName, 'DESKTOP-HOME');
      expect(next.deviceMid, 'mid-home');
      expect(next.appVersion, '3.16.2');
      expect(next.label, '家里');
      expect(next.addedAt, old.addedAt);
      expect(next.lastWorkspaceKey, 'ws-1');
      expect(next.invalid, isFalse);
      // 不传的维度保持原值。
      final keep = old.retarget(deviceSid: 'sid-x');
      expect(keep.accountId, 'acc-a');
      expect(keep.deviceName, 'OLD-NAME');
    });
  });
}

// ---------------------------------------------------------------- 注册表

class _MemoryProfiles extends ProfileStore {
  _MemoryProfiles(this.items);
  List<DeviceProfile> items;
  String? active;
  int retargetWrites = 0;

  @override
  Future<({List<DeviceProfile> profiles, int skipped})>
  listProfilesDetailed() async => (profiles: List.of(items), skipped: 0);

  @override
  Future<DeviceProfile> upsertProfile(DeviceProfile profile) async {
    items = [
      for (final p in items)
        if (p.deviceSid != profile.deviceSid) p,
      profile,
    ];
    return profile;
  }

  @override
  Future<void> updateProfile(DeviceProfile profile) async {
    items = [
      for (final p in items)
        if (p.deviceSid == profile.deviceSid) profile else p,
    ];
  }

  @override
  Future<DeviceProfile> retargetProfile(
    String oldDeviceSid,
    DeviceProfile profile,
  ) async {
    retargetWrites++;
    items = [
      for (final p in items)
        if (p.deviceSid != oldDeviceSid && p.deviceSid != profile.deviceSid) p,
      profile,
    ];
    if (active == oldDeviceSid) active = profile.deviceSid;
    return profile;
  }

  @override
  Future<void> removeProfile(String deviceSid) async {
    items = items.where((p) => p.deviceSid != deviceSid).toList();
    if (active == deviceSid) active = null;
  }

  @override
  Future<String?> activeDeviceSid() async => active;

  @override
  Future<void> setActiveDeviceSid(String? deviceSid) async {
    active = deviceSid;
  }
}

class _FakeAccounts extends AccountStore {
  List<StoredAccount> accounts = const [
    StoredAccount(id: 'acc-a', provider: 'bigmodel', label: '示例账号甲'),
    StoredAccount(id: 'acc-b', provider: 'zai'),
  ];
  String? lastUsed = 'acc-b';

  @override
  Future<List<StoredAccount>> listAccounts() async => accounts;

  @override
  Future<String?> get lastUsedAccountId async => lastUsed;

  @override
  Future<String?> readJwtFor(String? accountId) async =>
      'jwt-${accountId ?? lastUsed}';
}

class _FrozenStack extends ComputerStack {
  _FrozenStack(DeviceProfile profile)
    : super(profile: profile, onLog: (_) {}, onFailure: (_, _) {});
  LinkPhase status = LinkPhase.waitingDesktop;
  int startCalls = 0;
  int disposeCalls = 0;

  @override
  LinkPhase computeStatus() => status;

  @override
  Future<void> start() async {
    startCalls++;
  }

  @override
  Future<void> pokeOrResume() async {}

  @override
  Future<void> resumeTasksIndexFromBackground() async {}

  @override
  Future<void> demote() async {}

  @override
  Future<void> disposeStack() async {
    disposeCalls++;
  }
}

class _Harness {
  _Harness(
    List<DeviceProfile> profiles, {
    Map<String, List<RelayV2Device>>? devices,
    Set<String> failingAccounts = const {},
    Duration probeDelay = const Duration(days: 1),
  }) : store = _MemoryProfiles(profiles) {
    registry = DeviceStackRegistry(
      store: store,
      accountStore: accounts,
      cacheProvider: () => null,
      notifyCoordinatorProvider: () => null,
      phaseProvider: () => phase,
      onLog: logs.add,
      onNotify: () => notifyCount++,
      onStackChanged: () {},
      onPersistProfile: store.updateProfile,
      onRemoveDeviceData: (sid) async => removedDeviceData.add(sid),
      deviceListProvider: (accountId) async {
        listFetches.add(accountId);
        if (failingAccounts.contains(accountId)) {
          throw const RelayV2AuthRequired();
        }
        return devices?[accountId] ?? const [];
      },
      targetProbeDelay: probeDelay,
      stackFactory: (profile, onFailure) {
        final stack = _FrozenStack(profile);
        created.add(stack);
        return stack;
      },
    );
    registry.profiles = List.of(profiles);
  }

  final _MemoryProfiles store;
  final accounts = _FakeAccounts();
  final created = <_FrozenStack>[];
  final removedDeviceData = <String>[];
  final listFetches = <String>[];
  final logs = <String>[];
  late final DeviceStackRegistry registry;
  LinkPhase phase = LinkPhase.waitingDesktop;
  int notifyCount = 0;
}

/// 事故现场：活跃档案「家里」绑 acc-a、指向已离线的 sid-old；桌面端换到
/// acc-b 后以同一机器码重新注册为 sid-new 并在线。
_Harness _movedHarness({bool desktopSwitchedAccount = true}) => _Harness(
  [_profile('sid-old')],
  devices: {
    'acc-a': [_device('sid-old', online: false)],
    'acc-b': [
      _device('sid-new', online: desktopSwitchedAccount),
    ],
  },
);

void _registry() {
  group('注册表编排', () {
    test('电脑端换账号：只落诊断不动档案，点一下才改指', () async {
      final h = _movedHarness();
      await h.registry.activate(_profile('sid-old'));
      final old = h.created.single;

      final target = await h.registry.resolveActiveDesktopTarget();

      expect(target?.kind, DesktopTargetKind.movedToAccount);
      expect(h.registry.lastRelayFailReason, 'desktop-moved');
      expect(h.store.items.single.deviceSid, 'sid-old', reason: '改绑须用户确认');
      expect(h.created, hasLength(1));
      expect(h.removedDeviceData, isEmpty);

      expect(await h.registry.reconnectActiveDesktopToTarget(), isTrue);
      final after = h.store.items.single;
      expect(h.store.items, hasLength(1), reason: '同一台电脑只留一个档案');
      expect(after.deviceSid, 'sid-new');
      expect((after as AccountV2Profile).accountId, 'acc-b');
      expect(after.label, '家里');
      expect(old.disposeCalls, 1, reason: '旧 SID 的栈拆除');
      expect(h.created, hasLength(2));
      expect(h.created.last.startCalls, 1, reason: '新目标立即建栈连接');
      expect(
        (h.created.last.profile as AccountV2Profile).accountId,
        'acc-b',
        reason: '新栈以新账号凭据连接',
      );
      expect(h.removedDeviceData, ['sid-old'], reason: '跨账号：旧账号的缓存/草稿/排队不得闪进新账号');
      expect(
        await _until(() => h.store.active == 'sid-new'),
        isTrue,
        reason: '持久活跃指针跟着新 SID 走',
      );
      expect(h.registry.desktopTarget, isNull);
      expect(h.registry.lastRelayFailReason, isNull);
      h.registry.dispose();
    });

    test('桌面同账号重新注册：解析即自动改指，账号不变、不清数据', () async {
      final h = _Harness(
        [_profile('sid-old')],
        devices: {
          'acc-a': [
            _device('sid-old', online: false),
            _device('sid-new'),
          ],
        },
      );
      await h.registry.activate(_profile('sid-old'));

      final target = await h.registry.resolveActiveDesktopTarget();

      expect(target?.kind, DesktopTargetKind.reregistered);
      final after = h.store.items.single;
      expect(after.deviceSid, 'sid-new', reason: '官方语义：同 MID 唯一在线 SID 直接接上');
      expect((after as AccountV2Profile).accountId, 'acc-a');
      expect(after.label, '家里');
      expect(h.removedDeviceData, isEmpty, reason: '同账号：旧 SID 的草稿/排队留在盘上');
      expect(h.created.last.startCalls, 1);
      expect(h.registry.desktopTarget, isNull, reason: '改指后结论清空');
      h.registry.dispose();
    });

    test('确实不在线／多个在线连接：只落结论，改指入口不给走', () async {
      final offline = _Harness(
        [_profile('sid-old')],
        devices: {
          'acc-a': [_device('sid-old', online: false)],
        },
      );
      await offline.registry.activate(_profile('sid-old'));
      expect(
        (await offline.registry.resolveActiveDesktopTarget())?.kind,
        DesktopTargetKind.offline,
      );
      expect(await offline.registry.reconnectActiveDesktopToTarget(), isFalse);
      expect(offline.store.items.single.deviceSid, 'sid-old');
      expect(offline.created, hasLength(1));
      expect(offline.registry.lastRelayFailReason, isNull, reason: '「不在线」不改写失败原因');
      offline.registry.dispose();

      final ambiguous = _Harness(
        [_profile('sid-old')],
        devices: {
          'acc-a': [_device('sid-old', online: false)],
          'acc-b': [_device('sid-1'), _device('sid-2')],
        },
      );
      await ambiguous.registry.activate(_profile('sid-old'));
      final t = await ambiguous.registry.resolveActiveDesktopTarget();
      expect(t?.kind, DesktopTargetKind.ambiguous);
      expect(t?.accountId, 'acc-b');
      expect(await ambiguous.registry.reconnectActiveDesktopToTarget(), isFalse);
      expect(ambiguous.registry.lastRelayFailReason, 'desktop-ambiguous');
      expect(ambiguous.store.items.single.deviceSid, 'sid-old');
      ambiguous.registry.dispose();
    });

    test('某账号清单拉不到：不下「不在线」的结论', () async {
      final h = _Harness(
        [_profile('sid-old')],
        devices: {'acc-a': [_device('sid-old', online: false)]},
        failingAccounts: {'acc-b'}, // 该账号凭据过期（401）——查不到不等于没有
      );
      await h.registry.activate(_profile('sid-old'));
      await h.registry.resolveActiveDesktopTarget();
      // acc-b 凭据过期（401）——查不到不等于没有。
      expect(h.registry.desktopTarget, isNull);
      expect(h.listFetches, ['acc-a', 'acc-b']);
      h.registry.dispose();
    });

    test('概览记下清单没取到的账号：缺谁一目了然，不用把整份概览作废', () async {
      final h = _Harness(
        [_profile('sid-old')],
        devices: {'acc-a': [_device('sid-old', online: false)]},
        failingAccounts: {'acc-b'},
      );
      final overview = await h.registry.desktopOverview(force: true);
      expect(overview.complete, isFalse);
      expect(overview.missingAccountIds, {'acc-b'});
      // 缺的是 acc-b：这台机器可能正挂在 acc-b 下，不能下「不在线」的结论。
      expect(overview.bySid['sid-old'], isNull);

      final whole = _Harness(
        [_profile('sid-old')],
        devices: {'acc-a': [_device('sid-old', online: false)]},
      );
      final complete = await whole.registry.desktopOverview(force: true);
      expect(complete.complete, isTrue);
      expect(complete.missingAccountIds, isEmpty);
      expect(complete.bySid['sid-old']?.kind, DesktopTargetKind.offline);
      h.registry.dispose();
      whole.registry.dispose();
    });

    test('节流：8 秒内的自动解析不重复拉清单，用户点刷新不受限', () async {
      final h = _movedHarness();
      await h.registry.activate(_profile('sid-old'));
      await h.registry.resolveActiveDesktopTarget();
      final afterFirst = h.listFetches.length;
      expect(afterFirst, 2, reason: '绑定账号＋当前账号各一次');

      await h.registry.resolveActiveDesktopTarget();
      expect(h.listFetches.length, afterFirst, reason: '自动触发（每次失败事件）不放大请求');

      await h.registry.resolveActiveDesktopTarget(force: true);
      expect(h.listFetches.length, afterFirst + 2, reason: '用户点「刷新」立即重查');
      h.registry.dispose();
    });

    test('目标自己在线：查绑定账号一份即止，不下结论', () async {
      final h = _Harness(
        [_profile('sid-old')],
        devices: {'acc-a': [_device('sid-old')]},
      );
      await h.registry.activate(_profile('sid-old'));
      expect(await h.registry.resolveActiveDesktopTarget(), isNull);
      expect(h.listFetches, ['acc-a'], reason: '中继马上会配上，不必查别的账号');
      h.registry.dispose();
    });

    test('进入等待态 5 秒后主动探测；回到在线清结论', () async {
      final h = _Harness(
        [_profile('sid-old')],
        devices: {
          'acc-a': [_device('sid-old', online: false)],
          'acc-b': [_device('sid-new')],
        },
        probeDelay: const Duration(milliseconds: 30),
      );
      await h.registry.activate(_profile('sid-old'));
      final stack = h.created.single;

      // 栈通知 → AppState 汇合点转调：排一次探测。
      h.registry.onActiveStackChanged();
      expect(h.listFetches, isEmpty, reason: '不是同步拉');
      expect(
        await _until(() => h.registry.desktopTarget != null),
        isTrue,
        reason: '等待态持续超过探测时点后应自动解析',
      );
      expect(h.registry.desktopTarget?.kind, DesktopTargetKind.movedToAccount);
      expect(h.listFetches.length, 2);

      // 回到在线：结论作废，探测定时器撤掉。
      stack.status = LinkPhase.online;
      h.registry.onActiveStackChanged();
      expect(h.registry.desktopTarget, isNull);

      // 不在等待态时不探测。
      h.registry.onActiveStackChanged();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(h.listFetches.length, 2);
      h.registry.dispose();
    });

    test('非活跃栈的等待超时不触发解析', () async {
      final h = _Harness([_profile('sid-a'), _profile('sid-b')]);
      await h.registry.activate(_profile('sid-a'));
      await h.registry.onStackFailure(
        _FrozenStack(_profile('sid-b')),
        const RelayFailure('desktop-disconnected', '桌面端不在线'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(h.listFetches, isEmpty);
      h.registry.dispose();
    });

    test('活跃栈的等待超时事件触发解析', () async {
      final h = _movedHarness();
      await h.registry.activate(_profile('sid-old'));
      await h.registry.onStackFailure(
        h.created.single,
        const RelayFailure('desktop-disconnected', '桌面端不在线'),
      );
      expect(
        await _until(() => h.registry.lastRelayFailReason == 'desktop-moved'),
        isTrue,
      );
      h.registry.dispose();
    });

    test('切走再切回（2 分钟回捞窗）：补一次解析把目标找回来', () async {
      final h = _Harness(
        [_profile('sid-old'), _profile('sid-co', mid: 'mid-co')],
        devices: {
          'acc-a': [
            _device('sid-old', online: false),
            _device('sid-co', mid: 'mid-co'),
          ],
          'acc-b': [_device('sid-new')],
        },
      );
      await h.registry.activate(_profile('sid-old'));
      await h.registry.resolveActiveDesktopTarget();
      expect(h.registry.desktopTarget?.kind, DesktopTargetKind.movedToAccount);

      final fetchesBefore = h.listFetches.length;
      await h.registry.activate(_profile('sid-co', mid: 'mid-co'));
      expect(h.registry.desktopTarget, isNull, reason: '切到另一台电脑时不带走上一台的结论');
      await h.registry.activate(_profile('sid-old'));

      expect(
        await _until(() => h.registry.desktopTarget != null),
        isTrue,
        reason: '回捞窗内只恢复了失败原因，目标明细要重新解析',
      );
      expect(h.registry.desktopTarget?.deviceSid, 'sid-new');
      expect(h.listFetches.length, fetchesBefore + 2);
      h.registry.dispose();
    });
  });

  group('配对页再次选中同一台机器（同 MID 去重）', () {
    test('同账号：原档案改指到新 SID，标签保留，不并排多一条', () async {
      final h = _Harness([_profile('sid-old')]);
      await h.registry.addV2Profile(
        CompanionV2Params(
          deviceSid: 'sid-new',
          deviceMid: 'mid-home',
          deviceName: 'DESKTOP-HOME',
        ),
        accountId: 'acc-a',
      );
      expect(h.store.items, hasLength(1));
      final after = h.store.items.single;
      expect(after.deviceSid, 'sid-new');
      expect(after.label, '家里');
      expect((after as AccountV2Profile).deviceName, 'DESKTOP-HOME');
      expect(h.registry.activeSid, 'sid-new');
      expect(h.created.single.startCalls, 1);
      h.registry.dispose();
    });

    test('换账号：须确认（AccountRebindRequired），确认后带着新 SID 改指', () async {
      final h = _Harness([_profile('sid-old')]);
      const params = CompanionV2Params(
        deviceSid: 'sid-new',
        deviceMid: 'mid-home',
      );
      await expectLater(
        h.registry.addV2Profile(params, accountId: 'acc-b'),
        throwsA(
          isA<AccountRebindRequired>()
              .having((e) => e.fromAccountId, 'from', 'acc-a')
              .having((e) => e.toAccountId, 'to', 'acc-b')
              .having((e) => e.deviceLabel, 'label', '家里'),
        ),
      );
      expect(h.store.items.single.deviceSid, 'sid-old', reason: '未确认不动');

      await h.registry.addV2Profile(params, accountId: 'acc-b', forceRebind: true);
      final after = h.store.items.single as AccountV2Profile;
      expect(h.store.items, hasLength(1));
      expect(after.deviceSid, 'sid-new');
      expect(after.accountId, 'acc-b');
      expect(after.label, '家里');
      expect(h.removedDeviceData, ['sid-old']);
      h.registry.dispose();
    });

    test('没有机器码的旧档案：认不出同一台机器，照旧新增', () async {
      final h = _Harness([_profile('sid-old', mid: null)]);
      await h.registry.addV2Profile(
        CompanionV2Params(deviceSid: 'sid-new', deviceMid: 'mid-home'),
        accountId: 'acc-a',
      );
      expect(h.store.items, hasLength(2));
      expect(h.store.retargetWrites, 0);
      h.registry.dispose();
    });

    test('无机器码的档案在等待态也不解析（认不出就不猜）', () async {
      final h = _Harness(
        [_profile('sid-old', mid: null)],
        devices: {'acc-b': [_device('sid-new')]},
      );
      await h.registry.activate(_profile('sid-old', mid: null));
      expect(await h.registry.resolveActiveDesktopTarget(force: true), isNull);
      expect(h.listFetches, isEmpty);
      // 真机上「横幅不变」时至少能从日志看出是这一类。
      expect(
        h.logs.where((l) => l.contains('没有机器码')).length,
        1,
        reason: '同节流：8 秒内的自动触发不重复刷',
      );
      await h.registry.resolveActiveDesktopTarget();
      expect(h.logs.where((l) => l.contains('没有机器码')).length, 1);
      h.registry.dispose();
    });
  });
}

void main() {
  _resolutionRules();
  _profileAndStore();
  _registry();

  group('ProfileStore.retargetProfile（真实档案仓库＋内存加密存储）', () {
    test('旧 SID 条目原子换成新目标，活跃指针跟随，其余档案不动', () async {
      final store = ProfileStore(storage: _MemStorage());
      final other = _profile('sid-co', mid: 'mid-co', label: '公司');
      await store.upsertProfile(_profile('sid-old'));
      await store.upsertProfile(other);
      await store.setActiveDeviceSid('sid-old');

      final merged = await store.retargetProfile(
        'sid-old',
        _profile('sid-old').retarget(
          deviceSid: 'sid-new',
          accountId: 'acc-b',
          deviceName: 'DESKTOP-HOME',
        ),
      );

      expect(merged.deviceSid, 'sid-new');
      expect(merged.invalid, isFalse);
      final profiles = await store.listProfiles();
      expect(profiles.map((p) => p.deviceSid), unorderedEquals(['sid-new', 'sid-co']));
      final home = profiles.firstWhere((p) => p.deviceSid == 'sid-new');
      expect((home as AccountV2Profile).accountId, 'acc-b');
      expect(home.label, '家里');
      expect(home.deviceMid, 'mid-home');
      expect(await store.activeDeviceSid(), 'sid-new', reason: '冷启动直接落回这台电脑');
    });

    test('旧档案不存在时等同新增；新 SID 已被占用时以新目标覆盖', () async {
      final store = ProfileStore(storage: _MemStorage());
      await store.upsertProfile(_profile('sid-new', label: '重复项'));
      await store.retargetProfile('sid-missing', _profile('sid-new'));
      final profiles = await store.listProfiles();
      expect(profiles, hasLength(1));
      expect(profiles.single.label, '家里');
    });
  });

  group('云端在线设备发现（account-wiring-6）', () {
    test('discoverOnlineDesktops：只收 online=true 未配对设备，严禁暴露离线历史记录', () {
      final discovered = discoverOnlineDesktops(
        profiles: [
          _profile('sid-paired', accountId: 'acc-a', mid: 'mid-paired'),
        ],
        lists: [
          _list('acc-a', [
            _device('sid-paired', mid: 'mid-paired', online: true),
            _device('sid-paired-new', mid: 'mid-paired', online: true, name: '同机新SID'),
            _device('sid-offline-hist', mid: 'mid-hist', online: false, name: '旧离线电脑'),
            const RelayV2Device(
              deviceSid: 'sid-cloud-1',
              deviceMid: 'mid-cloud-1',
              online: true,
              meta: {'name': '工作室Mac', 'platform': 'darwin'},
            ),
          ]),
          _list('acc-b', [
            _device('sid-offline-b', mid: 'mid-off-b', online: false, name: '离线B'),
            const RelayV2Device(
              deviceSid: 'sid-cloud-2',
              deviceMid: 'mid-cloud-2',
              online: true,
              meta: {'name': '测试机', 'platform': 'win32'},
            ),
          ]),
        ],
      );
      expect(discovered.map((d) => d.deviceSid), ['sid-cloud-1', 'sid-cloud-2']);
      expect(discovered.first.displayName, '工作室Mac');
      expect(discovered.first.platform, 'darwin');
      expect(discovered.last.accountId, 'acc-b');
    });

    test('DeviceStackRegistry.desktopOverview：写入 discoveredOnline 并在新增档案后清缓存', () async {
      final devices = <String, List<RelayV2Device>>{
        'acc-a': [
          _device('sid-a', mid: 'mid-a', online: true, name: '家里'),
          const RelayV2Device(
            deviceSid: 'sid-new-online',
            deviceMid: 'mid-new-online',
            online: true,
            meta: {'name': '云端新电脑', 'platform': 'linux'},
          ),
          _device('sid-old-offline', mid: 'mid-old-offline', online: false, name: '历史离线'),
        ],
      };
      final h = _Harness(
        [_profile('sid-a', accountId: 'acc-a', mid: 'mid-a')],
        devices: devices,
      );
      final overview = await h.registry.desktopOverview();
      expect(overview.discoveredOnline, hasLength(1));
      expect(overview.discoveredOnline.single.deviceSid, 'sid-new-online');
      expect(overview.discoveredOnline.single.displayName, '云端新电脑');

      // 配对加入后缓存失效，再次拉取不再重复出现在 discoveredOnline。
      await h.registry.addV2Profile(
        const CompanionV2Params(
          deviceSid: 'sid-new-online',
          deviceMid: 'mid-new-online',
          deviceName: '云端新电脑',
        ),
        accountId: 'acc-a',
      );
      final after = await h.registry.desktopOverview();
      expect(after.discoveredOnline, isEmpty);
      h.registry.dispose();
    });
  });
}
