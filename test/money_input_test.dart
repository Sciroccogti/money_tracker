import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/money_input.dart';

void main() {
  group('parseAmountCents', () {
    test('整数、一位小数、两位小数都换算为整数分', () {
      expect(parseAmountCents('12'), 1200);
      expect(parseAmountCents('12.5'), 1250);
      expect(parseAmountCents('12.34'), 1234);
      expect(parseAmountCents('19.99'), 1999);
      expect(parseAmountCents('0.29'), 29);
      expect(parseAmountCents('0.1'), 10);
      expect(parseAmountCents('0.01'), 1);
      expect(parseAmountCents('.5'), 50);
      expect(parseAmountCents('1.'), 100);
      expect(parseAmountCents(' 12.34 '), 1234);
    });

    test('0 和 0.00 语法合法但返回 0，交给调用方拒绝', () {
      expect(parseAmountCents('0'), 0);
      expect(parseAmountCents('0.0'), 0);
      expect(parseAmountCents('0.00'), 0);
      expect(parseAmountCents('000'), 0);
    });

    test('关键回归：2.675 不再被浮点误差变成 267 分', () {
      // 旧实现 (double.tryParse('2.675') * 100).round() == 267，少 1 分；
      // 新实现把三位小数视为非法输入，而不是悄悄舍入错。
      expect(parseAmountCents('2.675'), isNull);
      expect(parseAmountCents('2.67'), 267);
    });

    test('拒绝空值、非数字、负数、多个小数点、超过两位小数', () {
      for (final String input in <String>[
        '',
        '   ',
        '.',
        '-1',
        '-0.01',
        '1.234',
        '1.2.3',
        '1e3',
        'abc',
        '12,34',
        '¥12',
        '1 2',
        '+1',
      ]) {
        expect(parseAmountCents(input), isNull, reason: 'input: "$input"');
      }
      expect(parseAmountCents(null), isNull);
    });

    test('支持全角数字与全角小数点', () {
      expect(parseAmountCents('１２.３４'), 1234);
      expect(parseAmountCents('１２３'), 12300);
      expect(parseAmountCents('1。5'), 150);
    });

    test('上限：9,999,999,999.99 元可输入，再大拒绝', () {
      expect(parseAmountCents('9999999999.99'), kMaxAmountCents);
      expect(parseAmountCents('10000000000'), isNull);
      expect(parseAmountCents('99999999999.99'), isNull);
      expect(parseAmountCents('9999999999.999'), isNull);
    });
  });

  group('centsToAmountText', () {
    test('整数分 → 两位小数文本', () {
      expect(centsToAmountText(0), '0.00');
      expect(centsToAmountText(1), '0.01');
      expect(centsToAmountText(5), '0.05');
      expect(centsToAmountText(99), '0.99');
      expect(centsToAmountText(100), '1.00');
      expect(centsToAmountText(1234), '12.34');
      expect(centsToAmountText(1250), '12.50');
      expect(centsToAmountText(kMaxAmountCents), '9999999999.99');
    });

    test('负数（仅用于展示，账单金额不会为负）', () {
      expect(centsToAmountText(-1), '-0.01');
      expect(centsToAmountText(-1234), '-12.34');
    });
  });

  group('AmountTextInputFormatter', () {
    const AmountTextInputFormatter formatter = AmountTextInputFormatter();
    const TextEditingValue empty = TextEditingValue(text: '');
    TextEditingValue value(String text) => TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );

    test('接受合法输入', () {
      for (final String text in <String>['1', '12.3', '12.34', '.5', '9999999999.99']) {
        expect(formatter.formatEditUpdate(empty, value(text)).text, text);
      }
    });

    test('拒绝超过两位小数、非数字、超过 10 位整数，并保留旧值', () {
      final TextEditingValue oldValue = value('12.3');
      for (final String text in <String>['12.345', 'abc', '1e3', '-1', '12345678901', '1.2.3']) {
        expect(formatter.formatEditUpdate(oldValue, value(text)).text, '12.3',
            reason: 'input: "$text"');
      }
    });

    test('允许清空', () {
      expect(formatter.formatEditUpdate(value('12'), empty).text, '');
    });
  });

  group('parseSignedAmountCents / SignedAmountTextInputFormatter', () {
    test('允许正负号，负数用于期初余额', () {
      expect(parseSignedAmountCents('-5000.25'), -500025);
      expect(parseSignedAmountCents('+12.3'), 1230);
      expect(parseSignedAmountCents('12.34'), 1234);
      expect(parseSignedAmountCents('0'), 0);
      expect(parseSignedAmountCents('-0.01'), -1);
      expect(parseSignedAmountCents('-.5'), -50);
    });

    test('空值、非法格式、超限返回 null，不会悄悄变 0', () {
      expect(parseSignedAmountCents(''), isNull);
      expect(parseSignedAmountCents('   '), isNull);
      expect(parseSignedAmountCents('-'), isNull);
      expect(parseSignedAmountCents('--1'), isNull);
      expect(parseSignedAmountCents('-2.675'), isNull);
      expect(parseSignedAmountCents('abc'), isNull);
      expect(parseSignedAmountCents('10000000000'), isNull);
      expect(parseSignedAmountCents('-10000000000'), isNull);
      expect(parseSignedAmountCents('-9999999999.99'), -kMaxAmountCents);
    });

    test('带符号输入框格式化', () {
      const SignedAmountTextInputFormatter formatter =
          SignedAmountTextInputFormatter();
      const TextEditingValue empty = TextEditingValue(text: '');
      TextEditingValue value(String text) => TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          );
      for (final String text in <String>['-12.34', '+12.3', '0', '-.5']) {
        expect(formatter.formatEditUpdate(empty, value(text)).text, text);
      }
      final TextEditingValue oldValue = value('-12.3');
      for (final String text in <String>['-12.345', 'abc', '--1', '-12345678901']) {
        expect(formatter.formatEditUpdate(oldValue, value(text)).text, '-12.3',
            reason: 'input: "$text"');
      }
    });
  });
}
