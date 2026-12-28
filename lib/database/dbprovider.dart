/*
 * @file dbprovider.dart
 * @author Sciroccogti (scirocco_gti@yeah.net)
 * @brief ref: https://github.com/mCyp/flutter_hoo
 * @date 2022-08-10 23:42:38
 * @modified: 2026-12-26
 *
 * 数据库初始化 / schema 迁移 + 界面状态缓存。
 * 具体 SQL 在 BillRepository / CatalogRepository / SettingsRepository 里。
 */

import 'account.dart';
import 'backup_format.dart';
import 'bill.dart';
import 'bill_repository.dart';
import 'catalog_repository.dart';
import 'category.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'settings_repository.dart';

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

  /// 仅测试用：用指定路径打开数据库（会正常跑 onCreate / onUpgrade）。
  /// 生产代码请用 [getInstanceAndInit]。
  static Future<DBProvider> initForTesting(String path) async {
    _db = await _singleton._openDatabase(path);
    return _singleton;
  }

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

  BillRepository get _billRepo => BillRepository(_db);
  CatalogRepository get _catalogRepo => CatalogRepository(_db);
  SettingsRepository get _settingsRepo => SettingsRepository(_db);

  Future<Database> _initDB() async {
    final String databasePath = await getDatabasesPath();
    final String path = p.join(databasePath, "money_tracker.db");
    return _openDatabase(path);
  }

  Future<Database> _openDatabase(String path) {
    return openDatabase(
      path,
      version: kDbVersion,
      onCreate: (Database db, int version) async {
        // 新装直接建最新结构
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
        if (oldVersion < 5) {
          await _migrateV4ToV5(db);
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
        "occurred_day TEXT NOT NULL DEFAULT '',"
        "category_id INTEGER,"
        "note TEXT,"
        "refund_of INTEGER,"
        "deleted_at INTEGER,"
        "created_at INTEGER NOT NULL,"
        "updated_at INTEGER NOT NULL"
        ");");
    await _createBillIndexes(executor);
    // 同名分类/账户不允许同时存在；用部分唯一索引，这样归档后还能再建一个同名的
    await executor.execute("CREATE UNIQUE INDEX idx_categories_name_type "
        "ON Categories(name, type) WHERE archived = 0;");
    await executor.execute("CREATE UNIQUE INDEX idx_accounts_name "
        "ON Accounts(name) WHERE archived = 0;");
    await _ensureSettingsTable(executor);
  }

  /// 账单表的查询索引（v5 起）：都带 deleted_at IS NULL，和真实查询的 WHERE 对齐。
  Future<void> _createBillIndexes(DatabaseExecutor executor) async {
    await executor.execute("CREATE INDEX IF NOT EXISTS idx_bills_live_day "
        "ON Bills(occurred_day) WHERE deleted_at IS NULL;");
    await executor.execute("CREATE INDEX IF NOT EXISTS idx_bills_live_category_day "
        "ON Bills(category_id, occurred_day) WHERE deleted_at IS NULL;");
    await executor.execute("CREATE INDEX IF NOT EXISTS idx_bills_live_account_day "
        "ON Bills(account_id, occurred_day) WHERE deleted_at IS NULL;");
    await executor.execute("CREATE INDEX IF NOT EXISTS idx_bills_live_account_type "
        "ON Bills(account_id, type) WHERE deleted_at IS NULL;");
    await executor.execute("CREATE INDEX IF NOT EXISTS idx_bills_deleted_at "
        "ON Bills(deleted_at) WHERE deleted_at IS NOT NULL;");
  }

  Future<void> _ensureSettingsTable(DatabaseExecutor executor) async {
    await executor.execute("CREATE TABLE IF NOT EXISTS Settings ("
        "key TEXT PRIMARY KEY,"
        "value TEXT NOT NULL"
        ");");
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

    // 4. 迁移账单（occurred_day 先用默认空串，v4→v5 时统一回填）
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

  /// v4 → v5：加本地日期键并回填历史账单；用部分索引替换旧索引；建 Settings 表。
  Future<void> _migrateV4ToV5(DatabaseExecutor executor) async {
    await _ensureColumn(executor, "Bills", "occurred_day",
        "TEXT NOT NULL DEFAULT ''");
    // 历史账单只能按升级时设备的本地时区反推自然日（旧数据没有记录当时时区）
    await executor.rawUpdate(
        "UPDATE Bills SET occurred_day = strftime('%Y-%m-%d', occurred_at / 1000, 'unixepoch', 'localtime') WHERE occurred_day = '';");
    await executor.execute("DROP INDEX IF EXISTS idx_bills_occurred_at;");
    await executor.execute("DROP INDEX IF EXISTS idx_bills_category;");
    await executor.execute("DROP INDEX IF EXISTS idx_bills_account;");
    await _createBillIndexes(executor);
    await _ensureSettingsTable(executor);
  }

  // -------------------------------------------------------------- 账单（委托 BillRepository）

  Future<List<Bill>> queryBills({
    String? keyword,
    int? type,
    int? categoryId,
    int? accountId,
    DateTime? start,
    DateTime? endExclusive,
    int? limit,
  }) =>
      _billRepo.queryBills(
        keyword: keyword,
        type: type,
        categoryId: categoryId,
        accountId: accountId,
        start: start,
        endExclusive: endExclusive,
        limit: limit,
      );

  Future<void> insertBill(Bill bill) async {
    await _billRepo.insertBill(bill);
    notifyListeners();
  }

  Future<void> updateBill(Bill bill) async {
    await _billRepo.updateBill(bill);
    notifyListeners();
  }

  /// 软删除：只打时间戳，数据还在，可以撤销 / 回收站找回
  Future<void> deleteBill(int id) async {
    await _billRepo.deleteBill(id);
    notifyListeners();
  }

  /// 撤销删除 / 从回收站恢复
  Future<void> restoreBill(Bill bill) async {
    await _billRepo.restoreBill(bill);
    notifyListeners();
  }

  // -------------------------------------------------------------- 回收站

  /// 回收站保留天数；启动时清理更早的已删除账单。
  static const int recycleBinRetentionDays = kRecycleBinRetentionDays;

  Future<List<Bill>> queryDeletedBills() => _billRepo.queryDeletedBills();

  Future<int> purgeBill(int id) async {
    final int removed = await _billRepo.purgeBill(id);
    if (removed > 0) {
      notifyListeners();
    }
    return removed;
  }

  Future<int> purgeAllDeletedBills() async {
    final int removed = await _billRepo.purgeAllDeletedBills();
    if (removed > 0) {
      notifyListeners();
    }
    return removed;
  }

  Future<int> purgeExpiredDeletedBills(
      {int retentionDays = recycleBinRetentionDays}) {
    return _billRepo.purgeExpiredDeletedBills(retentionDays: retentionDays);
  }

  // -------------------------------------------------------------- 备份

  Future<BackupData> loadBackupData() => _billRepo.loadBackupData();

  Future<void> replaceAllData(BackupData data) async {
    await _billRepo.replaceAllData(data);
    await loadMeta();
  }

  // -------------------------------------------------------------- 账户 / 分类缓存

  /// 加载分类和账户（启动时调用一次，分类/账户变更后再调）
  Future<void> loadMeta() async {
    final List<Category> categories = await _catalogRepo.loadActiveCategories();
    categories_ = categories;
    catesById_ = <int, Category>{};
    for (final Category cate in categories_) {
      final int? id = cate.id;
      if (id != null) {
        catesById_[id] = cate;
      }
    }

    final List<Account> accounts = await _catalogRepo.loadAllAccounts();
    accounts_ = <Account>[];
    archivedAccounts_ = <Account>[];
    for (final Account account in accounts) {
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
    final bool ok = await _catalogRepo.insertCategory(cate);
    if (ok) {
      await loadMeta();
    }
    return ok;
  }

  /// 返回 false 表示改名后与已有分类重名
  Future<bool> updateCategory(Category cate) async {
    final bool ok = await _catalogRepo.updateCategory(cate);
    if (ok) {
      await loadMeta();
    }
    return ok;
  }

  /// 归档而不是硬删：历史账单通过 category_id 仍能显示原来的分类
  Future<void> archiveCategory(int id) async {
    await _catalogRepo.archiveCategory(id);
    await loadMeta();
  }

  Future<void> moveCategory(int id, int delta) async {
    await _catalogRepo.moveCategory(id, delta);
    await loadMeta();
  }

  // -------------------------------------------------------------- 账户维护

  /// 返回 false 表示已存在同名账户
  Future<bool> insertAccount(Account account) async {
    final bool ok = await _catalogRepo.insertAccount(account);
    if (ok) {
      await loadMeta();
    }
    return ok;
  }

  /// 返回 false 表示改名后与已有账户重名
  Future<bool> updateAccount(Account account) async {
    final bool ok = await _catalogRepo.updateAccount(account);
    if (ok) {
      await loadMeta();
    }
    return ok;
  }

  /// 归档而不是硬删：历史账单通过 account_id 仍能显示原来的账户
  Future<void> archiveAccount(int id) async {
    await _catalogRepo.archiveAccount(id);
    await loadMeta();
  }

  /// 恢复归档账户；返回 false 表示已有同名未归档账户
  Future<bool> unarchiveAccount(int id) async {
    final bool ok = await _catalogRepo.unarchiveAccount(id);
    await loadMeta();
    return ok;
  }

  /// 各账户当前余额（分）。由 BillRepository 现算，不落冗余字段。
  Future<Map<int, int>> accountBalancesCents() =>
      _billRepo.accountBalancesCents(allAccounts_);

  // -------------------------------------------------------------- 本机设置

  Future<String?> getSetting(String key) => _settingsRepo.getValue(key);

  Future<void> setSetting(String key, String value) =>
      _settingsRepo.setValue(key, value);
}
