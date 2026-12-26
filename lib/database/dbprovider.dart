/*
 * @file dbprovider.dart
 * @author Sciroccogti (scirocco_gti@yeah.net)
 * @brief ref: https://github.com/mCyp/flutter_hoo
 * @date 2022-08-10 23:42:38
 * @modified: 2026-12-12
 */

import 'account.dart';
import 'backup_format.dart';
import 'bill.dart';
import 'category.dart';
import 'package:flutter/material.dart';
import 'package:money_tracker/vars.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// 默认账户。旧库迁移时，历史账单统一落到第一个账户。
final List<Account> _defaultAccounts_ = <Account>[
  Account("现金", type: AccountType.cash, sortOrder: 0),
  Account("支付宝", type: AccountType.eWallet, sortOrder: 1),
  Account("微信", type: AccountType.eWallet, sortOrder: 2),
  Account("银行卡", type: AccountType.debitCard, sortOrder: 3),
];

/// 默认分类：支出、收入两套，type 让记账页可以按 Tab 过滤。
final List<Category> _defaultCategories_ = <Category>[
  Category("餐饮", type: 0, icon: "餐饮", sortOrder: 0),
  Category("交通", type: 0, icon: "公交", sortOrder: 1),
  Category("购物", type: 0, icon: "购物", sortOrder: 2),
  Category("日用", type: 0, icon: "日用", sortOrder: 3),
  Category("住房", type: 0, icon: "住房", sortOrder: 4),
  Category("通讯", type: 0, icon: "通讯", sortOrder: 5),
  Category("娱乐", type: 0, icon: "娱乐设施", sortOrder: 6),
  Category("医疗", type: 0, icon: "医疗", sortOrder: 7),
  Category("教育", type: 0, icon: "教育", sortOrder: 8),
  Category("运动", type: 0, icon: "棒球", sortOrder: 9),
  Category("化妆", type: 0, icon: "化妆品", sortOrder: 10),
  Category("数码", type: 0, icon: "数码-手机", sortOrder: 11),
  Category("理财", type: 0, icon: "理财", sortOrder: 12),
  Category("其他支出", type: 0, sortOrder: 13),
  Category("工资", type: 1, icon: "工资条", sortOrder: 0),
  Category("奖金", type: 1, icon: "工资条", sortOrder: 1),
  Category("理财收益", type: 1, icon: "理财", sortOrder: 2),
  Category("其他收入", type: 1, sortOrder: 3),
];

class DBProvider with ChangeNotifier {
  // singleton
  static final DBProvider _singleton = DBProvider._internal();

  factory DBProvider() => _singleton;

  DBProvider._internal();

  static DBProvider getInstance() => _singleton;

  static Future<DBProvider> getInstanceAndInit() async {
    _db = await _singleton._initDB();
    return _singleton;
  }

  // DBProvider
  static late Database _db;

  /// 未归档的分类，按 type、sort_order 排好
  List<Category> categories_ = <Category>[];
  Map<int, Category> catesById_ = <int, Category>{};

  /// 可选账户（未归档），记账页/转账下拉用
  List<Account> accounts_ = <Account>[];

  /// 已归档账户，账户页展示 + 恢复用；余额合计也要算上它们
  List<Account> archivedAccounts_ = <Account>[];

  /// 含已归档账户
  List<Account> get allAccounts_ =>
      <Account>[...accounts_, ...archivedAccounts_];

  Future<Database> get db async => _db;

  Future<Database> _initDB() async {
    final String databasePath = await getDatabasesPath();
    final String path = p.join(databasePath, "money_tracker.db");
    return openDatabase(
      path,
      version: kDbVersion,
      onCreate: (Database db, int version) async {
        // 新装直接建 v2 结构
        await _createSchema(db);
        await _seedDefaults(db);
      },
      onUpgrade: (Database db, int oldVersion, int newVersion) async {
        // sqflite 的 version 回调本身跑在事务里，抛异常会整体回滚
        if (oldVersion < 2) {
          await _migrateV1ToV2(db);
        }
        if (oldVersion < 3) {
          await _migrateV2ToV3(db);
        }
        if (oldVersion < 4) {
          await _migrateV3ToV4(db);
        }
      },
    );
  }

