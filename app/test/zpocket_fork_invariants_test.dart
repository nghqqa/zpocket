// ZPocket Fork 独有能力与防上游合并覆盖回归契约套件（第二阶段工程防线）。
//
// 每次合并上游（zcode-pocket）或进行跨版本迭代后必须 100% 通过：
// 1. 通知栏审批快捷动作门闩：hasActiveApprovals 随审批通知入栏/取消/接管准确翻转
// 2. UiPrefs 按键并行装载：ZPocket 独有键与上游新键共存零错位、单键异常不拖垮全局
// 3. AppState 销毁后 notifyListeners 安全兜底，不抛 ChangeNotifier 断言
// 4. 双通道更新源契约（nghqqa.cn 自建 + GitHub Releases）不被上游覆写
// 5. v1.12.0+ ZPocket 独有特性契约：系统分享接收、脱敏诊断日志、工作区图片直读校验
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/diagnostic_log.dart';
import 'package:zpocket/core/incoming_share.dart';
import 'package:zpocket/core/update_check.dart';
import 'package:zpocket/notify/notification_service.dart';
import 'package:zpocket/state/app_state.dart';
import 'package:zpocket/state/notify_core.dart';
import 'package:zpocket/state/ui_prefs.dart';
import 'package:zpocket/ui/workspace_image_preview_page.dart';

class _InvariantSecureStorage extends FlutterSecureStorage {
  _InvariantSecureStorage({
    Map<String, String>? initial,
    this.failingKeys = const {},
  }) : data = Map<String, String>.from(initial ?? const {});

  final Map<String, String> data;
  final Set<String> failingKeys;

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (failingKeys.contains(key)) {
      throw StateError('simulated storage read failure for $key');
    }
    return data[key];
  }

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

class _InvariantNotifyBackend implements NotificationBackend {
  _InvariantNotifyBackend({this.active = const []});

  final List<NotifyActiveEntry> active;
  final List<int> cancelled = <int>[];

  @override
  Future<bool> initialize() async => true;

