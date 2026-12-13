import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/submission.dart';

/// 编辑重发的提交解析：显式类型与两种 Goal 场景，按官方新客户端语义。
void main() {
  group('新文本重新解析，不看原消息类型', () {
    test('普通文本与斜杠未知命令=sendText', () {
      expect(resolveEditedSubmission('请重新检查').kind, ReplacementInputKind.sendText);
      expect(resolveEditedSubmission('/unknown x').kind, ReplacementInputKind.sendText);
      expect(resolveEditedSubmission('/goaler').kind, ReplacementInputKind.sendText);
      expect(resolveEditedSubmission(' /goal 修复这个问题 ').kind,
          ReplacementInputKind.sendGoalCommand);
    });

    test('/compact 与 /compress 明确为 compact，不再靠旧客户端兼容分支', () {
      for (final text in ['/compact', ' /COMPACT ', '/compress']) {
        final result = resolveEditedSubmission(text);
        expect(result.kind, ReplacementInputKind.compact);
        expect(result.wireKind, 'compact');
      }
    });

    test('Goal 命令：新目标、替换目标、恢复目标', () {
      final created = resolveEditedSubmission('/goal 修复登录问题');
      expect(created.kind, ReplacementInputKind.sendGoalCommand);
      expect(created.objective, '修复登录问题');
      expect(created.wireKind, 'sendGoalCommand');

      final replaced = resolveEditedSubmission('/goal replace 新目标');
      expect(replaced.kind, ReplacementInputKind.sendGoalCommand);
      expect(replaced.objective, '新目标');

      final resumed = resolveEditedSubmission('/goal resume');
      expect(resumed.kind, ReplacementInputKind.resumeGoal);
      expect(resumed.wireKind, 'resumeGoal');

      expect(
        resolveEditedSubmission('/target 继续完成'),
        isA<ReplacementSubmission>().having(
          (s) => s.kind,
          'kind',
          ReplacementInputKind.sendGoalCommand,
        ),
      );
    });

    test('Goal 两种不得偷偷执行的形态在本地阻断', () {
      final pause = resolveEditedSubmission('/goal pause');
      expect(pause.kind, ReplacementInputKind.unsupportedGoal);
      expect(pause.wireKind, isNull);
      expect(replacementSubmissionBlockReason(pause), contains('不支持'));
      for (final command in ['/goal clear', '/goal show', '/goal']) {
        final parsed = resolveEditedSubmission(command);
        expect(
          parsed.kind == ReplacementInputKind.unsupportedGoal ||
              parsed.kind == ReplacementInputKind.emptyGoal,
          isTrue,
        );
        expect(replacementSubmissionBlockReason(parsed), isNotNull);
      }
    });

    test('Plan 模式下 Goal 新建与恢复都阻断；普通文本与压缩不阻断', () {
      expect(
        replacementSubmissionBlockReason(
          resolveEditedSubmission('/goal 新目标'),
          planEnabled: true,
        ),
        contains('Plan'),
      );
      expect(
        replacementSubmissionBlockReason(
          resolveEditedSubmission('/goal resume'),
          planEnabled: true,
        ),
        isNotNull,
      );
      expect(
        replacementSubmissionBlockReason(
          resolveEditedSubmission('普通文本'),
          planEnabled: true,
        ),
        isNull,
      );
      expect(
        replacementSubmissionBlockReason(
          resolveEditedSubmission('/compact'),
          planEnabled: true,
        ),
        isNull,
      );
    });

    test('有附件／上下文时按文本，不把 /compact 当维护命令', () {
      expect(
        resolveReplacementSubmission('/compact', attachmentCount: 1).kind,
        ReplacementInputKind.sendText,
      );
      expect(
        resolveReplacementSubmission('/goal pause', contextAttachmentCount: 1).kind,
        ReplacementInputKind.sendText,
      );
      expect(
        resolveReplacementSubmission('/compact', attachmentCount: 0).kind,
        ReplacementInputKind.compact,
      );
    });
  });
}
