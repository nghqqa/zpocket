import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/notify/notification_service.dart';
import 'package:zpocket/state/welfare_notify_ledger.dart';

class _FakeBackend implements NotificationBackend {
  _FakeBackend({this.active = const []});

  final List<NotifyActiveEntry> active;
  final List<({int id, String title, String body, String channel, String payload})>
      shown = [];
  final List<int> cancelled = [];
  bool allowShow = true;
  void Function(NotifyTapPayload payload)? _tapHandler;

  @override
  Future<bool> initialize() async => true;

  @override
  void setTapHandler(void Function(NotifyTapPayload payload)? handler) {
    _tapHandler = handler;
  }

  void simulateTap(String rawPayload) {
    final p = NotifyTapPayload.decode(rawPayload);
    if (p != null) _tapHandler?.call(p);
  }

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<bool?> checkPermission() async => true;

  @override
  Future<void> show(
    int id,
    String title,
    String body,
    String channel,
    String payload, {
    List<NotifyNotificationAction> actions = const [],
  }) async {
    if (!allowShow) throw StateError('blocked');
    shown.add((
      id: id,
      title: title,
      body: body,
      channel: channel,
      payload: payload,
    ));
  }

  @override
  Future<void> cancel(int id) async {
    cancelled.add(id);
  }

  @override
  Future<void> cancelAll() async {}

  @override
  Future<List<NotifyActiveEntry>> activeNotifications() async => active;

  @override
  Future<String?> launchPayload() async => null;
}

