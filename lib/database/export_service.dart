/*
 * @file export_service.dart
 * @brief 账单导出：CSV（复制到剪贴板）与 JSON（完整备份文件）。
 * @date 2026-12-12
 */

import 'dart:convert';
import 'dart:io';

import 'package:money_tracker/database/account.dart';
import 'package:money_tracker/database/bill.dart';
import 'package:money_tracker/database/category.dart';
import 'package:money_tracker/database/dbprovider.dart';
import 'package:money_tracker/vars.dart';
import 'package:sqflite/sqflite.dart';

class ExportService {
  static String _two(int value) => value.toString().padLeft(2, '0');

  static String typeLabel(int type) {
    if (type == BillType.outlay.index) {
      return '支出';
    }
    if (type == BillType.income.index) {
      return '收入';
    }
    if (type == BillType.transfer.index) {
      return '转账';
    }
    return '其他';
  }

  /// "2026-12-12 14:30"
  static String timeText(int millis) {
    final DateTime time = DateTime.fromMillisecondsSinceEpoch(millis);
    return '${time.year}-${_two(time.month)}-${_two(time.day)} '
        '${_two(time.hour)}:${_two(time.minute)}';
  }

  /// CSV 转义：含逗号/引号/换行的字段要包起来，内部引号翻倍
  static String _cell(String value) {
    if (value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  /// 给人看 / 粘进 Excel 的格式，金额是元
  static String toCsv(List<Bill> bills) {
    final StringBuffer buffer = StringBuffer();
    buffer.writeln('时间,类型,金额,分类,账户,转入账户,备注');
    for (final Bill bill in bills) {
      buffer.writeln(<String>[
        timeText(bill.occurredAt),
        typeLabel(bill.type),
        (bill.amountCents / 100).toStringAsFixed(2),
        _cell(bill.categoryName),
        _cell(bill.accountName),
        _cell(bill.transferAccountName),
        _cell(bill.note),
      ].join(','));
    }
    return buffer.toString();
  }

  /// 完整备份：原始字段（分为单位、毫秒时间戳），可以据此还原
  static String toJson({
    required List<Bill> bills,
    required List<Account> accounts,
    required List<Category> categories,
  }) {
    final Map<String, dynamic> payload = <String, dynamic>{
      'app': 'money_tracker',
      'schemaVersion': kDbVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'counts': <String, int>{
        'bills': bills.length,
        'accounts': accounts.length,
        'categories': categories.length,
      },
      'accounts': accounts
          .map((Account account) => <String, dynamic>{
                'id': account.id,
                'name': account.name,
                'type': account.type,
                'sortOrder': account.sortOrder,
                'archived': account.archived,
                'initialBalanceCents': account.initialBalanceCents,
              })
          .toList(),
      'categories': categories
          .map((Category category) => <String, dynamic>{
                'id': category.id,
                'name': category.name,
                'type': category.type,
                'icon': category.icon,
                'sortOrder': category.sortOrder,
                'archived': category.archived,
              })
          .toList(),
      'bills': bills.map((Bill bill) => bill.toMap()).toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// 写到应用私有目录下的 export/ 里，返回完整路径
  static Future<String> writeBackup(String json) async {
    final String base = await getDatabasesPath();
    final Directory dir = Directory('$base/export');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final DateTime now = DateTime.now();
    final String stamp = '${now.year}${_two(now.month)}${_two(now.day)}_'
        '${_two(now.hour)}${_two(now.minute)}${_two(now.second)}';
    final File file = File('${dir.path}/money_tracker_$stamp.json');
    await file.writeAsString(json, flush: true);
    return file.path;
  }
}