  @override
  void setTapHandler(void Function(NotifyTapPayload payload)? handler) {}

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
    List<NotifyNotificationAction>? actions,
  }) async {}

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
  group('Fork 契约 1：通知栏审批快捷动作门闩 hasActiveApprovals', () {
    test('仅审批通知在栏时返回 true，取消或清过时后恢复 false', () async {
      final service = NotificationService(backend: _InvariantNotifyBackend());
      await service.init();
      expect(service.hasActiveApprovals, isFalse);

      // 非审批通知（tasks）不应触发审批快捷动作轮询。
      await service.post(
        const NotifyEvent(
          channel: NotifyChannel.tasks,
          kind: NotifyEventKind.taskCompleted,
          deviceSid: 'd1',
          taskId: 'task-1',
          title: '任务完成',
          atMs: 1000,
        ),
      );
      expect(service.hasActiveApprovals, isFalse);

      // 审批通知入栏后必须返回 true（回归：曾因 Record 元组漏 .$2 恒为 false）。
      await service.post(
        const NotifyEvent(
          channel: NotifyChannel.approvals,
          kind: NotifyEventKind.approvalPending,
          deviceSid: 'd1',
          taskId: 'session-approval-1',
          title: '需要审批',
          atMs: 2000,
          interactionId: 'int-1',
        ),
      );
      expect(service.hasActiveApprovals, isTrue);

      // 审批快捷动作受理后取消该会话审批通知，门闩回落 false。
      await service.cancelApprovalForSession('session-approval-1');
      expect(service.hasActiveApprovals, isFalse);
    });

    test('冷启动接管通知栏遗留审批条目后 hasActiveApprovals 为 true', () async {
      final service = NotificationService(
        backend: _InvariantNotifyBackend(
          active: const [
            NotifyActiveEntry(
              id: 1010,
              channelId: NotificationService.channelApprovals,
              payload:
                  '{"sid":"d1","task":"legacy-approval","kind":"approvalPending","at":1700000000000}',
            ),
          ],
        ),
      );
      await service.init();
      expect(service.hasActiveApprovals, isTrue);

      await service.cancelApprovalForSession('legacy-approval');
      expect(service.hasActiveApprovals, isFalse);
    });
  });

  group('Fork 契约 2：UiPrefs 按键装载防合并错位与状态一致性', () {
    test('ZPocket 独有键与上游新键并行装载零错位', () async {
      final storage = _InvariantSecureStorage(
        initial: {
          'ui.updateInAppEnabled': 'false',
          'ui.updateLastCheckAt': '1767225600000',
          'ui.updateSource': 'github',
          'ui.appLockMode': 'pin',
          'ui.appLockPinMaterial': jsonEncode({
            'salt': 'deadbeef',
            'hash': 'cafebabe',
          }),
          'ui.taskHeadsUp': 'true',
          'ui.qrPreviewMode': 'preview',
          'ui.lastSeenWhatsNewVersion': '1.12.1',
          'ui.notifyWelfare': 'false',
          'ui.welfareEnabled': 'true',
        },
      );
      final prefs = UiPrefs(storage: storage);
      await prefs.load();

      expect(prefs.isLoaded, isTrue);
      expect(prefs.loaded, isTrue);
      expect(prefs.updateInAppEnabled, isFalse);
      expect(prefs.updateLastCheckAt, 1767225600000);
      expect(prefs.updateSource, 'github');
      expect(prefs.appLockModeRaw, 'pin');
      expect(prefs.appLockPinSalt, 'deadbeef');
      expect(prefs.appLockPinHash, 'cafebabe');
      expect(prefs.taskHeadsUp, isTrue);
      expect(prefs.qrPreviewMode, 'preview');
      expect(prefs.lastSeenWhatsNewVersion, '1.12.1');
      expect(prefs.notifyWelfare, isFalse);
      expect(prefs.welfareEnabled, isTrue);
    });

    test('单键存储读取异常仅回落该键，不影响应用锁与更新源等其余偏好', () async {
      final storage = _InvariantSecureStorage(
        initial: {
          'ui.appLockMode': 'system',
          'ui.updateSource': 'selfhost',
          'ui.welfareEnabled': 'true',
        },
        failingKeys: const {'ui.lastModel', 'ui.officialQuotaCache'},
      );
      final prefs = UiPrefs(storage: storage);
      await prefs.load();

      expect(prefs.isLoaded, isTrue);
      expect(prefs.lastModel, isNull);
      expect(prefs.appLockModeRaw, 'system');
      expect(prefs.updateSource, 'selfhost');
      expect(prefs.welfareEnabled, isTrue);
    });

    test('debugMarkLoadedForTest 同步更新 loaded 与 isLoaded', () {
      final prefs = UiPrefs(storage: _InvariantSecureStorage());
      expect(prefs.loaded, isFalse);
      expect(prefs.isLoaded, isFalse);

      prefs.debugMarkLoadedForTest();
      expect(prefs.loaded, isTrue);
      expect(prefs.isLoaded, isTrue);
    });
  });

  group('Fork 契约 3：AppState dispose 后 notifyListeners 不抛断言', () {
    test('已销毁的 AppState 再次 notifyListeners 静默忽略', () {
      final app = AppState(
        uiPrefs: UiPrefs(storage: _InvariantSecureStorage()),
      );
      var notifications = 0;
      app.addListener(() => notifications++);
      app.notifyListeners();
      expect(notifications, 1);

      app.dispose();
      expect(() => app.notifyListeners(), returnsNormally);
      expect(notifications, 1);
    });
  });

  group('Fork 契约 4：双通道更新源不被上游覆写', () {
    test('自建清单地址与三态更新源解析符合 ZPocket 发布契约', () async {
      expect(kUpdateManifestUrl, 'https://nghqqa.cn/updates/manifest.json');
      expect(
        await resolveUpdateSource(kUpdateSourceSelfHost),
        kUpdateManifestUrl,
      );
      expect(await resolveUpdateSource(kUpdateSourceGitHub), 'github');

      // auto 模式测速择优：自建更快选清单，GitHub 更快选 github。
      final pickSelfHost = await resolveUpdateSource(
        kUpdateSourceAuto,
        probe: (url) async => url == kUpdateManifestUrl ? 40 : 180,
      );
      expect(pickSelfHost, kUpdateManifestUrl);

      final pickGitHub = await resolveUpdateSource(
        kUpdateSourceAuto,
        probe: (url) async => url == kUpdateManifestUrl ? 350 : 60,
      );
      expect(pickGitHub, 'github');
    });
  });

  group('Fork 契约 5：系统分享、脱敏诊断日志与工作区图片预览边界', () {
    test('系统分享载荷受应用锁门控且安全裁剪路径与上限', () {
      expect(
        canConsumeIncomingShare(loaded: true, appLocked: true),
        isFalse,
      );
      expect(
        canConsumeIncomingShare(loaded: true, appLocked: false),
        isTrue,
      );
      expect(
        appendSharedDraftText('已有草稿', '新分享链接'),
        '已有草稿\n新分享链接',
      );

      final payload = IncomingSharePayload.fromRaw({
        'subject': '标题',
        'text': '正文内容',
        'files': [
          for (var i = 0; i < kIncomingShareMaxFiles + 2; i++)
            {
              'path': '/cache/shared_inbox/f-$i.png',
              'name': '../evil/$i.png',
              'mime': 'image/png',
              'size': 1024,
            },
          {
            'path': '/cache/shared_inbox/too-big.bin',
            'name': 'huge.bin',
            'mime': 'application/octet-stream',
            'size': kIncomingShareMaxFileBytes + 1,
          },
        ],
      });
      expect(payload, isNotNull);
      expect(payload!.files.length, kIncomingShareMaxFiles);
      expect(payload.droppedCount, 2);
      expect(payload.oversizedCount, 1);
      expect(payload.files.first.name, isNot(contains('..')));
      expect(payload.files.first.name, isNot(contains('/')));
    });

    test('诊断日志导出强制脱敏敏感凭据与本机路径', () {
      final buffer = DiagnosticLogBuffer(maxEntries: 10);
      buffer.record(
        'Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjMifQ.sig123456 '
        'email=dev@example.com path=C:\\Users\\alice\\secret.txt',
      );
      final exported = buffer.exportText(
        header: const DiagnosticHeaderInfo(appVersion: '1.12.1'),
      );
      expect(exported, isNot(contains('eyJhbGci')));
      expect(exported, isNot(contains('dev@example.com')));
      expect(exported, isNot(contains('alice')));
      expect(
        redactDiagnosticLine('api_key=sk-1234567890abcdef12345678'),
        isNot(contains('sk-1234567890')),
      );
    });

    test('工作区图片直读按扩展名与魔数双重校验', () {
      expect(kWorkspaceImagePreviewMaxBytes, 16 * 1024 * 1024);
      expect(looksLikeImageFile('diagrams/arch.png'), isTrue);
      expect(looksLikeImageFile('docs/readme.md'), isFalse);
      // 合法 PNG 魔数通过，纯文本伪装成 .png 拒绝。
      expect(
        isValidRasterImageBytes(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
        isTrue,
      );
      expect(
        isValidRasterImageBytes(utf8.encode('<html>not an image</html>')),
        isFalse,
      );
    });
  });
}
