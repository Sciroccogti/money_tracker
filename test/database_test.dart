import 'dart:io';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/database/account.dart';
import 'package:money_tracker/database/backup_format.dart';
import 'package:money_tracker/database/bill.dart';
import 'package:money_tracker/database/bill_repository.dart';
import 'package:money_tracker/database/category.dart';
import 'package:money_tracker/database/dbprovider.dart';
import 'package:money_tracker/database/export_service.dart';
import 'package:money_tracker/theme_controller.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfi, sqfliteFfiInit;

void main() {
  late DBProvider provider;
  late BackupData baseline;
  late Directory tempDir;

  setUpAll(() async {
    sqfliteFfiInit();
    sqflite.databaseFactory = databaseFactoryFfi;

    final String base = await sqflite.getDatabasesPath();
    final Directory exportDir = Directory('$base/export');
    if (await exportDir.exists()) {
      await exportDir.delete(recursive: true);
    }

    tempDir = await Directory.systemTemp.createTemp('money_tracker_db_test_');
    provider = await DBProvider.initForTesting(
        p.join(tempDir.path, 'money_tracker.db'));
    await provider.loadMeta();
    baseline = await provider.loadBackupData();
  });

  tearDownAll(() async {
    try {
      final sqflite.Database db = await provider.db;
      await db.close();
    } catch (_) {
      // 忽略关闭失败
    }
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {
      // Windows 上偶发文件占用，留给系统临时目录清理
    }
  });

  setUp(() async {
    await provider.replaceAllData(baseline);
  });

  test('新库带默认账户与分类，loadBackupData 能读全量', () async {
    expect(provider.accounts_.length, 4);
    expect(provider.accounts_.first.name, '现金');
    expect(provider.categories_.length, 18);
    expect(provider.categoriesOfType(0).length, 14);
    expect(provider.categoriesOfType(1).length, 4);

    final BackupData data = await provider.loadBackupData();
    expect(data.accounts.length, 4);
    expect(data.categories.length, 18);
    expect(data.bills, isEmpty);
  });

  test('新增/编辑/删除/撤销/彻底删除账单的完整闭环', () async {
    final int accountId = provider.accounts_.first.id!;
    final int categoryId = provider.categoriesOfType(0).first.id!;
    final int occurredAt = DateTime(2026, 12, 26, 12, 30).millisecondsSinceEpoch;

    await provider.insertBill(Bill(accountId, 0, 1234, occurredAt, '午饭',
        categoryId: categoryId));
    final Bill saved = (await provider.queryBills()).single;
    expect(saved.id, isNotNull);
    expect(saved.amountCents, 1234);
    expect(saved.categoryName, '餐饮');
    expect(saved.accountName, '现金');
    expect(saved.createdAt, greaterThan(0));

    final Map<int, int> before = await provider.accountBalancesCents();
    saved.amountCents = 2000;
    saved.note = '午饭+饮料';
    await provider.updateBill(saved);
    final Bill updated = (await provider.queryBills(keyword: '饮料')).single;
    expect(updated.amountCents, 2000);
    expect((await provider.accountBalancesCents())[accountId], before[accountId]! - 766);

    await provider.deleteBill(saved.id!);
    expect(await provider.queryBills(), isEmpty);
    final List<Bill> deleted = await provider.queryDeletedBills();
    expect(deleted.single.id, saved.id);
    expect(deleted.single.deletedAt, isNotNull);
    // 软删除后余额回到期初（这笔支出不再计入）
    expect((await provider.accountBalancesCents())[accountId],
        provider.accounts_.first.initialBalanceCents);

    await provider.restoreBill(deleted.single);
    expect((await provider.queryBills()).length, 1);
    expect(await provider.queryDeletedBills(), isEmpty);
    expect((await provider.accountBalancesCents())[accountId], before[accountId]! - 766);

    await provider.deleteBill(saved.id!);
    expect(await provider.purgeBill(saved.id!), 1);
    expect(await provider.queryDeletedBills(), isEmpty);
    expect(await provider.queryBills(), isEmpty);
  });

  test('彻底删除只作用于回收站里的账单', () async {
    final int accountId = provider.accounts_.first.id!;
    final int categoryId = provider.categoriesOfType(0).first.id!;
    final int at = DateTime(2026, 12, 26, 12).millisecondsSinceEpoch;

    await provider.insertBill(Bill(accountId, 0, 100, at, '要保留', categoryId: categoryId));
    await provider.insertBill(Bill(accountId, 0, 200, at, '要删掉', categoryId: categoryId));
    final Bill keep = (await provider.queryBills(keyword: '要保留')).single;
    final Bill drop = (await provider.queryBills(keyword: '要删掉')).single;

    // 未删除的账单不能被 purgeBill 误删
    expect(await provider.purgeBill(keep.id!), 0);
    expect((await provider.queryBills(keyword: '要保留')).length, 1);

    await provider.deleteBill(drop.id!);
    // 30 天保留期：刚删的不会被过期清理
    expect(await provider.purgeExpiredDeletedBills(), 0);
    expect((await provider.queryDeletedBills()).length, 1);

    final old = DateTime.now().millisecondsSinceEpoch -
        (DBProvider.recycleBinRetentionDays + 1) * Duration.millisecondsPerDay;
    final sqflite.Database db = await provider.db;
    await db.update('Bills', <String, Object?>{'deleted_at': old},
        where: 'id = ?', whereArgs: <Object?>[drop.id!]);
    expect(await provider.purgeExpiredDeletedBills(), 1);
    expect(await provider.queryDeletedBills(), isEmpty);
    expect((await provider.queryBills(keyword: '要保留')).length, 1);
  });

  test('完整备份包含归档账户/分类与回收站，恢复后原样回来', () async {
    final int accountId = provider.accounts_.first.id!;
    final int at = DateTime(2026, 12, 26, 12).millisecondsSinceEpoch;

    // 给「交通」(id = 2) 记一笔，再归档该分类和「银行卡」(id = 4)
    await provider.insertBill(Bill(accountId, 0, 700, at, '旧分类账单', categoryId: 2));
    await provider.archiveCategory(2);
    await provider.archiveAccount(4);
    await provider.insertBill(Bill(accountId, 0, 300, at, '要删的', categoryId: 1));
    final Bill toDelete = (await provider.queryBills(keyword: '要删的')).single;
    await provider.deleteBill(toDelete.id!);

    final BackupData backup = await provider.loadBackupData();
    expect(backup.accounts.any((Account a) => a.id == 4 && a.archived == 1), isTrue);
    expect(backup.categories.any((Category c) => c.id == 2 && c.archived == 1), isTrue);
    expect(backup.bills.any((Bill b) => b.id == toDelete.id && b.deletedAt != null), isTrue);

    // 经过 JSON 往返，确认备份不丢数据
    final BackupData decoded = BackupCodec.decode(BackupCodec.encode(backup));
    expect(decoded.accounts.length, backup.accounts.length);
    expect(decoded.categories.length, backup.categories.length);
    expect(decoded.bills.length, backup.bills.length);
    expect(decoded.bills.map((Bill b) => b.id).toSet(),
        backup.bills.map((Bill b) => b.id).toSet());

    // 恢复前又改乱了：新增一笔 + 归档另一个分类
    await provider.insertBill(Bill(accountId, 0, 999, at, '恢复后应消失', categoryId: 1));
    await provider.archiveCategory(3);

    await provider.replaceAllData(decoded);

    expect(await provider.queryBills(keyword: '恢复后应消失'), isEmpty);
    expect(provider.categories_.any((Category c) => c.id == 3), isTrue);
    expect(provider.categories_.any((Category c) => c.id == 2), isFalse);
    expect(provider.archivedAccounts_.any((Account a) => a.id == 4), isTrue);
    final Bill restoredBill = (await provider.queryBills(keyword: '旧分类账单')).single;
    expect(restoredBill.categoryName, '交通');
    expect((await provider.queryDeletedBills()).any((Bill b) => b.id == toDelete.id), isTrue);
    expect(provider.accounts_.length, backup.activeAccountCount);
    expect(provider.categories_.length, backup.activeCategoryCount);

    // AUTOINCREMENT 从导入数据的最大 id 之后继续，不沿用旧序列
    final int maxBillId =
        backup.bills.map((Bill b) => b.id!).reduce((int a, int b) => a > b ? a : b);
    await provider.insertBill(Bill(accountId, 0, 1, at, '恢复后的新账单', categoryId: 1));
    final Bill newest = (await provider.queryBills(keyword: '恢复后的新账单')).single;
    expect(newest.id, maxBillId + 1);
  });

  test('恢复中途失败时整个事务回滚，原数据不变', () async {
    final int accountId = provider.accounts_.first.id!;
    final int at = DateTime(2026, 12, 26, 12).millisecondsSinceEpoch;
    await provider.insertBill(Bill(accountId, 0, 100, at, '恢复前的证据', categoryId: 1));
    final BackupData original = await provider.loadBackupData();

    // 构造一份数据库约束会拒绝的数据：未归档账户重名（绕过 codec 校验直接测事务）
    final BackupData bad = BackupData(
      accounts: <Account>[
        ...original.accounts,
        Account('现金', id: 999, type: 0, archived: 0),
      ],
      categories: original.categories,
      bills: original.bills,
    );

    await expectLater(
      provider.replaceAllData(bad),
      throwsA(isA<sqflite.DatabaseException>()),
    );

    final BackupData after = await provider.loadBackupData();
    expect(after.accounts.length, original.accounts.length);
    expect(after.bills.any((Bill b) => b.note == '恢复前的证据'), isTrue);
    expect(provider.accounts_.any((Account a) => a.name == '现金'), isTrue);
    expect((await provider.queryBills(keyword: '恢复前的证据')).length, 1);
  });

  test('恢复前快照：保留最近 5 份，按时间从新到旧列出', () async {
    final DateTime baseTime = DateTime(2026, 1, 1, 12);
    for (int i = 0; i < 7; i++) {
      await ExportService.writeSnapshot('{"i":$i}',
          now: baseTime.add(Duration(seconds: i)));
    }
    final List<BackupFileInfo> backups = await ExportService.listLocalBackups();
    final List<BackupFileInfo> snapshots =
        backups.where((BackupFileInfo b) => b.isPreRestore).toList();
    expect(snapshots.length, 5);
    expect(snapshots.first.name, 'pre_restore_20260101_120006.json');
    expect(snapshots.last.name, 'pre_restore_20260101_120002.json');
    expect(snapshots.any((BackupFileInfo b) => b.name.contains('120000')), isFalse);
    expect(await File(snapshots.first.path).readAsString(), '{"i":6}');
    expect(await File(snapshots.last.path).readAsString(), '{"i":2}');
  });

  test('v5 新库：occurred_day 列、部分索引、Settings 表就位', () async {
    final sqflite.Database db = await provider.db;
    final List<Map<String, Object?>> columns =
        await db.rawQuery("PRAGMA table_info(Bills)");
    expect(columns.any((Map<String, Object?> c) => c['name'] == 'occurred_day'),
        isTrue);

    final List<Map<String, Object?>> rows = await db.rawQuery(
        "SELECT name, sql FROM sqlite_master WHERE type = 'index' "
        "AND name LIKE 'idx_bills_%'");
    final Set<String> names =
        rows.map((Map<String, Object?> r) => r['name'] as String).toSet();
    expect(
        names,
        containsAll(<String>[
          'idx_bills_live_day',
          'idx_bills_live_category_day',
          'idx_bills_live_account_day',
          'idx_bills_live_account_type',
          'idx_bills_deleted_at',
        ]));
    expect(
        names.intersection(<String>{
          'idx_bills_occurred_at',
          'idx_bills_category',
          'idx_bills_account',
        }),
        isEmpty);
    for (final Map<String, Object?> row in rows) {
      expect((row['sql'] as String).toLowerCase(), contains('where deleted_at'));
    }
  });

  test('queryBills 按 occurred_day 过滤，不再临时换算 occurredAt', () async {
    final int at = DateTime(2026, 1, 1, 0, 30).millisecondsSinceEpoch;
    await provider.insertBill(Bill(1, 0, 100, at, '年末账单',
        categoryId: 1, occurredDay: '2025-12-31'));
    await provider.insertBill(Bill(1, 0, 200, at + 60000, '年初账单',
        categoryId: 1, occurredDay: '2026-01-01'));

    final List<Bill> december = await provider.queryBills(
        start: DateTime(2025, 12, 31), endExclusive: DateTime(2026, 1, 1));
    expect(december.single.note, '年末账单');
    final List<Bill> january = await provider.queryBills(
        start: DateTime(2026, 1, 1), endExclusive: DateTime(2026, 2, 1));
    expect(january.single.note, '年初账单');
    expect(january.single.occurredDay, '2026-01-01');
  });

  test('写入不变量：金额、类型、分类归属、转账双账户、归档账户', () async {
    final int accountId = provider.accounts_.first.id!;
    final int otherAccountId = provider.accounts_[1].id!;
    final int expenseCat = provider.categoriesOfType(0).first.id!;
    final int incomeCat = provider.categoriesOfType(1).first.id!;
    final int at = DateTime(2026, 12, 26, 12).millisecondsSinceEpoch;

    Future<void> rejects(Bill bill, String messagePart) async {
      await expectLater(
        provider.insertBill(bill),
        throwsA(isA<LedgerValidationException>().having(
            (LedgerValidationException e) => e.message,
            'message',
            contains(messagePart))),
      );
      expect(await provider.queryBills(keyword: bill.note), isEmpty,
          reason: '校验失败不能写入半条数据');
    }

    await rejects(
        Bill(accountId, 0, 0, at, '零金额', categoryId: expenseCat), '金额必须大于 0');
    await rejects(
        Bill(accountId, 0, 100, at, '账户不存在', categoryId: expenseCat)
          ..accountId = 999,
        '所选账户不存在');
    await rejects(Bill(accountId, 0, 100, at, '缺少分类'), '请选择分类');
    await rejects(
        Bill(accountId, 0, 100, at, '分类不存在', categoryId: 999), '所选分类不存在');
    await rejects(
        Bill(accountId, 0, 100, at, '类型不匹配', categoryId: incomeCat),
        '分类与收支类型不匹配');
    await rejects(
        Bill(accountId, 0, 100, at, '支出带转入',
            categoryId: expenseCat, transferAccountId: otherAccountId),
        '非转账账单不能设置转入账户');
    await rejects(
        Bill(accountId, 2, 100, at, '缺转入账户'), '请选择转入账户');
    await rejects(
        Bill(accountId, 2, 100, at, '同账户转账', transferAccountId: accountId),
        '转出和转入不能是同一个账户');
    await rejects(
        Bill(accountId, 2, 100, at, '转账带分类',
            categoryId: expenseCat, transferAccountId: otherAccountId),
        '转账不能选择分类');
    await rejects(
        Bill(accountId, 3, 100, at, '未知类型', categoryId: expenseCat),
        '不支持的账单类型');
    await rejects(
        Bill(accountId, 0, 100, at, '未选转入', transferAccountId: 999),
        '非转账账单不能设置转入账户');

    // 归档账户不能再用于新账单（历史账单的账户 id 例外，见 updateBill）
    await provider.archiveAccount(4);
    await rejects(
        Bill(4, 0, 100, at, '归档账户', categoryId: expenseCat),
        '已归档');
    await rejects(
        Bill(accountId, 2, 100, at, '转入已归档',
            transferAccountId: 4),
        '转入账户已归档');

    // 合法的转账应当通过校验
    await provider.insertBill(Bill(accountId, 2, 500, at, '有效转账',
        transferAccountId: otherAccountId));
    final Bill saved = (await provider.queryBills(keyword: '有效转账')).single;
    expect(saved.type, 2);
    expect(saved.transferAccountId, otherAccountId);
    expect(saved.categoryId, isNull);
    expect(saved.occurredDay, isNotEmpty);
  });

  test('updateBill 保持 createdAt、校验不变量，未知 id 明确报错', () async {
    final int at = DateTime(2026, 12, 26, 12).millisecondsSinceEpoch;
    final int incomeCat = provider.categoriesOfType(1).first.id!;
    await provider.insertBill(Bill(1, 0, 100, at, '原始备注', categoryId: 1));
    final Bill saved = (await provider.queryBills(keyword: '原始备注')).single;
    final int created = saved.createdAt;
    expect(created, greaterThan(0));

    await provider.updateBill(Bill(
      1,
      0,
      250,
      at,
      '已修改',
      id: saved.id,
      categoryId: 1,
      occurredDay: '2026-11-30',
    ));
    final Bill after = (await provider.queryBills(keyword: '已修改')).single;
    expect(after.amountCents, 250);
    expect(after.occurredDay, '2026-11-30');
    expect(after.createdAt, created, reason: 'updated_at 变、created_at 不能变');

    await expectLater(
      provider.updateBill(
          Bill(1, 0, 1, at, '不存在', id: 999999, categoryId: 1)),
      throwsA(isA<LedgerValidationException>()
          .having((LedgerValidationException e) => e.message, 'message', contains('不存在'))),
    );
    await expectLater(
      provider.updateBill(
          Bill(1, 0, 1, at, '类型错', id: saved.id, categoryId: incomeCat)),
      throwsA(isA<LedgerValidationException>()),
    );
  });

  test('Settings 持久化：ThemeController 读写 + 恢复备份不清主题', () async {
    expect(await provider.getSetting(ThemeController.settingKey), isNull);
    await provider.setSetting(ThemeController.settingKey, 'dark');
    await ThemeController.instance.load();
    expect(ThemeController.instance.mode, ThemeMode.dark);

    await ThemeController.instance.setMode(ThemeMode.light);
    expect(await provider.getSetting(ThemeController.settingKey), 'light');
    expect(ThemeController.instance.mode, ThemeMode.light);

    await provider.replaceAllData(baseline);
    expect(await provider.getSetting(ThemeController.settingKey), 'light');
    await ThemeController.instance.setMode(ThemeMode.system);
  });
}
