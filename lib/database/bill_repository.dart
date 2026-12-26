/*
 * @file bill_repository.dart
 * @brief 账单数据访问层：所有账单 SQL、写入不变量校验、回收站与备份数据。
 *
 * 只有这里能直接读写 Bills 表；DBProvider 只负责缓存与通知界面。
 * 金额单位一律是整数「分」，日期过滤看本地日期键 occurred_day。
 * @date 2026-12-26
 */

import 'package:sqflite/sqflite.dart';

import 'account.dart';
import 'backup_format.dart';
import 'bill.dart';
import 'category.dart';
import 'package:money_tracker/vars.dart';

/// 回收站保留天数。
const int kRecycleBinRetentionDays = 30;

/// 写入账单前校验失败（消息可以直接展示给用户）。
class LedgerValidationException implements Exception {
  final String message;

  const LedgerValidationException(this.message);

  @override
  String toString() => message;
}

class BillRepository {
  BillRepository(this._db);

  final Database _db;

  /// 联表带出分类名/图标/账户名，展示层就不用再自己查一遍
  static const String _billSelect = "SELECT b.*, "
      "c.name AS category_name, c.icon AS category_icon, "
      "a.name AS account_name, ta.name AS transfer_account_name "
      "FROM Bills b "
      "LEFT JOIN Categories c ON c.id = b.category_id "
      "LEFT JOIN Accounts a ON a.id = b.account_id "
      "LEFT JOIN Accounts ta ON ta.id = b.transfer_account_id ";

  // -------------------------------------------------------------- 查询

  /// 统一的账单查询入口：所有条件可选、条件之间是 AND，默认只看未删除的。
  ///
  /// 日期区间是左闭右开 [start, endExclusive)，按本地日期键比较（只取日期部分）。
  Future<List<Bill>> queryBills({
    String? keyword,
    int? type,
    int? categoryId,
    int? accountId,
    DateTime? start,
    DateTime? endExclusive,
    int? limit,
  }) async {
    final List<String> conditions = <String>["b.deleted_at IS NULL"];
    final List<Object?> args = <Object?>[];

    if (type != null) {
      conditions.add("b.type = ?");
      args.add(type);
    }
    if (categoryId != null) {
      conditions.add("b.category_id = ?");
      args.add(categoryId);
    }
    if (accountId != null) {
      conditions.add("b.account_id = ?");
      args.add(accountId);
    }
    if (start != null) {
      conditions.add("b.occurred_day >= ?");
      args.add(dayKeyFromDateTime(start));
    }
    if (endExclusive != null) {
      conditions.add("b.occurred_day < ?");
      args.add(dayKeyFromDateTime(endExclusive));
    }
    final String keywordText = (keyword ?? '').trim();
    if (keywordText.isNotEmpty) {
      // instr 是纯子串匹配，不用处理 LIKE 里 % 和 _ 的转义
      conditions.add("(instr(lower(ifnull(b.note, '')), lower(?)) > 0 "
          "OR instr(lower(ifnull(c.name, '')), lower(?)) > 0)");
      args.add(keywordText);
      args.add(keywordText);
    }

    String sql = "$_billSelect WHERE ${conditions.join(" AND ")} "
        "ORDER BY b.occurred_at DESC, b.id DESC";
    if (limit != null) {
      sql = "$sql LIMIT ?";
      args.add(limit);
    }

    final List<Map<String, dynamic>> maps_ = await _db.rawQuery(sql, args);
    return maps_.map((Map<String, dynamic> map) => Bill.fromMap(map)).toList();
  }

  /// 回收站列表：只含已软删除的账单，最近删除的在前。
  Future<List<Bill>> queryDeletedBills() async {
    final List<Map<String, dynamic>> maps_ = await _db.rawQuery(
        "$_billSelect WHERE b.deleted_at IS NOT NULL "
        "ORDER BY b.deleted_at DESC, b.id DESC");
    return maps_.map((Map<String, dynamic> map) => Bill.fromMap(map)).toList();
  }

  // -------------------------------------------------------------- 写入不变量

