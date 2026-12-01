import 'dart:math';

/// 防脚本手动确认的简单整数算术口算题（welfare-center-and-notify）。
///
/// 保证两位数以内友好口算、减法结果非负、除法必整除且除数/商均 ≥2，
/// 避免出现烦人的小数或负号输入。
class WelfareArithmeticChallenge {
  const WelfareArithmeticChallenge({
    required this.left,
    required this.right,
    required this.operatorSymbol,
    required this.answer,
  });

  final int left;
  final int right;
  final String operatorSymbol;
  final int answer;

  String get expression => '$left $operatorSymbol $right = ?';

  /// 校验用户输入（仅接受精确非负整数串，忽略首尾空白）。
  bool verify(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty || !RegExp(r'^\d+$').hasMatch(trimmed)) {
      return false;
    }
    return int.tryParse(trimmed) == answer;
  }
}

/// 生成一道两位内简单整数四则口算题；[avoid] 非空时尽量避开相同算式。
WelfareArithmeticChallenge generateWelfareArithmeticChallenge({
  Random? random,
  WelfareArithmeticChallenge? avoid,
}) {
  final rng = random ?? Random.secure();
  for (var attempt = 0; attempt < 8; attempt++) {
    final candidate = _drawChallenge(rng);
    if (avoid == null || candidate.expression != avoid.expression) {
      return candidate;
    }
  }
  return _drawChallenge(rng);
}

WelfareArithmeticChallenge _drawChallenge(Random rng) {
  switch (rng.nextInt(4)) {
    case 0:
      final left = 2 + rng.nextInt(24);
      final right = 2 + rng.nextInt(24);
      return WelfareArithmeticChallenge(
        left: left,
        right: right,
        operatorSymbol: '+',
        answer: left + right,
      );
    case 1:
      final answer = 1 + rng.nextInt(25);
      final right = 2 + rng.nextInt(18);
      return WelfareArithmeticChallenge(
        left: right + answer,
        right: right,
        operatorSymbol: '-',
        answer: answer,
      );
    case 2:
      final left = 2 + rng.nextInt(8);
      final right = 2 + rng.nextInt(8);
      return WelfareArithmeticChallenge(
        left: left,
        right: right,
        operatorSymbol: '×',
        answer: left * right,
      );
    default:
      final right = 2 + rng.nextInt(8);
      final answer = 2 + rng.nextInt(8);
      return WelfareArithmeticChallenge(
        left: right * answer,
        right: right,
        operatorSymbol: '÷',
        answer: answer,
      );
  }
}
