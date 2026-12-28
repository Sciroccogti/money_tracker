/*
 * @file catalog_repository.dart
 * @brief 账户与分类的数据访问层（元数据 CRUD、排序、归档）。
 * @date 2026-12-26
 */

import 'package:sqflite/sqflite.dart';

import 'account.dart';
import 'category.dart';

class CatalogRepository {
  CatalogRepository(this._db);

  final Database _db;

  /// 未归档分类，按 type、sort_order、id 排好。
  Future<List<Category>> loadActiveCategories() async {
    final List<Map<String, dynamic>> rows = await _db.query(
      "Categories",
      where: "archived = 0",
      orderBy: "type ASC, sort_order ASC, id ASC",
    );
    return rows
        .map((Map<String, dynamic> row) => Category.fromMap(row))
        .toList();
  }

  /// 全部账户（含已归档），按 sort_order、id 排好。
  Future<List<Account>> loadAllAccounts() async {
    final List<Map<String, dynamic>> rows = await _db.query(
      "Accounts",
      orderBy: "sort_order ASC, id ASC",
    );
    return rows
        .map((Map<String, dynamic> row) => Account.fromMap(row))
        .toList();
  }

  // -------------------------------------------------------------- 分类

  /// 返回 false 表示同类型下已存在同名分类（被唯一索引挡下）。
  Future<bool> insertCategory(Category cate) async {
    try {
      await _db.insert("Categories", cate.toMap()..remove("id"));
      return true;
    } on DatabaseException {
      return false;
    }
  }

  /// 返回 false 表示改名后与已有分类重名。
  Future<bool> updateCategory(Category cate) async {
    final int? id = cate.id;
    if (id == null) {
      return false;
    }
    try {
      await _db.update("Categories", cate.toMap()..remove("id"),
          where: "id = ?", whereArgs: <Object?>[id]);
      return true;
    } on DatabaseException {
      return false;
    }
  }

  /// 归档而不是硬删：历史账单通过 category_id 仍能显示原来的分类。
  Future<void> archiveCategory(int id) async {
    await _db.update(
      "Categories",
      <String, dynamic>{"archived": 1},
      where: "id = ?",
      whereArgs: <Object?>[id],
    );
  }

  /// 同类型内上移/下移一位，然后把该类型的 sort_order 重新编号（避免出现并列）。
  Future<void> moveCategory(int id, int delta) async {
    final List<Map<String, dynamic>> rows = await _db.query(
      "Categories",
      where: "archived = 0",
      orderBy: "type ASC, sort_order ASC, id ASC",
    );
    final List<Category> categories = rows
        .map((Map<String, dynamic> row) => Category.fromMap(row))
        .toList();

    final int index = categories.indexWhere((Category cate) => cate.id == id);
    if (index < 0) {
      return;
    }
    final int target = index + delta;
    if (target < 0 || target >= categories.length) {
      return;
    }
    // 不允许跨收支类型移动
    if (categories[target].type != categories[index].type) {
      return;
    }

    categories.insert(target, categories.removeAt(index));

    // 重排必须在一个事务里：中途失败会留下半套 sort_order，出现并列
    await _db.transaction((Transaction txn) async {
      final Map<int, int> counters = <int, int>{};
      for (final Category cate in categories) {
        final int order = counters[cate.type] ?? 0;
        counters[cate.type] = order + 1;
        if (cate.id != null) {
          await txn.update(
            "Categories",
            <String, dynamic>{"sort_order": order},
            where: "id = ?",
            whereArgs: <Object?>[cate.id],
          );
        }
      }
    });
  }

  // -------------------------------------------------------------- 账户

  /// 返回 false 表示已存在同名账户。
  Future<bool> insertAccount(Account account) async {
    try {
      await _db.insert("Accounts", account.toMap()..remove("id"));
      return true;
    } on DatabaseException {
      return false;
    }
  }

  /// 返回 false 表示改名后与已有账户重名。
  Future<bool> updateAccount(Account account) async {
    final int? id = account.id;
    if (id == null) {
      return false;
    }
    try {
      await _db.update("Accounts", account.toMap()..remove("id"),
          where: "id = ?", whereArgs: <Object?>[id]);
      return true;
    } on DatabaseException {
      return false;
    }
  }

  /// 归档而不是硬删：历史账单通过 account_id 仍能显示原来的账户。
  Future<void> archiveAccount(int id) async {
    await _db.update(
      "Accounts",
      <String, dynamic>{"archived": 1},
      where: "id = ?",
      whereArgs: <Object?>[id],
    );
  }

  /// 恢复归档账户。返回 false 表示已有同名未归档账户（唯一索引冲突）。
  Future<bool> unarchiveAccount(int id) async {
    try {
      await _db.update(
        "Accounts",
        <String, dynamic>{"archived": 0},
        where: "id = ?",
        whereArgs: <Object?>[id],
      );
      return true;
    } on DatabaseException {
      return false;
    }
  }
}