  Future<void> _createSchema(DatabaseExecutor executor) async {
    await executor.execute("CREATE TABLE Accounts ("
        "id INTEGER PRIMARY KEY AUTOINCREMENT,"
        "name TEXT NOT NULL,"
        "type INTEGER NOT NULL DEFAULT 0,"
        "sort_order INTEGER NOT NULL DEFAULT 0,"
        "archived INTEGER NOT NULL DEFAULT 0,"
        "initial_balance_cents INTEGER NOT NULL DEFAULT 0"
        ");");
    await executor.execute("CREATE TABLE Categories ("
        "id INTEGER PRIMARY KEY AUTOINCREMENT,"
        "name TEXT NOT NULL,"
        "type INTEGER NOT NULL DEFAULT 0,"
        "icon TEXT,"
        "sort_order INTEGER NOT NULL DEFAULT 0,"
        "archived INTEGER NOT NULL DEFAULT 0"
        ");");
    await executor.execute("CREATE TABLE Bills ("
        "id INTEGER PRIMARY KEY AUTOINCREMENT,"
        "account_id INTEGER NOT NULL,"
        "transfer_account_id INTEGER,"
        "type INTEGER NOT NULL,"
        "amount_cents INTEGER NOT NULL,"
        "occurred_at INTEGER NOT NULL,"
        "category_id INTEGER,"
        "note TEXT,"
        "refund_of INTEGER,"
        "deleted_at INTEGER,"
        "created_at INTEGER NOT NULL,"
        "updated_at INTEGER NOT NULL"
        ");");
    await executor
        .execute("CREATE INDEX idx_bills_occurred_at ON Bills(occurred_at);");
    await executor.execute(
        "CREATE INDEX idx_bills_category ON Bills(category_id, occurred_at);");
    await executor
        .execute("CREATE INDEX idx_bills_account ON Bills(account_id);");
    // 同名分类/账户不允许同时存在；用部分唯一索引，这样归档后还能再建一个同名的
    await executor.execute("CREATE UNIQUE INDEX idx_categories_name_type "
        "ON Categories(name, type) WHERE archived = 0;");
    await executor.execute("CREATE UNIQUE INDEX idx_accounts_name "
        "ON Accounts(name) WHERE archived = 0;");
  }

  Future<void> _seedDefaults(DatabaseExecutor executor) async {
    for (final Account account in _defaultAccounts_) {
      await executor.insert("Accounts", account.toMap());
    }
    for (final Category category in _defaultCategories_) {
      await executor.insert("Categories", category.toMap());
    }
  }

  /// v1 → v2 数据迁移，尽量不丢东西：
  /// - 金额 REAL(元) → INTEGER(分)，四舍五入
  /// - 分类名 → 分类 id（按名字匹配；匹配不上的旧分类补建一条）
  /// - 历史账单统一挂到第一个默认账户（v1 根本没采集过账户）
  /// - time → occurred_at，name → note，originID → refund_of
  Future<void> _migrateV1ToV2(DatabaseExecutor executor) async {
    // 1. 旧表改名留作数据源
    await executor.execute("ALTER TABLE Bills RENAME TO Bills_v1;");
    await executor.execute("ALTER TABLE Categories RENAME TO Categories_v1;");

    // 2. 建 v2 结构与默认数据
    await _createSchema(executor);
    await _seedDefaults(executor);

    // 3. 旧库里独有的分类（自定义/改名过的）补进来，避免账单丢分类
    await executor.execute("INSERT INTO Categories (name, type, icon, sort_order) "
        "SELECT v.category, 0, v.icon, 99 FROM Categories_v1 v "
        "WHERE v.category IS NOT NULL AND v.category <> '' "
        "AND NOT EXISTS (SELECT 1 FROM Categories c WHERE c.name = v.category);");
    await executor.execute("INSERT INTO Categories (name, type, sort_order) "
        "SELECT DISTINCT b.category, 0, 99 FROM Bills_v1 b "
        "WHERE b.category IS NOT NULL AND b.category <> '' "
        "AND NOT EXISTS (SELECT 1 FROM Categories c WHERE c.name = b.category);");

    // 4. 迁移账单
    await executor.execute("INSERT INTO Bills ("
        "id, account_id, transfer_account_id, type, amount_cents, occurred_at, "
        "category_id, note, refund_of, deleted_at, created_at, updated_at) "
        "SELECT b.id, "
        "(SELECT id FROM Accounts ORDER BY id LIMIT 1), "
        "NULL, "
        "COALESCE(b.type, 0), "
        "CAST(ROUND(COALESCE(b.amount, 0) * 100) AS INTEGER), "
        "COALESCE(b.time, 0), "
        "(SELECT c.id FROM Categories c WHERE c.name = b.category "
        "ORDER BY c.id LIMIT 1), "
        "COALESCE(b.name, ''), "
        "b.originID, "
        "NULL, "
        "COALESCE(b.time, 0), "
        "COALESCE(b.time, 0) "
        "FROM Bills_v1 b;");

    // 5. 清理旧表
    await executor.execute("DROP TABLE Bills_v1;");
    await executor.execute("DROP TABLE Categories_v1;");
  }

