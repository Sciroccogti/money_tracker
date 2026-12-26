/*
 * @file money_input.dart
 * @brief 金额文本 ↔ 整数「分」的转换。全程不经过 double，避免 2.675 这类浮点误差。
 * @date 2026-12-26
 */

import 'package:flutter/services.dart';

/// 单笔金额上限：9,999,999,999.99 元。
/// 再大既没有记账意义，也能保证 `元 × 100` 不溢出 64 位整数。
const int kMaxAmountCents = 999999999999;

/// 金额最多 10 位整数（不超过 [kMaxAmountCents]）+ 小数点后 2 位。
final RegExp _amountPattern = RegExp(r'^(\d{0,10})(?:\.(\d{0,2}))?$');

/// 把全角数字、全角小数点换成半角，方便中文输入法/粘贴。
String _normalizeAmountText(String input) {
  final StringBuffer buffer = StringBuffer();
  for (final int rune in input.runes) {
    if (rune >= 0xFF10 && rune <= 0xFF19) {
      buffer.writeCharCode(rune - 0xFF10 + 0x30);
    } else if (rune == 0xFF0E || rune == 0x3002) {
      buffer.write('.');
    } else if (rune == 0xFF0D) {
      buffer.write('-');
    } else if (rune == 0xFF0B) {
      buffer.write('+');
    } else {
      buffer.writeCharCode(rune);
    }
  }
  return buffer.toString();
}

/// 把用户输入的「元」解析成整数「分」。
///
/// 合法格式：最多 10 位整数、最多 2 位小数（如 `12`、`12.5`、`.5`、`１２.３４`）。
/// 语法合法但为 0 时返回 0，由调用方决定是否接受；格式不对或超过上限返回 null。
int? parseAmountCents(String? input) {
  final String text = _normalizeAmountText((input ?? '').trim());
  final RegExpMatch? match = _amountPattern.firstMatch(text);
  if (match == null) {
    return null;
  }
  final String whole = match.group(1) ?? '';
  final String fraction = match.group(2) ?? '';
  if (whole.isEmpty && fraction.isEmpty) {
    return null;
  }
  final int yuan = whole.isEmpty ? 0 : int.parse(whole);
  final int cents = fraction.isEmpty ? 0 : int.parse(fraction.padRight(2, '0'));
  final int total = yuan * 100 + cents;
  if (total > kMaxAmountCents) {
    return null;
  }
  return total;
}

/// 带符号的金额解析：用于账户期初余额（信用卡等负债可以填负数）。
/// 允许前导 `-` 或 `+`；空字符串返回 null（由调用方决定是否当作 0）。
int? parseSignedAmountCents(String? input) {
  final String text = _normalizeAmountText((input ?? '').trim());
  if (text.isEmpty) {
    return null;
  }
  bool negative = false;
  String magnitude = text;
  final String first = text[0];
  if (first == '-' || first == '+') {
    negative = first == '-';
    magnitude = text.substring(1);
  }
  final int? cents = parseAmountCents(magnitude);
  if (cents == null) {
    return null;
  }
  return negative ? -cents : cents;
}

/// 整数「分」→ 不带千分位的「元」文本，用于回填输入框和 CSV。
String centsToAmountText(int cents) {
  final int abs = cents.abs();
  final String sign = cents < 0 ? '-' : '';
  return '$sign${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
}

/// 输入框格式化：只允许合法的金额输入（不合法就保留旧值）。
class AmountTextInputFormatter extends TextInputFormatter {
  const AmountTextInputFormatter();

  static final RegExp _allowed = RegExp(r'^\d{0,10}(\.\d{0,2})?$');

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    if (newValue.text.isEmpty) {
      return newValue;
    }
    return _allowed.hasMatch(newValue.text) ? newValue : oldValue;
  }
}

/// 期初余额输入框用：在 [AmountTextInputFormatter] 的基础上允许前导正负号。
class SignedAmountTextInputFormatter extends TextInputFormatter {
  const SignedAmountTextInputFormatter();

  static final RegExp _allowed = RegExp(r'^[+-]?\d{0,10}(\.\d{0,2})?$');

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    if (newValue.text.isEmpty) {
      return newValue;
    }
    return _allowed.hasMatch(newValue.text) ? newValue : oldValue;
  }
}
