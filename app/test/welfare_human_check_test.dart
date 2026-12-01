import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/welfare_human_check.dart';

void main() {
  test('算术题生成器边界：覆盖四则、减法非负、除法整除且数值适合两秒口算', () {
    final ops = <String>{};
    for (var seed = 0; seed < 240; seed++) {
      final challenge = generateWelfareArithmeticChallenge(
        random: Random(seed),
      );
      ops.add(challenge.operatorSymbol);
      expect(
        challenge.answer,
        greaterThanOrEqualTo(0),
        reason: '所有题目答案必须非负: ${challenge.expression}',
      );
      switch (challenge.operatorSymbol) {
        case '+':
          expect(challenge.left, inInclusiveRange(2, 25));
          expect(challenge.right, inInclusiveRange(2, 25));
          expect(challenge.answer, challenge.left + challenge.right);
        case '-':
          expect(challenge.left, greaterThan(challenge.right));
          expect(challenge.right, inInclusiveRange(2, 19));
          expect(challenge.answer, inInclusiveRange(1, 25));
          expect(challenge.answer, challenge.left - challenge.right);
        case '×':
          expect(challenge.left, inInclusiveRange(2, 9));
          expect(challenge.right, inInclusiveRange(2, 9));
          expect(challenge.answer, challenge.left * challenge.right);
        case '÷':
          expect(challenge.right, inInclusiveRange(2, 9));
          expect(challenge.answer, inInclusiveRange(2, 9));
          expect(challenge.left % challenge.right, 0);
          expect(challenge.answer, challenge.left ~/ challenge.right);
        default:
          fail('未知运算符: ${challenge.operatorSymbol}');
      }
      expect(challenge.expression, contains('= ?'));
    }
    expect(ops, equals({'+', '-', '×', '÷'}));
  });

  test('答案校验仅接受精确非负整数（忽略首尾空白）', () {
    const challenge = WelfareArithmeticChallenge(
      left: 24,
      right: 6,
      operatorSymbol: '÷',
      answer: 4,
    );
    expect(challenge.expression, '24 ÷ 6 = ?');
    expect(challenge.verify('4'), isTrue);
    expect(challenge.verify(' 4 '), isTrue);
    expect(challenge.verify(''), isFalse);
    expect(challenge.verify('   '), isFalse);
    expect(challenge.verify('-4'), isFalse);
    expect(challenge.verify('4.0'), isFalse);
    expect(challenge.verify('4a'), isFalse);
    expect(challenge.verify('5'), isFalse);
  });

  test('换一题会避开当前算式', () {
    final first = generateWelfareArithmeticChallenge(random: Random(42));
    final next = generateWelfareArithmeticChallenge(
      random: Random(42),
      avoid: first,
    );
    expect(next.expression, isNot(first.expression));
  });
}
