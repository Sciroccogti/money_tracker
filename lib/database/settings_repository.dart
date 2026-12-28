/*
 * @file settings_repository.dart
 * @brief 本机键值设置（主题模式等）。与账本数据分开，恢复备份时不清空。
 * @date 2026-12-26
 */

import 'package:sqflite/sqflite.dart';

class SettingsRepository {
  SettingsRepository(this._db);

  final Database _db;

  Future<String?> getValue(String key) async {
    final List<Map<String, dynamic>> rows = await _db.query(
      "Settings",
      columns: <String>["value"],
      where: "key = ?",
      whereArgs: <Object?>[key],
      limit: 1,
    );
    if (rows.isEmpty) {
      return null;
    }
    return rows.first["value"] as String?;
  }

  Future<void> setValue(String key, String value) async {
    await _db.insert(
      "Settings",
      <String, dynamic>{"key": key, "value": value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}
