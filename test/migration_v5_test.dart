import 'dart:io';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/database/bill.dart';
import 'package:money_tracker/database/dbprovider.dart';
import 'package:money_tracker/theme_controller.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfi, sqfliteFfiInit;

/// v4 时代的真实 schema + 数据，用来验证「真数据库升级」而不是只测 SQL 片段。
Future<void> _createV4Database(String path,
    {required int t1, required int t2, required int t3}) async {
  final sqflite.Database db = await sqflite.databaseFactory.openDatabase(
    path,
    options: sqflite.OpenDatabaseOptions(
      version: 4,
      onCreate: (sqflite.Database db, int version) async {
        await db.execute("CREATE TABLE Accounts ("
            "id INTEGER PRIMARY KEY AUTOINCREMENT,"
            "name TEXT NOT NULL,"
            "type INTEGER NOT NULL DEFAULT 0,"
            "sort_order INTEGER NOT NULL DEFAULT 0,"
            "archived INTEGER NOT NULL DEFAULT 0,"
            "initial_balance_cents INTEGER NOT NULL DEFAULT 0"
            ");");
        await db.execute("CREATE TABLE Categories ("
            "id INTEGER PRIMARY KEY AUTOINCREMENT,"
            "name TEXT NOT NULL,"
            "type INTEGER NOT NULL DEFAULT 0,"
            "icon TEXT,"
            "sort_order INTEGER NOT NULL DEFAULT 0,"
            "archived INTEGER NOT NULL DEFAULT 0"
            ");");
        await db.execute("CREATE TABLE Bills ("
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
        await db.execute(
            "CREATE INDEX idx_bills_occurred_at ON Bills(occurred_at);");
        await db.execute(
            "CREATE INDEX idx_bills_category ON Bills(category_id, occurred_at);");
        await db.execute("CREATE INDEX idx_bills_account ON Bills(account_id);");
        await db.execute("CREATE UNIQUE INDEX idx_categories_name_type "
            "ON Categories(name, type) WHERE archived = 0;");
        await db.execute("CREATE UNIQUE INDEX idx_accounts_name "
            "ON Accounts(name) WHERE archived = 0;");

        await db.insert("Accounts", <String, Object?>{
          "id": 1,
          "name": "现金",
          "type": 0,
          "sort_order": 0,
          "archived": 0,
          "initial_balance_cents": 10000,
        });
        await db.insert("Accounts", <String, Object?>{
          "id": 2,
          "name": "支付宝",
          "type": 3,
          "sort_order": 1,
          "archived": 0,
          "initial_balance_cents": 0,
        });
        await db.insert("Categories", <String, Object?>{
          "id": 1,
          "name": "餐饮",
          "type": 0,
          "icon": "餐饮",
          "sort_order": 0,
          "archived": 0,
        });
        await db.insert("Categories", <String, Object?>{
          "id": 2,
          "name": "工资",
          "type": 1,
          "icon": "工资条",
          "sort_order": 0,
          "archived": 0,
        });
        await db.insert("Bills", <String, Object?>{
          "id": 1,
          "account_id": 1,
          "transfer_account_id": null,
          "type": 0,
          "amount_cents": 1234,
          "occurred_at": t1,
          "category_id": 1,
          "note": "旧消费",
          "refund_of": null,
          "deleted_at": null,
          "created_at": t1,
          "updated_at": t1,
        });
        await db.insert("Bills", <String, Object?>{
          "id": 2,
          "account_id": 1,
          "transfer_account_id": null,
          "type": 1,
          "amount_cents": 500000,
          "occurred_at": t3,
          "category_id": 2,
          "note": "旧工资",
          "refund_of": null,
          "deleted_at": null,
          "created_at": t3,
          "updated_at": t3,
        });
        await db.insert("Bills", <String, Object?>{
          "id": 3,
          "account_id": 1,
          "transfer_account_id": 2,
          "type": 2,
          "amount_cents": 500,
          "occurred_at": t2,
          "category_id": null,
          "note": "旧转账",
          "refund_of": null,
          "deleted_at": null,
          "created_at": t2,
          "updated_at": t2,
        });
      },
    ),
  );
  await db.close();
}

void main() {
  test('真实 v4 数据库升级到 v5：数据保留、日期键回填、索引替换、Settings 可用', () async {
    sqfliteFfiInit();
    sqflite.databaseFactory = databaseFactoryFfi;

    final Directory dir =
        await Directory.systemTemp.createTemp('money_tracker_migration_');
    final String path = p.join(dir.path, 'money_tracker.db');
    final int t1 = DateTime(2026, 1, 1, 0, 30).millisecondsSinceEpoch;
    final int t2 = DateTime(2025, 12, 31, 23, 30).millisecondsSinceEpoch;
    final int t3 = DateTime(2026, 6, 15, 12).millisecondsSinceEpoch;

    await _createV4Database(path, t1: t1, t2: t2, t3: t3);

    final DBProvider provider = await DBProvider.initForTesting(path);
    await provider.loadMeta();

    final List<Bill> bills = await provider.queryBills();
    expect(bills.length, 3, reason: '升级不能丢账单');
    final Map<String, Bill> byNote = <String, Bill>{
      for (final Bill bill in bills) bill.note: bill,
    };
    expect(byNote['旧消费']!.occurredDay, '2026-01-01');
    expect(byNote['旧工资']!.occurredDay, dayKeyFromMillis(t3));
    expect(byNote['旧转账']!.occurredDay, dayKeyFromMillis(t2));
    expect(byNote['旧消费']!.amountCents, 1234);
    expect(byNote['旧消费']!.categoryName, '餐饮');
    expect(byNote['旧转账']!.transferAccountId, 2);
    expect(byNote['旧消费']!.createdAt, t1);

    expect(provider.accounts_.length, 2);
    expect(provider.accounts_.first.name, '现金');
    final Map<int, int> balances = await provider.accountBalancesCents();
    expect(balances[1], 10000 + 500000 - 1234 - 500);
    expect(balances[2], 500);

    // 日期过滤使用迁移回填后的 occurred_day
    final List<Bill> january = await provider.queryBills(
        start: DateTime(2026, 1, 1), endExclusive: DateTime(2026, 2, 1));
    expect(january.single.note, '旧消费');
    final List<Bill> december = await provider.queryBills(
        start: DateTime(2025, 12, 1), endExclusive: DateTime(2026, 1, 1));
    expect(december.single.note, '旧转账');

    final sqflite.Database db = await provider.db;
    final List<Map<String, Object?>> columns =
        await db.rawQuery("PRAGMA table_info(Bills)");
    final Map<String, Map<String, Object?>> columnInfo = <String, Map<String, Object?>>{
      for (final Map<String, Object?> c in columns) c['name'] as String: c,
    };
    expect(columnInfo.containsKey('occurred_day'), isTrue);
    expect(columnInfo['occurred_day']!['notnull'], 1);

    final List<Map<String, Object?>> indexRows = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'index' AND name LIKE 'idx_bills_%'");
    final Set<String> indexNames =
        indexRows.map((Map<String, Object?> r) => r['name'] as String).toSet();
    expect(
        indexNames,
        containsAll(<String>[
          'idx_bills_live_day',
          'idx_bills_live_category_day',
          'idx_bills_live_account_day',
          'idx_bills_live_account_type',
          'idx_bills_deleted_at',
        ]));
    expect(
        indexNames.any((String n) =>
            n == 'idx_bills_occurred_at' ||
            n == 'idx_bills_category' ||
            n == 'idx_bills_account'),
        isFalse);

    // Settings 表由迁移创建，主题读写正常
    expect(await provider.getSetting(ThemeController.settingKey), isNull);
    await ThemeController.instance.load();
    expect(ThemeController.instance.mode, ThemeMode.system);
    await ThemeController.instance.setMode(ThemeMode.dark);
    expect(await provider.getSetting(ThemeController.settingKey), 'dark');
    expect(ThemeController.instance.mode, ThemeMode.dark);

    await db.close();
    try {
      await dir.delete(recursive: true);
    } catch (_) {
      // 临时目录清理失败不影响断言结果
    }
  });
}