  /// v2 → v3：账户加期初余额。
  ///
  /// 幂等：从 v1 直接升到 v3 时 [_createSchema] 已经建好了带该列的表，这里会跳过。
  Future<void> _migrateV2ToV3(DatabaseExecutor executor) async {
    await _ensureColumn(executor, "Accounts", "initial_balance_cents",
        "INTEGER NOT NULL DEFAULT 0");
  }

  /// 列不存在才 ALTER，方便从任意旧版本升级、也方便重复执行
  Future<void> _ensureColumn(DatabaseExecutor executor, String table,
      String column, String definition) async {
    final List<Map<String, dynamic>> columns =
        await executor.rawQuery("PRAGMA table_info($table)");
    final bool exists =
        columns.any((Map<String, dynamic> row) => row["name"] == column);
    if (!exists) {
      await executor
          .execute("ALTER TABLE $table ADD COLUMN $column $definition");
    }
  }

  /// v3 → v4：去重后加唯一约束，防止出现同名分类/账户。
  ///
  /// 旧实现没有唯一约束，用户可以在分类管理页建出两个「餐饮」。
  /// 这里先把引用重复项的账单改指向保留的那条（id 最小的），再把重复项归档，
  /// 最后建唯一索引 —— 顺序不能反，否则建索引会直接失败。
  Future<void> _migrateV3ToV4(DatabaseExecutor executor) async {
    // ---- 分类 ----
    await executor.execute("UPDATE Bills SET category_id = ("
        "SELECT MIN(c2.id) FROM Categories c2 "
        "WHERE c2.archived = 0 "
        "AND c2.name = (SELECT c1.name FROM Categories c1 WHERE c1.id = Bills.category_id) "
        "AND c2.type = (SELECT c1.type FROM Categories c1 WHERE c1.id = Bills.category_id)) "
        "WHERE category_id IN ("
        "SELECT id FROM Categories WHERE archived = 0 AND id NOT IN "
        "(SELECT MIN(id) FROM Categories WHERE archived = 0 GROUP BY name, type))");

    await executor.execute("UPDATE Categories SET archived = 1 "
        "WHERE archived = 0 AND id NOT IN "
        "(SELECT MIN(id) FROM Categories WHERE archived = 0 GROUP BY name, type)");

    // ---- 账户（account_id 与 transfer_account_id 都要改指向）----
    await executor.execute("UPDATE Bills SET account_id = ("
        "SELECT MIN(a2.id) FROM Accounts a2 "
        "WHERE a2.archived = 0 "
        "AND a2.name = (SELECT a1.name FROM Accounts a1 WHERE a1.id = Bills.account_id)) "
        "WHERE account_id IN ("
        "SELECT id FROM Accounts WHERE archived = 0 AND id NOT IN "
        "(SELECT MIN(id) FROM Accounts WHERE archived = 0 GROUP BY name))");

    await executor.execute("UPDATE Bills SET transfer_account_id = ("
        "SELECT MIN(a2.id) FROM Accounts a2 "
        "WHERE a2.archived = 0 "
        "AND a2.name = (SELECT a1.name FROM Accounts a1 WHERE a1.id = Bills.transfer_account_id)) "
        "WHERE transfer_account_id IN ("
        "SELECT id FROM Accounts WHERE archived = 0 AND id NOT IN "
        "(SELECT MIN(id) FROM Accounts WHERE archived = 0 GROUP BY name))");

    await executor.execute("UPDATE Accounts SET archived = 1 "
        "WHERE archived = 0 AND id NOT IN "
        "(SELECT MIN(id) FROM Accounts WHERE archived = 0 GROUP BY name)");

    // ---- 唯一约束（IF NOT EXISTS：v1 直升上来时 _createSchema 已经建过）----
    await executor.execute("CREATE UNIQUE INDEX IF NOT EXISTS "
        "idx_categories_name_type ON Categories(name, type) WHERE archived = 0;");
    await executor.execute("CREATE UNIQUE INDEX IF NOT EXISTS "
        "idx_accounts_name ON Accounts(name) WHERE archived = 0;");
  }