  /// 所有写入（新增 / 编辑）都必须先过这里。数据库层没有 CHECK / 外键，
  /// 这些规则就是最后一道业务防线；UI 上的限制只是第一道。
  Future<void> _validateBill(
    Bill bill, {
    int? existingAccountId,
    int? existingTransferAccountId,
  }) async {
    if (bill.amountCents <= 0) {
      throw const LedgerValidationException('金额必须大于 0');
    }
    if (bill.type < BillType.outlay.index ||
        bill.type > BillType.transfer.index) {
      throw const LedgerValidationException('不支持的账单类型');
    }

    final Set<int> ids = <int>{
      bill.accountId,
      if (bill.transferAccountId != null) bill.transferAccountId!,
    };
    final String placeholders = List<String>.filled(ids.length, '?').join(',');
    final List<Map<String, Object?>> accountRows = await _db.query(
      "Accounts",
      columns: <String>["id", "archived"],
      where: "id IN ($placeholders)",
      whereArgs: ids.toList(),
    );
    final Map<int, bool> archivedById = <int, bool>{};
    for (final Map<String, Object?> row in accountRows) {
      archivedById[row["id"] as int] = (row["archived"] as int? ?? 0) != 0;
    }

    if (!archivedById.containsKey(bill.accountId)) {
      throw const LedgerValidationException('所选账户不存在');
    }
    if (archivedById[bill.accountId] == true &&
        bill.accountId != existingAccountId) {
      throw const LedgerValidationException('所选账户已归档，请重新选择账户');
    }

    if (bill.type == BillType.transfer.index) {
      if (bill.categoryId != null) {
        throw const LedgerValidationException('转账不能选择分类');
      }
      final int? to = bill.transferAccountId;
      if (to == null) {
        throw const LedgerValidationException('请选择转入账户');
      }
      if (to == bill.accountId) {
        throw const LedgerValidationException('转出和转入不能是同一个账户');
      }
      if (!archivedById.containsKey(to)) {
        throw const LedgerValidationException('转入账户不存在');
      }
      if (archivedById[to] == true && to != existingTransferAccountId) {
        throw const LedgerValidationException('转入账户已归档，请重新选择转入账户');
      }
    } else {
      if (bill.transferAccountId != null) {
        throw const LedgerValidationException('非转账账单不能设置转入账户');
      }
      final int? categoryId = bill.categoryId;
      if (categoryId == null) {
        throw const LedgerValidationException('请选择分类');
      }
      final List<Map<String, Object?>> categoryRows = await _db.query(
        "Categories",
        columns: <String>["type"],
        where: "id = ?",
        whereArgs: <Object?>[categoryId],
        limit: 1,
      );
      if (categoryRows.isEmpty) {
        throw const LedgerValidationException('所选分类不存在');
      }
      final int categoryType = categoryRows.first["type"] as int? ?? 0;
      if (categoryType != bill.type) {
        throw const LedgerValidationException('分类与收支类型不匹配');
      }
    }
  }

  /// 新增账单。校验失败抛 [LedgerValidationException]，不会写入任何数据。
  Future<void> insertBill(Bill bill) async {
    await _validateBill(bill);
    final int now = DateTime.now().millisecondsSinceEpoch;
    final Map<String, dynamic> values = bill.toMap()
      ..remove("id")
      ..remove("deleted_at")
      ..["occurred_day"] = bill.occurredDay
      ..["created_at"] = bill.createdAt > 0 ? bill.createdAt : now
      ..["updated_at"] = now;
    await _db.insert("Bills", values);
  }

  /// 按 id 覆盖更新；created_at 保持不变。校验失败或 row 不存在会抛异常。
  Future<void> updateBill(Bill bill) async {
    final int? id = bill.id;
    if (id == null) {
      throw const LedgerValidationException('缺少账单 id，无法更新');
    }
    final List<Map<String, Object?>> existingRows = await _db.query(
      "Bills",
      columns: <String>[
        "account_id",
        "transfer_account_id",
      ],
      where: "id = ? AND deleted_at IS NULL",
      whereArgs: <Object?>[id],
      limit: 1,
    );
    if (existingRows.isEmpty) {
      throw const LedgerValidationException('账单不存在或已被删除');
    }
    final int? existingAccountId = existingRows.first["account_id"] as int?;
    final int? existingTransferAccountId =
        existingRows.first["transfer_account_id"] as int?;
    await _validateBill(
      bill,
      existingAccountId: existingAccountId,
      existingTransferAccountId: existingTransferAccountId,
    );

    final int now = DateTime.now().millisecondsSinceEpoch;
    final Map<String, dynamic> values = bill.toMap()
      ..remove("id")
      ..remove("created_at")
      ..["occurred_day"] = bill.occurredDay
      ..["updated_at"] = now;
    await _db.update("Bills", values,
        where: "id = ? AND deleted_at IS NULL", whereArgs: <Object?>[id]);
  }

  /// 软删除：只打时间戳，数据还在，可以撤销 / 在回收站找回。
  Future<void> deleteBill(int id) async {
    final int now = DateTime.now().millisecondsSinceEpoch;
    await _db.update(
      "Bills",
      <String, dynamic>{"deleted_at": now, "updated_at": now},
      where: "id = ?",
      whereArgs: <Object?>[id],
    );
  }

  /// 撤销删除 / 从回收站恢复。
  Future<void> restoreBill(Bill bill) async {
    final int? id = bill.id;
    if (id == null) {
      return;
    }
    final int now = DateTime.now().millisecondsSinceEpoch;
    await _db.update(
      "Bills",
      <String, dynamic>{"deleted_at": null, "updated_at": now},
      where: "id = ?",
      whereArgs: <Object?>[id],
    );
  }

  // -------------------------------------------------------------- 回收站

  /// 彻底删除回收站里的一条账单（不可恢复），只允许删已软删除的行。
  Future<int> purgeBill(int id) async {
    return _db.delete(
      "Bills",
      where: "id = ? AND deleted_at IS NOT NULL",
      whereArgs: <Object?>[id],
    );
  }