void main() {
  test('台账键长度前缀编码无歧义', () {
    expect(
      welfareLedgerKey('a', 'b:c'),
      isNot(welfareLedgerKey('a:b', 'c')),
    );
  });

  test('台账重启持久化、4h 冷却、夜间免打扰与 3 次上限', () async {
    final dir = await Directory.systemTemp.createTemp('welfare_ledger_test_');
    final store = WelfareNotifyStore(dir);
    WelfareNotifyStore? reloaded;
    addTearDown(() async {
      await store.close();
      await reloaded?.close();
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    await store.load();
    const acc = WelfareClaimableCandidate(
      accountId: 'acc-1',
      accountDisplayName: '工作账号',
      campaignId: 'cmp-flash',
      campaignTitle: '周末 GLM-5.3-Flash 3亿额度',
    );

    // 1) 白天 10:00 首次发现可领 -> 第 1 次推送
    final t1 = DateTime(2026, 12, 1, 10, 0);
    final d1 = decideWelfareNotify(
      candidates: const [acc],
      store: store,
      now: t1,
      allAccountsCheckedCleanly: true,
    );
    expect(d1.shouldPost, isTrue);
    expect(d1.notifiedItems, hasLength(1));
    expect(d1.body, contains('工作账号'));
    expect(d1.body, contains('周末 GLM-5.3-Flash 3亿额度'));
    store.recordNotified(d1.notifiedItems, t1.millisecondsSinceEpoch);
    await store.flush();

    // 重建 store 验证磁盘持久化（防重启重炸）
    reloaded = WelfareNotifyStore(dir);
    await reloaded.load();
    final reloadedStore = reloaded;
    final recAfter1 = reloadedStore.recordFor('acc-1', 'cmp-flash');
    expect(recAfter1, isNotNull);
    expect(recAfter1!.notifyCount, 1);
    expect(recAfter1.firstSeenAt, t1.millisecondsSinceEpoch);
    expect(recAfter1.lastNotifiedAt, t1.millisecondsSinceEpoch);

    // 2) 3h59m 后（13:59）冷却未满 -> 不推
    final dTooSoon = decideWelfareNotify(
      candidates: const [acc],
      store: reloadedStore,
      now: DateTime(2026, 12, 1, 13, 59),
      allAccountsCheckedCleanly: true,
    );
    expect(dTooSoon.shouldPost, isFalse);

    // 3) 4h01m 后（14:01）白天可推第 2 次
    final t2 = DateTime(2026, 12, 1, 14, 1);
    final d2 = decideWelfareNotify(
      candidates: const [acc],
      store: reloadedStore,
      now: t2,
      allAccountsCheckedCleanly: true,
    );
    expect(d2.shouldPost, isTrue);
    reloadedStore.recordNotified(d2.notifiedItems, t2.millisecondsSinceEpoch);

    // 4) 23:30 已满 4 小时，但属夜间免打扰（23:00-07:59）-> 抑制复推
    final dQuiet = decideWelfareNotify(
      candidates: const [acc],
      store: reloadedStore,
      now: DateTime(2026, 12, 1, 23, 30),
      allAccountsCheckedCleanly: true,
    );
    expect(dQuiet.shouldPost, isFalse);

    // 5) 次日 08:30 离开免打扰 -> 第 3 次推送
    final t3 = DateTime(2026, 12, 2, 8, 30);
    final d3 = decideWelfareNotify(
      candidates: const [acc],
      store: reloadedStore,
      now: t3,
      allAccountsCheckedCleanly: true,
    );
    expect(d3.shouldPost, isTrue);
    reloadedStore.recordNotified(d3.notifiedItems, t3.millisecondsSinceEpoch);
    expect(reloadedStore.recordFor('acc-1', 'cmp-flash')!.notifyCount, 3);

    // 6) 次日 14:00 即使已过冷却且为白天，达 3 次上限永不再推
    final dCapped = decideWelfareNotify(
      candidates: const [acc],
      store: reloadedStore,
      now: DateTime(2026, 12, 2, 14, 0),
      allAccountsCheckedCleanly: true,
    );
    expect(dCapped.shouldPost, isFalse);
    expect(dCapped.shouldCancelStale, isFalse);
  });

  test('领取或忽略立即停止推送，撤销忽略恢复，多账号合并为 1 条汇总通知', () async {
    final dir = await Directory.systemTemp.createTemp('welfare_multi_test_');
    final store = WelfareNotifyStore(dir);
    addTearDown(() async {
      await store.close();
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    await store.load();
    const acc1 = WelfareClaimableCandidate(
      accountId: 'a1',
      accountDisplayName: '号一',
      campaignId: 'c1',
      campaignTitle: '活动一',
    );
    const acc2 = WelfareClaimableCandidate(
      accountId: 'a2',
      accountDisplayName: '号二',
      campaignId: 'c2',
      campaignTitle: '活动二',
    );

    final t = DateTime(2026, 12, 1, 11, 0);
    final multi = decideWelfareNotify(
      candidates: const [acc1, acc2],
      store: store,
      now: t,
      allAccountsCheckedCleanly: true,
    );
    expect(multi.shouldPost, isTrue);
    expect(multi.notifiedItems, hasLength(2));
    expect(multi.title, contains('2'));

    // 分别标记领取与忽略后，全部停止推送且要求清理通知栏
    store.markClaimed('a1', 'c1', t.millisecondsSinceEpoch);
    store.markDismissed('a2', 'c2', t.millisecondsSinceEpoch);
    final noneLeft = decideWelfareNotify(
      candidates: const [acc1, acc2],
      store: store,
      now: t.add(const Duration(hours: 5)),
      allAccountsCheckedCleanly: true,
    );
    expect(noneLeft.shouldPost, isFalse);
    expect(noneLeft.shouldCancelStale, isTrue);

    // 撤销忽略后仅号二恢复可推
    store.unmarkDismissed('a2', 'c2');
    final restored = decideWelfareNotify(
      candidates: const [acc1, acc2],
      store: store,
      now: t.add(const Duration(hours: 6)),
      allAccountsCheckedCleanly: true,
    );
    expect(restored.shouldPost, isTrue);
    expect(restored.notifiedItems.map((e) => e.accountId), ['a2']);

    // 删除账号清台账
    store.removeAccount('a2');
    expect(store.recordFor('a2', 'c2'), isNull);
  });

  test('NotificationService 福利通道、固定 id、payload 与防误清', () async {
    final backend = _FakeBackend(active: [
      const NotifyActiveEntry(id: 900, channelId: 'welfare'),
      const NotifyActiveEntry(id: 1005, channelId: 'tasks'),
    ]);
    final svc = NotificationService(backend: backend);
    await svc.init();
    // 冷启动孤儿清理：tasks(1005) 清掉，welfare(900) 保留
    expect(backend.cancelled, equals([1005]));

    const payload = NotifyTapPayload.welfare(atMs: 123456);
    final roundtrip = NotifyTapPayload.decode(payload.encode());
    expect(roundtrip, isNotNull);
    expect(roundtrip!.isWelfare, isTrue);
    expect(roundtrip.atMs, 123456);

    NotifyTapPayload? tapped;
    svc.onTap = (p) => tapped = p;
    final posted = await svc.postWelfare(
      title: '官方福利待领取',
      body: '号一 · 活动一',
      atMs: 777,
    );
    expect(posted, isTrue);
    expect(backend.shown.single.id, NotificationService.welfareNotificationId);
    expect(NotificationService.welfareNotificationId, 900);
    expect(backend.shown.single.channel, NotificationService.channelWelfare);

    backend.simulateTap(backend.shown.single.payload);
    expect(tapped?.isWelfare, isTrue);

    // clearStale 不得误清福利通知（900）
    await svc.clearStale(stillPendingTaskIds: const {});
    expect(backend.cancelled, isNot(contains(900)));

    await svc.cancelWelfare();
    expect(backend.cancelled, contains(900));
  });
}