  /// 联表带出分类名/图标/账户名，展示层就不用再自己查一遍
  static const String _billSelect = "SELECT b.*, "
      "c.name AS category_name, c.icon AS category_icon, "
      "a.name AS account_name, ta.name AS transfer_account_name "
      "FROM Bills b "
      "LEFT JOIN Categories c ON c.id = b.category_id "
      "LEFT JOIN Accounts a ON a.id = b.account_id "
      "LEFT JOIN Accounts ta ON ta.id = b.transfer_account_id ";

  /// 统一的账单查询入口：所有条件可选、条件之间是 AND，默认只看未删除的。
  ///
  /// 时间区间是左闭右开 [start, endExclusive)。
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
      conditions.add("b.occurred_at >= ?");
      args.add(start.millisecondsSinceEpoch);
    }
    if (endExclusive != null) {
      conditions.add("b.occurred_at < ?");
      args.add(endExclusive.millisecondsSinceEpoch);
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

    final Database database = await db;
    final List<Map<String, dynamic>> maps_ = await database.rawQuery(sql, args);
    final List<Bill> results_ = <Bill>[];
    for (final Map<String, dynamic> map in maps_) {
      results_.add(Bill.fromMap(map));
    }
    return results_;
  }

  Future<void> insertBill(Bill bill) async {
    final int now = DateTime.now().millisecondsSinceEpoch;
    final Map<String, dynamic> values = bill.toMap()
      ..remove("id")
      ..remove("deleted_at")
      ..["created_at"] = bill.createdAt > 0 ? bill.createdAt : now
      ..["updated_at"] = now;
    final Database database = await db;
    await database.insert("Bills", values);
    notifyListeners();
  }

  /// 按 id 覆盖更新；created_at 保持不变
  Future<void> updateBill(Bill bill) async {
    final int? id = bill.id;
    if (id == null) {
      return;
    }
    final int now = DateTime.now().millisecondsSinceEpoch;
    final Map<String, dynamic> values = bill.toMap()
      ..remove("id")
      ..remove("created_at")
      ..["updated_at"] = now;
    final Database database = await db;
    await database.update("Bills", values,
        where: "id = ?", whereArgs: <Object?>[id]);
    notifyListeners();
  }

  /// 软删除：只打时间戳，数据还在，可以撤销
  Future<void> deleteBill(int id) async {
    final int now = DateTime.now().millisecondsSinceEpoch;
    final Database database = await db;
    await database.update(
      "Bills",
      <String, dynamic>{"deleted_at": now, "updated_at": now},
      where: "id = ?",
      whereArgs: <Object?>[id],
    );
    notifyListeners();
  }

  /// 撤销删除
  Future<void> restoreBill(Bill bill) async {
    final int? id = bill.id;
    if (id == null) {
      return;
    }
    final int now = DateTime.now().millisecondsSinceEpoch;
    final Database database = await db;
    await database.update(
      "Bills",
      <String, dynamic>{"deleted_at": null, "updated_at": now},
      where: "id = ?",
      whereArgs: <Object?>[id],
    );
    notifyListeners();
  }

  // -------------------------------------------------------------- 回收站

  /// 回收站保留天数；启动时清理更早的已删除账单。
  static const int recycleBinRetentionDays = 30;

  /// 回收站列表：只含已软删除的账单，最近删除的在前。
  Future<List<Bill>> queryDeletedBills() async {
    final Database database = await db;
    final List<Map<String, dynamic>> maps_ = await database.rawQuery(
        "$_billSelect WHERE b.deleted_at IS NOT NULL "
        "ORDER BY b.deleted_at DESC, b.id DESC");
    return maps_.map((Map<String, dynamic> map) => Bill.fromMap(map)).toList();
  }

  /// 彻底删除回收站里的一条账单（不可恢复），只允许删已软删除的行。
  Future<int> purgeBill(int id) async {
    final Database database = await db;
    final int removed = await database.delete(
      "Bills",
      where: "id = ? AND deleted_at IS NOT NULL",
      whereArgs: <Object?>[id],
    );
    if (removed > 0) {
      notifyListeners();
    }
    return removed;
  }

  /// 清空回收站（不可恢复）。
  Future<int> purgeAllDeletedBills() async {
    final Database database = await db;
    final int removed = await database.delete(
      "Bills",
      where: "deleted_at IS NOT NULL",
    );
    if (removed > 0) {
      notifyListeners();
    }
    return removed;
  }

  /// 清理回收站里超过保留期的账单，返回清理条数。
  Future<int> purgeExpiredDeletedBills({int retentionDays = recycleBinRetentionDays}) async {
    final int cutoff = DateTime.now().millisecondsSinceEpoch -
        retentionDays * Duration.millisecondsPerDay;
    final Database database = await db;
    return database.delete(
      "Bills",
      where: "deleted_at IS NOT NULL AND deleted_at < ?",
      whereArgs: <Object?>[cutoff],
    );
  }

  // -------------------------------------------------------------- 完整备份

  /// 读出完整备份所需的数据：所有账户、所有分类（含归档）、所有账单（含回收站）。
  ///
  /// 三张表在同一个事务里读取，避免导出到一半时有写入、拿到不一致的快照。
  Future<BackupData> loadBackupData() async {
    final Database database = await db;
    return database.transaction((Transaction txn) async {
      final List<Map<String, dynamic>> accountMaps =
          await txn.query("Accounts", orderBy: "id ASC");
      final List<Map<String, dynamic>> categoryMaps =
          await txn.query("Categories", orderBy: "id ASC");
      final List<Map<String, dynamic>> billMaps =
          await txn.query("Bills", orderBy: "id ASC");
      return BackupData(
        accounts: accountMaps.map((Map<String, dynamic> map) => Account.fromMap(map)).toList(),
        categories: categoryMaps.map((Map<String, dynamic> map) => Category.fromMap(map)).toList(),
        bills: billMaps.map((Map<String, dynamic> map) => Bill.fromMap(map)).toList(),
      );
    });
  }

  /// 用一份已校验的备份整体替换当前数据。
  ///
  /// 删旧数据 + 写新数据在同一个事务里：任何一步失败都会整体回滚，当前数据不受影响。
  /// 调用方应先用 [BackupCodec.decode] 校验，这里只负责落库。
  Future<void> replaceAllData(BackupData data) async {
    final Database database = await db;
    await database.transaction((Transaction txn) async {
      await txn.delete("Bills");
      await txn.delete("Categories");
      await txn.delete("Accounts");
      // 让 AUTOINCREMENT 从导入数据的最大 id 之后继续，而不是沿用旧库更大的序列号
      await txn.delete("sqlite_sequence");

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
    await loadMeta();
  }

  /// 加载分类和账户（启动时调用一次，分类变更后再调）
  Future<void> loadMeta() async {
    final Database database = await db;

    final List<Map<String, dynamic>> cateMaps = await database.query(
      "Categories",
      where: "archived = 0",
      orderBy: "type ASC, sort_order ASC, id ASC",
    );
    categories_ = <Category>[];
    catesById_ = <int, Category>{};
    for (final Map<String, dynamic> map in cateMaps) {
      final Category cate = Category.fromMap(map);
      categories_.add(cate);
      final int? id = cate.id;
      if (id != null) {
        catesById_[id] = cate;
      }
    }

    final List<Map<String, dynamic>> accountMaps = await database.query(
      "Accounts",
      orderBy: "sort_order ASC, id ASC",
    );
    accounts_ = <Account>[];
    archivedAccounts_ = <Account>[];
    for (final Map<String, dynamic> map in accountMaps) {
      final Account account = Account.fromMap(map);
      if (account.archived == 0) {
        accounts_.add(account);
      } else {
        archivedAccounts_.add(account);
      }
    }

    notifyListeners();
  }

  /// 某种账单类型可选的分类（0 支出 / 1 收入）
  List<Category> categoriesOfType(int type) {
    return categories_.where((Category cate) => cate.type == type).toList();
  }

  // -------------------------------------------------------------- 分类维护

  /// 返回 false 表示同类型下已存在同名分类（被唯一索引挡下）
  Future<bool> insertCategory(Category cate) async {
    final Database database = await db;
    try {
      await database.insert("Categories", cate.toMap()..remove("id"));
    } on DatabaseException {
      return false;
    }
    await loadMeta();
    return true;
  }

  /// 返回 false 表示改名后与已有分类重名
  Future<bool> updateCategory(Category cate) async {
    final int? id = cate.id;
    if (id == null) {
      return false;
    }
    final Database database = await db;
    try {
      await database.update("Categories", cate.toMap()..remove("id"),
          where: "id = ?", whereArgs: <Object?>[id]);
    } on DatabaseException {
      return false;
    }
    await loadMeta();
    return true;
  }

  /// 归档而不是硬删：历史账单通过 category_id 仍能显示原来的分类
  Future<void> archiveCategory(int id) async {
    final Database database = await db;
    await database.update(
      "Categories",
      <String, dynamic>{"archived": 1},
      where: "id = ?",
      whereArgs: <Object?>[id],
    );
    await loadMeta();
  }

  /// 同类型内上移/下移一位，然后把该类型的 sort_order 重新编号（避免出现并列）
  Future<void> moveCategory(int id, int delta) async {
    final Database database = await db;
    final List<Map<String, dynamic>> rows = await database.query(
      "Categories",
      where: "archived = 0",
      orderBy: "type ASC, sort_order ASC, id ASC",
    );
    final List<Category> categories =
        rows.map((Map<String, dynamic> row) => Category.fromMap(row)).toList();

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
    await database.transaction((Transaction txn) async {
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
    await loadMeta();
  }

  // -------------------------------------------------------------- 账户维护

  /// 返回 false 表示已存在同名账户
  Future<bool> insertAccount(Account account) async {
    final Database database = await db;
    try {
      await database.insert("Accounts", account.toMap()..remove("id"));
    } on DatabaseException {
      return false;
    }
    await loadMeta();
    return true;
  }

  /// 返回 false 表示改名后与已有账户重名
  Future<bool> updateAccount(Account account) async {
    final int? id = account.id;
    if (id == null) {
      return false;
    }
    final Database database = await db;
    try {
      await database.update("Accounts", account.toMap()..remove("id"),
          where: "id = ?", whereArgs: <Object?>[id]);
    } on DatabaseException {
      return false;
    }
    await loadMeta();
    return true;
  }

  /// 归档而不是硬删：历史账单通过 account_id 仍能显示原来的账户
  Future<void> archiveAccount(int id) async {
    final Database database = await db;
    await database.update(
      "Accounts",
      <String, dynamic>{"archived": 1},
      where: "id = ?",
      whereArgs: <Object?>[id],
    );
    await loadMeta();
  }

  /// 恢复归档账户
  Future<void> unarchiveAccount(int id) async {
    final Database database = await db;
    await database.update(
      "Accounts",
      <String, dynamic>{"archived": 0},
      where: "id = ?",
      whereArgs: <Object?>[id],
    );
    await loadMeta();
  }

  /// 各账户当前余额（分）。
  ///
  /// 余额 = 期初 + 收入 − 支出 + 转入 − 转出，全部现算不落冗余字段。
  /// 缺转入账户的历史转账（v1 迁移过来的那种）不参与计算，
  /// 否则钱会凭空从一个账户上少掉。
  Future<Map<int, int>> accountBalancesCents() async {
    final Map<int, int> balances = <int, int>{};
    // 已归档账户也要算：否则归档一个还有余额的账户，总资产会凭空变少
    for (final Account account in allAccounts_) {
      final int? id = account.id;
      if (id != null) {
        balances[id] = account.initialBalanceCents;
      }
    }

    final Database database = await db;

    final List<Map<String, dynamic>> flow = await database.rawQuery(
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

    final List<Map<String, dynamic>> transfers = await database.rawQuery(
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
}
