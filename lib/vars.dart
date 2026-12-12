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

List<double> testDataIn = [15.1, 18.2, 12.4, 19.8, 19.8, 32.6, 33.7];
List<double> testDataOut = [3.6, 7.2, 0.2, 1.0, 12.4, 5, 4.3];

List<int> monthDays = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];

const List<String> chineseWeek = ["", "周一", "周二", "周三", "周四", "周五", "周六", "周日"];

enum BillType {
  outlay,
  income,
  transfer,
  refund,
  deposit,
}

enum ChartType {
  line,
  pie,
}

enum LineChartType {
  pdf,
  cdf,
}
