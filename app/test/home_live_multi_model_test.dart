import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/state/desktop_target.dart';
import 'package:zpocket/state/home_live_policy.dart';
import 'package:zpocket/state/link_phase.dart';
import 'package:zpocket/transport/z_transport.dart';
import 'package:zpocket/ui/task_home.dart';

AccountV2Profile _v2(
  String sid, {
  String accountId = 'acc-1',
  String label = '',
}) => AccountV2Profile(
  deviceSid: sid,
  deviceMid: 'mid-$sid',
  accountId: accountId,
  label: label.isEmpty ? sid : label,
  addedAt: DateTime(2026),
);

void main() {
  group('home_live_policy 同账号多电脑实时挑选与上限', () {
    test('仅挑同账号真正 online 的非当前 V2 电脑，离线与异账号全剔除且总上限为 3', () {
      expect(kMaxHomeLiveComputers, 3);
      final profiles = [
        _v2('sid-primary', label: 'MacStudio'),
        _v2('sid-online-1', label: 'OfficeWin'),
        _v2('sid-online-2', label: 'HomeLinux'),
        _v2('sid-online-3', label: 'LabMac'),
        _v2('sid-offline', label: 'SleepyPC'),
        _v2('sid-other-acc', accountId: 'acc-2', label: 'WorkAcc'),
      ];
      final overview = DesktopOverview(
        bySid: const {
          'sid-primary': DesktopTarget(
            kind: DesktopTargetKind.onlineBound,
            accountIds: ['acc-1'],
          ),
          'sid-online-1': DesktopTarget(
            kind: DesktopTargetKind.onlineBound,
            accountIds: ['acc-1'],
          ),
          'sid-online-2': DesktopTarget(
            kind: DesktopTargetKind.onlineBound,
            accountIds: ['acc-1'],
          ),
          'sid-online-3': DesktopTarget(
            kind: DesktopTargetKind.onlineBound,
            accountIds: ['acc-1'],
          ),
          'sid-offline': DesktopTarget(
            kind: DesktopTargetKind.offline,
            accountIds: [],
          ),
          'sid-other-acc': DesktopTarget(
            kind: DesktopTargetKind.onlineBound,
            accountIds: ['acc-2'],
          ),
        },
        complete: true,
        at: DateTime(2026),
      );

      final selected = selectHomeLiveSecondaryProfiles(
        profiles: profiles,
        activeSid: 'sid-primary',
        activeAccountId: 'acc-1',
        overview: overview,
        phaseOf: (p) =>
            p.deviceSid == 'sid-primary' ? LinkPhase.online : LinkPhase.offline,
        preferredSids: const {'sid-online-3'},
      );

      // 总上限 3 = 1 主控 + 最多 2 台副电脑；preferredSids 优先保留，
      // 离线与异账号严格不进精选池。
      expect(
        selected.map((p) => p.deviceSid).toList(),
        ['sid-online-3', 'sid-online-1'],
      );
    });

    test('computeHomeLiveActiveSids 随 showOtherComputers 开关收放，且不把离线标亮', () {
      final profiles = [
        _v2('sid-1', label: '家里'),
        _v2('sid-2', label: '公司'),
        _v2('sid-3', label: '离线机'),
      ];
      LinkPhase phaseOf(DeviceProfile p) => switch (p.deviceSid) {
        'sid-1' || 'sid-2' => LinkPhase.online,
        _ => LinkPhase.offline,
      };

      expect(
        computeHomeLiveActiveSids(
          showOtherComputers: false,
          profiles: profiles,
          activeProfile: profiles[0],
          phaseOf: phaseOf,
        ),
        {'sid-1'},
      );
      expect(
        computeHomeLiveActiveSids(
          showOtherComputers: true,
          profiles: profiles,
          activeProfile: profiles[0],
          phaseOf: phaseOf,
        ),
        {'sid-1', 'sid-2'},
      );
    });
  });

  group('prepareMultiComputerTaskHomeRows 多电脑汇总与碰撞隔离', () {
    test('同项目名 DemoApp 与同 taskId 跨电脑共存且保留各自电脑标签', () {
      final sources = [
        HomeComputerSource(
          deviceSid: 'sid-mac',
          deviceLabel: 'MacStudio',
          isPrimary: true,
          projects: const [
            {'id': 'p-1', 'name': 'DemoApp'},
          ],
          projectTasks: const [
            {
              'taskId': 'same-id',
              'projectId': 'p-1',
              'workspacePath': '/ws/mac/DemoApp',
            },
          ],
          workspaceTasks: const [
            {
              'taskId': 'same-id',
              'title': '主电脑修复登录',
              'projectId': 'p-1',
              'workspacePath': '/ws/mac/DemoApp',
              'updatedAt': 2000,
              'displayStatus': 'running',
            },
          ],
        ),
        HomeComputerSource(
          deviceSid: 'sid-win',
          deviceLabel: 'OfficeWin',
          isPrimary: false,
          projects: const [
            {'id': 'p-1', 'name': 'DemoApp'},
          ],
          projectTasks: const [
            {
              'taskId': 'same-id',
              'projectId': 'p-1',
              'workspacePath': r'D:\work\DemoApp',
            },
          ],
          workspaceTasks: const [
            {
              'taskId': 'same-id',
              'title': '副电脑优化构建',
              'projectId': 'p-1',
              'workspacePath': r'D:\work\DemoApp',
              'updatedAt': 3000,
              'displayStatus': 'completed',
            },
          ],
        ),
      ];

      final rows = prepareMultiComputerTaskHomeRows(sources);
      expect(rows.length, 2);
      expect(
        rows.map((r) => r['homeRowKey']).toSet(),
        {'sid-mac::same-id', 'sid-win::same-id'},
      );
      expect(rows[0]['deviceLabel'], 'OfficeWin');
      expect(rows[0]['isOtherComputer'], isTrue);
      expect(rows[1]['deviceLabel'], 'MacStudio');
      expect(rows[1]['isOtherComputer'], isFalse);

      final items = buildTaskHomeItems(
        rows: rows,
        mode: TaskHomeMode.projects,
        collapsedGroups: const {},
        now: DateTime(2026, 1, 2),
      );
      final groups = items
          .where((i) => i.kind == TaskHomeItemKind.group)
          .toList();
      expect(groups.length, 2, reason: '两台电脑同名 DemoApp 不应混成一个分组');
      expect(groups.map((g) => g.title), ['DemoApp', 'DemoApp']);
      expect(groups.map((g) => g.deviceLabel).toSet(), {'MacStudio', 'OfficeWin'});
      final keys = items.map((i) => i.key).toSet();
      expect(keys.length, items.length, reason: '所有分组与任务行 Key 必须严格唯一');
    });

    test('主电脑空任务时，副电脑实时任务仍可在全部模式正常呈现', () {
      final rows = prepareMultiComputerTaskHomeRows([
        const HomeComputerSource(
          deviceSid: 'sid-1',
          deviceLabel: '笔记本',
          isPrimary: true,
          projects: [],
          projectTasks: [],
          workspaceTasks: [],
        ),
        const HomeComputerSource(
          deviceSid: 'sid-2',
          deviceLabel: '台式机',
          isPrimary: false,
          projects: [
            {'id': 'p-sec', 'name': 'Backend'},
          ],
          projectTasks: [
            {
              'taskId': 't-sec',
              'projectId': 'p-sec',
              'workspacePath': '/srv/backend',
            },
          ],
          workspaceTasks: [
            {
              'taskId': 't-sec',
              'title': '跑全量单测',
              'projectId': 'p-sec',
              'workspacePath': '/srv/backend',
              'updatedAt': 5000,
              'displayStatus': 'completed',
            },
          ],
        ),
      ]);
      expect(rows.single['taskId'], 't-sec');
      expect(rows.single['deviceSid'], 'sid-2');
      expect(rows.single['deviceLabel'], '台式机');
      expect(rows.single['isOtherComputer'], isTrue);
    });
  });
}
