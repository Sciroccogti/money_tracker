import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/database/account.dart';
import 'package:money_tracker/database/backup_format.dart';
import 'package:money_tracker/database/bill.dart';
import 'package:money_tracker/database/category.dart';
import 'package:money_tracker/database/dbprovider.dart';
import 'package:money_tracker/database/export_service.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfi, sqfliteFfiInit;

void main() {
  late DBProvider provider;
  late BackupData baseline;

  setUpAll(() async {
    sqfliteFfiInit();
    sqflite.databaseFactory = databaseFactoryFfi;

    final String base = await sqflite.getDatabasesPath();
    final Directory exportDir = Directory('$base/export');
    if (await exportDir.exists()) {
      await exportDir.delete(recursive: true);
    }
    await sqflite.deleteDatabase('$base/money_tracker.db');

    provider = await DBProvider.getInstanceAndInit();
    await provider.loadMeta();
    baseline = await provider.loadBackupData();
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
}
