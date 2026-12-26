/*
 * @file export_service.dart
 * @brief 账单导出（CSV）与恢复前本地快照文件的读写。
 * @date 2026-12-12
 */

import 'dart:io';

import 'package:money_tracker/database/bill.dart';
import 'package:money_tracker/money_input.dart';
import 'package:money_tracker/vars.dart';
import 'package:sqflite/sqflite.dart';

/// 应用私有目录（databases/export）里的一个备份文件。
class BackupFileInfo {
  final String path;
  final String name;
  final int bytes;
  final DateTime modified;

  /// true = 恢复前自动快照；false = 旧版本手动导出的备份
  final bool isPreRestore;

  const BackupFileInfo({
    required this.path,
    required this.name,
    required this.bytes,
    required this.modified,
    required this.isPreRestore,
  });
}

class ExportService {
  const ExportService._();

  static const String _snapshotPrefix = 'pre_restore_';
  static const String _legacyPrefix = 'money_tracker_';
  static const int _maxSnapshots = 5;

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

  /// 给人看 / 粘进 Excel 的格式，金额是元（由整数分直接拼出，不经过 double）。
  static String toCsv(List<Bill> bills) {
    final StringBuffer buffer = StringBuffer();
    buffer.writeln('时间,类型,金额,分类,账户,转入账户,备注');
    for (final Bill bill in bills) {
      buffer.writeln(<String>[
        timeText(bill.occurredAt),
        typeLabel(bill.type),
        centsToAmountText(bill.amountCents),
        _cell(bill.categoryName),
        _cell(bill.accountName),
        _cell(bill.transferAccountName),
        _cell(bill.note),
      ].join(','));
    }
    return buffer.toString();
  }

  /// 作为 CSV 文件分享时加 UTF-8 BOM，Excel 直接打开中文不乱码。
  static String toCsvFile(List<Bill> bills) => '\uFEFF${toCsv(bills)}';

  static Future<Directory> _exportDir() async {
    final String base = await getDatabasesPath();
    final Directory dir = Directory('$base/export');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static String _stamp(DateTime now) =>
      '${now.year}${_two(now.month)}${_two(now.day)}_'
      '${_two(now.hour)}${_two(now.minute)}${_two(now.second)}';

  /// 恢复前自动快照：写到应用私有目录，返回路径。
  ///
  /// 只保留最近 [_maxSnapshots] 份，旧的自动删除；旧版本手动导出的文件不动。
  static Future<String> writeSnapshot(String json, {DateTime? now}) async {
    final Directory dir = await _exportDir();
    final DateTime createdAt = now ?? DateTime.now();
    final File file =
        File('${dir.path}/$_snapshotPrefix${_stamp(createdAt)}.json');
    await file.writeAsString(json, flush: true);

    final List<BackupFileInfo> backups = await listLocalBackups();
    final List<BackupFileInfo> snapshots =
        backups.where((BackupFileInfo info) => info.isPreRestore).toList();
    for (int i = _maxSnapshots; i < snapshots.length; i++) {
      try {
        await File(snapshots[i].path).delete();
      } on FileSystemException {
        // 清理旧快照失败不影响本次恢复
      }
    }
    return file.path;
  }

  /// 列出应用私有目录里可分享的历史备份（恢复前快照 + 旧版手动导出），新的在前。
  static Future<List<BackupFileInfo>> listLocalBackups() async {
    final String base = await getDatabasesPath();
    final Directory dir = Directory('$base/export');
    if (!await dir.exists()) {
      return <BackupFileInfo>[];
    }
    final List<BackupFileInfo> result = <BackupFileInfo>[];
    await for (final FileSystemEntity entity in dir.list()) {
      if (entity is! File || !entity.path.endsWith('.json')) {
        continue;
      }
      final String name = entity.uri.pathSegments.last;
      final bool isSnapshot = name.startsWith(_snapshotPrefix);
      if (!isSnapshot && !name.startsWith(_legacyPrefix)) {
        continue;
      }
      final FileStat stat = await entity.stat();
      if (stat.type != FileSystemEntityType.file) {
        continue;
      }
      result.add(BackupFileInfo(
        path: entity.path,
        name: name,
        bytes: stat.size,
        modified: stat.modified,
        isPreRestore: isSnapshot,
      ));
    }
    result.sort((BackupFileInfo a, BackupFileInfo b) {
      final int byTime = b.modified.compareTo(a.modified);
      // 同一时刻写完的多份快照用文件名（时间戳）兜底，新的在前
      return byTime != 0 ? byTime : b.name.compareTo(a.name);
    });
    return result;
  }

  /// 文件大小 → 便于阅读的文字。
  static String sizeText(int bytes) {
    if (bytes < 1024) {
      return '$bytes B';
    }
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }
}
