// 子智能体名称规则（对齐官方桌面 4.2.0）。
//
// 官方依据（参考源码快照）：
// - 界面（packages/ui/src/settings/SubagentsSection.tsx:96-98、959-981）：名称
//   同时是 Markdown 文件名与运行时调用标识；字符错误在输入时实时显示，长度
//   错误在提交过一次后显示；没有错误时输入框下常驻规则提示。
// - 服务层（packages/services/src/subagents/subagentsService.ts:841-868）：
//   先 trim，长度 3–50、字符 `/^[a-zA-Z0-9-]+$/`；保留名比较两边都转小写
//   （内置 general-purpose、Explore——此前大小写敏感，explore／EXPLORE 能
//   写出与内置撞标识的档案，4.2.0 起拒）。
// 手机端多一步：保存前本地预检保留名，省掉一次注定被拒的服务端往返；服务端
// 仍可能因别处的保留名拒绝，那条错误原文是英文，这里一并换成人话。

const kSubagentNameMinLength = 3;
const kSubagentNameMaxLength = 50;

final RegExp _kSubagentNamePattern = RegExp(r'^[a-zA-Z0-9-]+$');

/// 内置子智能体名（存小写；比较时两边转小写）。
const Set<String> kBuiltInSubagentNamesLowercase = {
  'general-purpose',
  'explore',
};

/// 名称输入框下常驻的规则提示（官方 forms.validation.agentNameHint）。
const kSubagentNameHint = '只能用英文字母、数字和连字符（-），3–50 个字符';

enum SubagentNameProblem { characters, length, reserved }

/// 输入过程中的错误：只有字符规则实时显示（官方 nameCharactersInvalid——
/// 有输入且不合规才算，空着不报）。
SubagentNameProblem? subagentNameLiveProblem(String raw) {
  final name = raw.trim();
  if (name.isNotEmpty && !_kSubagentNamePattern.hasMatch(name)) {
    return SubagentNameProblem.characters;
  }
  return null;
}

/// 提交时的全部校验，顺序同官方服务层：长度 → 字符 → 保留名。
SubagentNameProblem? subagentNameSubmitProblem(String raw) {
  final name = raw.trim();
  if (name.length < kSubagentNameMinLength ||
      name.length > kSubagentNameMaxLength) {
    return SubagentNameProblem.length;
  }
  if (!_kSubagentNamePattern.hasMatch(name)) {
    return SubagentNameProblem.characters;
  }
  if (kBuiltInSubagentNamesLowercase.contains(name.toLowerCase())) {
    return SubagentNameProblem.reserved;
  }
  return null;
}

/// 错误文案（中文源串，显示处过 tr）。字符／长度两条取官方
/// settings.subagents.form.validation.nameCharacters／nameLength；保留名带上
/// 用户刚输入的那个名字。
String subagentNameProblemText(
  SubagentNameProblem problem, {
  String name = '',
}) {
  switch (problem) {
    case SubagentNameProblem.characters:
      return '不支持中文、空格、下划线等字符，只能用英文字母、数字和连字符（-）';
    case SubagentNameProblem.length:
      return '长度必须在 3 到 50 个字符之间';
    case SubagentNameProblem.reserved:
      return '名称「$name」是内置子智能体的名称，请换一个';
  }
}

/// 保存失败的提示：服务端的名称校验错误（英文原文）换成人话，其余保留
/// 「保存失败：原因」。
String subagentSaveFailureText(Object error) {
  final text = '$error';
  final reserved = RegExp(
    r'Agent name "([\s\S]*)" is reserved',
  ).firstMatch(text);
  if (reserved != null) {
    return subagentNameProblemText(
      SubagentNameProblem.reserved,
      name: reserved.group(1)!,
    );
  }
  if (text.contains('Name must be between')) {
    return subagentNameProblemText(SubagentNameProblem.length);
  }
  if (text.contains('Name can only contain')) {
    return subagentNameProblemText(SubagentNameProblem.characters);
  }
  return '保存失败：$error';
}
