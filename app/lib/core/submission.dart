// 编辑重发的提交类型（官方桌面 4.2.0 `replacementKind`）。
//
// 官方 `resolveReplacementSubmission`：旧客户端不带该字段时，编辑成
// `/compact` 会执行压缩，原消息是 Goal 命令时新文本会整体变成新目标。
// 新客户端按**新文本**重新解析并显式声明类型，与旧消息类型无关。
// 这里复刻官方 `parseV4VisibleSlashCommand`／`resolveConversationSubmission`
// 的判定，避免手机再次踩中这两种旧客户端兼容分支。

enum ReplacementInputKind {
  sendText,
  sendGoalCommand,
  compact,
  resumeGoal,
  createSelectionSideSession,
  emptyGoal,
  unsupportedGoal,
}

class ReplacementSubmission {
  final ReplacementInputKind kind;
  final String displayText;
  final String? objective;
  final String? unsupportedAction;

  const ReplacementSubmission(
    this.kind,
    this.displayText, {
    this.objective,
    this.unsupportedAction,
  });

  /// wire 枚举值；本地阻断类型没有 wire 值，发送前必须拦截。
  String? get wireKind => switch (kind) {
    ReplacementInputKind.sendText => 'sendText',
    ReplacementInputKind.sendGoalCommand => 'sendGoalCommand',
    ReplacementInputKind.compact => 'compact',
    ReplacementInputKind.resumeGoal => 'resumeGoal',
    ReplacementInputKind.createSelectionSideSession =>
      'createSelectionSideSession',
    ReplacementInputKind.emptyGoal ||
    ReplacementInputKind.unsupportedGoal => null,
  };
}

final RegExp _slashCommand = RegExp(r'^/([^\s]+)(?:\s+([\s\S]*))?$');

/// 官方 parseV4VisibleSlashCommand：有附件或上下文引用时不解析为命令。
ReplacementSubmission resolveReplacementSubmission(
  String text, {
  int attachmentCount = 0,
  int contextAttachmentCount = 0,
}) {
  final displayText = text.trim();
  if (attachmentCount > 0 || contextAttachmentCount > 0) {
    return ReplacementSubmission(ReplacementInputKind.sendText, displayText);
  }
  final match = _slashCommand.firstMatch(displayText);
  if (match == null) {
    return ReplacementSubmission(ReplacementInputKind.sendText, displayText);
  }
  final command = (match.group(1) ?? '').toLowerCase();
  final args = (match.group(2) ?? '').trim();
  if (command == 'compact' || command == 'compress') {
    return ReplacementSubmission(ReplacementInputKind.compact, displayText);
  }
  if (command != 'goal' && command != 'target') {
    return ReplacementSubmission(ReplacementInputKind.sendText, displayText);
  }
  if (args.isEmpty) {
    return ReplacementSubmission(ReplacementInputKind.emptyGoal, displayText);
  }
  final action = args.split(RegExp(r'\s+')).first.toLowerCase();
  if (action == 'resume') {
    return ReplacementSubmission(ReplacementInputKind.resumeGoal, displayText);
  }
  if (action == 'pause' || action == 'clear' || action == 'show') {
    return ReplacementSubmission(
      ReplacementInputKind.unsupportedGoal,
      displayText,
      unsupportedAction: action,
    );
  }
  final objective = action == 'replace'
      ? args.replaceFirst(RegExp(r'^replace\s*', caseSensitive: false), '').trim()
      : args;
  if (objective.isEmpty) {
    return ReplacementSubmission(ReplacementInputKind.emptyGoal, displayText);
  }
  return ReplacementSubmission(
    ReplacementInputKind.sendGoalCommand,
    displayText,
    objective: objective,
  );
}

/// 手机编辑器没有附件编辑入口：沿用原消息的附件／引用数量参与判定。
ReplacementSubmission resolveEditedSubmission(
  String text, {
  int attachmentCount = 0,
  int contextAttachmentCount = 0,
}) => resolveReplacementSubmission(
  text,
  attachmentCount: attachmentCount,
  contextAttachmentCount: contextAttachmentCount,
);

/// 本地阻断文案；null=可发。Goal 在 Plan 模式下也不允许（官方同口径）。
String? replacementSubmissionBlockReason(
  ReplacementSubmission submission, {
  bool planEnabled = false,
}) {
  switch (submission.kind) {
    case ReplacementInputKind.emptyGoal:
      return '请在 /goal 后输入目标内容。';
    case ReplacementInputKind.unsupportedGoal:
      return '此处不支持该 Goal 命令，请使用 /goal <目标> 或 /goal resume。';
    case ReplacementInputKind.sendGoalCommand:
    case ReplacementInputKind.resumeGoal:
      return planEnabled ? 'Goal 无法在 Plan 模式下使用，请切换模式。' : null;
    case ReplacementInputKind.sendText:
    case ReplacementInputKind.compact:
    case ReplacementInputKind.createSelectionSideSession:
      return null;
  }
}