  /// 清空回收站（不可恢复）。
  Future<int> purgeAllDeletedBills() async {
    return _db.delete(
      "Bills",
      where: "deleted_at IS NOT NULL",
    );
  }

  /// 清理回收站里超过保留期的账单，返回清理条数。
  Future<int> purgeExpiredDeletedBills(
      {int retentionDays = kRecycleBinRetentionDays}) async {
    final int cutoff = DateTime.now().millisecondsSinceEpoch -
        retentionDays * Duration.millisecondsPerDay;
    return _db.delete(
      "Bills",
      where: "deleted_at IS NOT NULL AND deleted_at < ?",
      whereArgs: <Object?>[cutoff],
    );
  }

  // -------------------------------------------------------------- 账户余额

  /// 各账户当前余额（分）。
  ///
  /// 余额 = 期初 + 收入 − 支出 + 转入 − 转出，全部现算不落冗余字段。
  /// 缺转入账户的历史转账（v1 迁移过来的那种）不参与计算，
  /// 否则钱会凭空从一个账户上少掉。
  Future<Map<int, int>> accountBalancesCents(
      Iterable<Account> allAccounts) async {
    final Map<int, int> balances = <int, int>{};
    for (final Account account in allAccounts) {
      final int? id = account.id;
      if (id != null) {
        balances[id] = account.initialBalanceCents;
      }
    }

    final List<Map<String, dynamic>> flow = await _db.rawQuery(
      "SELECT account_id AS aid, type, SUM(amount_cents) AS total FROM Bills "
      "WHERE deleted_at IS NULL AND type IN (?, ?) "
      "GROUP BY account_id, type",
      <Object?>[BillType.outlay.index, BillType.income.index],
    );
    for (final Map<String, dynamic> row in flow) {
      final int? aid = row["aid"] as int?;
      if (aid == null) {
        continue;
      }
      final int total = (row["total"] as int?) ?? 0;
      final bool isIncome = (row["type"] as int) == BillType.income.index;
      balances[aid] = (balances[aid] ?? 0) + (isIncome ? total : -total);
    }

    final List<Map<String, dynamic>> transfers = await _db.rawQuery(
      "SELECT account_id AS from_id, transfer_account_id AS to_id, "
      "SUM(amount_cents) AS total FROM Bills "
      "WHERE deleted_at IS NULL AND type = ? AND transfer_account_id IS NOT NULL "
      "GROUP BY account_id, transfer_account_id",
      <Object?>[BillType.transfer.index],
    );
    for (final Map<String, dynamic> row in transfers) {
      final int? fromId = row["from_id"] as int?;
      final int? toId = row["to_id"] as int?;
      if (fromId == null || toId == null) {
        continue;
      }
      final int total = (row["total"] as int?) ?? 0;
      balances[fromId] = (balances[fromId] ?? 0) - total;
      balances[toId] = (balances[toId] ?? 0) + total;
    }

    return balances;
  }

  // -------------------------------------------------------------- 完整备份

  /// 读出完整备份所需的数据：所有账户、所有分类（含归档）、所有账单（含回收站）。
  ///
  /// 三张表在同一个事务里读取，避免导出到一半时有写入、拿到不一致的快照。
  Future<BackupData> loadBackupData() async {
    return _db.transaction((Transaction txn) async {
      final List<Map<String, dynamic>> accountMaps =
          await txn.query("Accounts", orderBy: "id ASC");
      final List<Map<String, dynamic>> categoryMaps =
          await txn.query("Categories", orderBy: "id ASC");
      final List<Map<String, dynamic>> billMaps =
          await txn.query("Bills", orderBy: "id ASC");
      return BackupData(
        accounts: accountMaps
            .map((Map<String, dynamic> map) => Account.fromMap(map))
            .toList(),
        categories: categoryMaps
            .map((Map<String, dynamic> map) => Category.fromMap(map))
            .toList(),
        bills: billMaps
            .map((Map<String, dynamic> map) => Bill.fromMap(map))
            .toList(),
      );
    });
  }

  /// 用一份已校验的备份整体替换当前数据。
  ///
  /// 删旧数据 + 写新数据在同一个事务里：任何一步失败都会整体回滚，当前数据不受影响。
  /// 调用方应先用 BackupCodec.decode 校验，这里只负责落库。
  /// Settings 表不在此处替换（主题偏好属于设备设置，不是账本数据）。
  Future<void> replaceAllData(BackupData data) async {
    await _db.transaction((Transaction txn) async {
      await txn.delete("Bills");
      await txn.delete("Categories");
      await txn.delete("Accounts");
      // 让 AUTOINCREMENT 从导入数据的最大 id 之后继续，而不是沿用旧库更大的序列号
      await txn.delete("sqlite_sequence");
      // Settings 是独立的设备偏好，不随账本数据清空；sqlite_sequence 已清掉。

      for (final Account account in data.accounts) {
        await txn.insert("Accounts", account.toMap());
      }
      for (final Category category in data.categories) {
        await txn.insert("Categories", category.toMap());
      }
      for (final Bill bill in data.bills) {
        await txn.insert("Bills", bill.toMap());
      }
    });
  }
}
