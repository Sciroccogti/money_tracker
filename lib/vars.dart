/*
 * @file vars.dart
 * @author Sciroccogti (scirocco_gti@yeah.net)
 * @brief 
 * @date 2022-08-10 22:16:26
 * @modified: 2022-08-13 16:08:07
 */

import 'package:flutter/material.dart';

// from ./pubspec.yaml
String appName = "";
String packageName = "";
String appVersion = "";
String appBuildNumber = "";

/// 「关于」里显示的真实安装包版本，例如 `0.5.1 (4)`。
String get appVersionLabel {
  if (appVersion.isEmpty) {
    return '未知版本';
  }
  return appBuildNumber.isEmpty ? appVersion : '$appVersion ($appBuildNumber)';
}
Color primaryColor = Colors.lightBlue.shade900;
Color secondaryColor = Colors.lightBlue.shade50;
Color primaryColorDark = Colors.blue.shade200;
Color secondaryColorDark = Colors.lightBlue.shade900;
List<Color> typeColors_ = [Colors.red, Colors.green, Colors.blue];

const Map<String, IconData> categoryIcons_ = {
  "工资条": IconData(0xe60f, fontFamily: "IconFont"),
  "数码-手机": IconData(0xe609, fontFamily: "IconFont"),
  "公交": IconData(0xe601, fontFamily: "IconFont"),
  "娱乐设施": IconData(0xe608, fontFamily: "IconFont"),
  "教育": IconData(0xe60a, fontFamily: "IconFont"),
  "理财": IconData(0xe7e9, fontFamily: "IconFont"),
  "餐饮": IconData(0xe607, fontFamily: "IconFont"),
  "日用": IconData(0xe7ef, fontFamily: "IconFont"),
  "通讯": IconData(0xe7f0, fontFamily: "IconFont"),
  "棒球": IconData(0xe600, fontFamily: "IconFont"),
  "化妆品": IconData(0xe60e, fontFamily: "IconFont"),
  "住房": IconData(0xe7f2, fontFamily: "IconFont"),
  "医疗": IconData(0xe7f1, fontFamily: "IconFont"),
  "购物": IconData(0xe7ed, fontFamily: "IconFont"),
};

class AppColors {
  static const Color primary = contentColorCyan;
  static const Color menuBackground = Color(0xFF090912);
  static const Color itemsBackground = Color(0xFF1B2339);
  static const Color pageBackground = Color(0xFF282E45);
  static const Color mainTextColor1 = Colors.white;
  static const Color mainTextColor2 = Colors.white70;
  static const Color mainTextColor3 = Colors.white38;
  static const Color mainGridLineColor = Colors.white10;
  static const Color borderColor = Colors.white54;
  static const Color gridLinesColor = Color(0x11FFFFFF);

  static const Color contentColorBlack = Colors.black;
  static const Color contentColorWhite = Colors.white;
  static const Color contentColorBlue = Color(0xFF2196F3);
  static const Color contentColorYellow = Color(0xFFFFC300);
  static const Color contentColorOrange = Color(0xFFFF683B);
  static const Color contentColorGreen = Color(0xFF3BFF49);
  static const Color contentColorPurple = Color(0xFF6E1BFF);
  static const Color contentColorPink = Color(0xFFFF3AF2);
  static const Color contentColorRed = Color(0xFFE80054);
  static const Color contentColorCyan = Color(0xFF50E4FF);
}

int dbLength = 0;

double figScaleFactor = 0.1;
bool kDebugMode = true;

const List<String> chineseWeek = ["", "周一", "周二", "周三", "周四", "周五", "周六", "周日"];

/// 把「分」格式化成带千分位的元：1234567 → "12,345.67"
///
/// [signed] 为 true 时正数也带 "+"，用在收支对比的地方。
String formatCents(int cents, {bool signed = false}) {
  final bool negative = cents < 0;
  final int abs = cents.abs();
  final String intPart = (abs ~/ 100).toString();
  final String decPart = (abs % 100).toString().padLeft(2, '0');

  final StringBuffer buffer = StringBuffer();
  for (int i = 0; i < intPart.length; i++) {
    if (i > 0 && (intPart.length - i) % 3 == 0) {
      buffer.write(',');
    }
    buffer.write(intPart[i]);
  }

  final String sign = negative ? '-' : (signed ? '+' : '');
  return '$sign$buffer.$decPart';
}

enum BillType {
  outlay,
  income,
  transfer,
  refund,
  deposit,
}
