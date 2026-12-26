import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/database/account.dart';
import 'package:money_tracker/database/backup_format.dart';
import 'package:money_tracker/database/bill.dart';
import 'package:money_tracker/database/category.dart';

final int _t0 = DateTime(2026, 12, 1, 8, 30).millisecondsSinceEpoch;

BackupData _sample() {
  return BackupData(
    exportedAt: DateTime(2026, 12, 26, 9, 30),
    accounts: <Account>[
      Account('现金', id: 1, type: 0, sortOrder: 0, initialBalanceCents: 100000),
      Account('旧银行卡',
          id: 2, type: 1, sortOrder: 1, archived: 1, initialBalanceCents: -5000),
      Account('支付宝',
          id: 3, type: 3, sortOrder: 2, initialBalanceCents: 0),
    ],
    categories: <Category>[
      Category('餐饮', id: 1, type: 0, icon: '餐饮', sortOrder: 0),
      Category('旧分类', id: 2, type: 0, icon: '购物', sortOrder: 1, archived: 1),
      Category('工资', id: 3, type: 1, icon: '工资条', sortOrder: 0),
    ],
    bills: <Bill>[
      Bill(1, 0, 1234, _t0, '午饭,带"引号"\n换行',
          id: 1, categoryId: 1, createdAt: _t0, updatedAt: _t0),
      Bill(1, 2, 500, _t0 + 1000, '还信用卡',
          id: 2, transferAccountId: 2, createdAt: _t0, updatedAt: _t0),
      Bill(2, 1, 500000, _t0 + 2000, '工资',
          id: 3, categoryId: 3, createdAt: _t0, updatedAt: _t0 + 5),
      Bill(1, 0, 888, _t0 + 3000, '已删',
          id: 4,
          categoryId: 2,
          deletedAt: _t0 + 4000,
          createdAt: _t0,
          updatedAt: _t0 + 4000),
      Bill(1, 0, 600, _t0 + 5000, '退款',
          id: 5, categoryId: 1, refundOf: 1, createdAt: _t0, updatedAt: _t0),
    ],
  );
}

Map<String, dynamic> _map() =>
    jsonDecode(BackupCodec.encode(_sample())) as Map<String, dynamic>;

void _expectInvalid(Map<String, dynamic> map, String messagePart) {
  expect(
    () => BackupCodec.decode(jsonEncode(map)),
    throwsA(isA<BackupFormatException>().having(
        (BackupFormatException error) => error.message, 'message', contains(messagePart))),
  );
}

void main() {
  test('encode → decode 往返保留所有字段（含归档与回收站）', () {
    final String json =
        BackupCodec.encode(_sample(), now: DateTime(2026, 12, 26, 9, 30));
    final Map<String, dynamic> map = jsonDecode(json) as Map<String, dynamic>;
    expect(map['app'], 'money_tracker');
    expect(map['formatVersion'], kBackupFormatVersion);
    expect(map['schemaVersion'], kDbVersion);
    expect(map['counts'], <String, int>{'bills': 5, 'accounts': 3, 'categories': 3});

    final BackupData decoded = BackupCodec.decode(json);
    expect(decoded.exportedAt, DateTime(2026, 12, 26, 9, 30));
    expect(decoded.accounts.length, 3);
    expect(decoded.categories.length, 3);
    expect(decoded.bills.length, 5);

    final Account archivedAccount = decoded.accounts[1];
    expect(archivedAccount.id, 2);
    expect(archivedAccount.name, '旧银行卡');
    expect(archivedAccount.archived, 1);
    expect(archivedAccount.initialBalanceCents, -5000);

    expect(decoded.categories[1].name, '旧分类');
    expect(decoded.categories[1].icon, '购物');
    expect(decoded.categories[1].archived, 1);

    final Bill deleted = decoded.bills[3];
    expect(deleted.note, '已删');
    expect(deleted.deletedAt, _t0 + 4000);
    expect(deleted.categoryId, 2);
    expect(decoded.bills[0].note, '午饭,带"引号"\n换行');
    expect(decoded.bills[0].amountCents, 1234);
    expect(decoded.bills[0].occurredDay, dayKeyFromMillis(_t0));
    expect(map['bills'][0]['occurred_day'], dayKeyFromMillis(_t0));
    expect(decoded.bills[1].transferAccountId, 2);
    expect(decoded.bills[2].updatedAt, _t0 + 5);
    expect(decoded.bills[4].refundOf, 1);

    expect(decoded.activeBillCount, 4);
    expect(decoded.deletedBillCount, 1);
    expect(decoded.activeAccountCount, 2);
    expect(decoded.archivedAccountCount, 1);
    expect(decoded.activeCategoryCount, 2);
  });

  test('兼容 0.1.2 导出的旧格式：没有 formatVersion，账户/分类是 camelCase', () {
    final Map<String, dynamic> map = _map();
    map['schemaVersion'] = 4;
    map.remove('formatVersion');
    map.remove('exportedAt');
    for (final dynamic item in map['bills'] as List<dynamic>) {
      (item as Map<String, dynamic>).remove('occurred_day');
    }
    for (final dynamic item in map['accounts'] as List<dynamic>) {
      final Map<String, dynamic> account = item as Map<String, dynamic>;
      account['sort_order'] = account.remove('sortOrder');
      account['initial_balance_cents'] = account.remove('initialBalanceCents');
    }
    for (final dynamic item in map['categories'] as List<dynamic>) {
      final Map<String, dynamic> category = item as Map<String, dynamic>;
      category['sort_order'] = category.remove('sortOrder');
    }

    final BackupData decoded = BackupCodec.decode(jsonEncode(map));
    expect(decoded.exportedAt, isNull);
    expect(decoded.accounts.length, 3);
    expect(decoded.accounts[1].archived, 1);
    expect(decoded.accounts[1].initialBalanceCents, -5000);
    expect(decoded.categories[1].icon, '购物');
    expect(decoded.bills.length, 5);
    expect(decoded.bills[3].deletedAt, _t0 + 4000);
    expect(decoded.bills[0].occurredDay, dayKeyFromMillis(_t0));
  });

  test('camelCase 账户/分类字段也能读（新版格式），带 BOM 也能读', () {
    final String json = BackupCodec.encode(_sample());
    final BackupData decoded = BackupCodec.decode('\uFEFF$json');
    expect(decoded.accounts[0].initialBalanceCents, 100000);
    expect(decoded.categories[0].icon, '餐饮');
  });

  test('同名的归档账户/归档分类允许重复，同名的未归档不允许', () {
    final Map<String, dynamic> map = _map();
    final List<dynamic> accounts = map['accounts'] as List<dynamic>;
    (accounts[1] as Map<String, dynamic>)['name'] = '现金';
    // 两个都归档的同名账户：合法
    (accounts[0] as Map<String, dynamic>)['archived'] = 1;
    expect(BackupCodec.decode(jsonEncode(map)).accounts.length, 3);
  });

  test('同名但收支类型不同的分类允许', () {
    final Map<String, dynamic> map = _map();
    final List<dynamic> categories = map['categories'] as List<dynamic>;
    (categories[2] as Map<String, dynamic>)['name'] = '餐饮'; // 收入类型
    expect(BackupCodec.decode(jsonEncode(map)).categories.length, 3);
  });

  test('非 JSON / 空文件 / 非本应用备份被拒绝', () {
    expect(
      () => BackupCodec.decode('这不是 JSON'),
      throwsA(isA<BackupFormatException>()
          .having((BackupFormatException e) => e.message, 'message', contains('不是有效的 JSON'))),
    );
    expect(
      () => BackupCodec.decode('   '),
      throwsA(isA<BackupFormatException>()
          .having((BackupFormatException e) => e.message, 'message', contains('空的'))),
    );
    final Map<String, dynamic> map = _map()..['app'] = 'other_app';
    _expectInvalid(map, '不是 money_tracker');
  });

  test('拒绝来自未来或过旧 schema / 格式版本的备份', () {
    final Map<String, dynamic> future = _map()..['schemaVersion'] = kDbVersion + 1;
    _expectInvalid(future, '当前只支持');

    final Map<String, dynamic> old = _map()..['schemaVersion'] = 1;
    _expectInvalid(old, '当前只支持');

    final Map<String, dynamic> futureFormat = _map()..['formatVersion'] = 2;
    _expectInvalid(futureFormat, '备份格式版本');
  });

  test('拒绝缺表、字段类型不对、非法 id', () {
    final Map<String, dynamic> missingBills = _map()..remove('bills');
    _expectInvalid(missingBills, '缺少 bills 列表');

    final Map<String, dynamic> badAccounts = _map()..['accounts'] = 'oops';
    _expectInvalid(badAccounts, '缺少 accounts 列表');

    final Map<String, dynamic> stringId = _map();
    (stringId['accounts'] as List<dynamic>)[0] = Map<String, dynamic>.from(
        (stringId['accounts'] as List<dynamic>)[0] as Map<String, dynamic>)
      ..['id'] = '1';
    _expectInvalid(stringId, '应为整数');

    final Map<String, dynamic> missingId = _map();
    ((missingId['bills'] as List<dynamic>)[0] as Map<String, dynamic>).remove('id');
    _expectInvalid(missingId, 'bills[0].id 缺失');

    final Map<String, dynamic> emptyName = _map();
    ((emptyName['accounts'] as List<dynamic>)[0] as Map<String, dynamic>)['name'] = '  ';
    _expectInvalid(emptyName, 'name 不能为空');

    final Map<String, dynamic> duplicateAccountId = _map();
    ((duplicateAccountId['accounts'] as List<dynamic>)[1] as Map<String, dynamic>)['id'] = 1;
    _expectInvalid(duplicateAccountId, '账户 id 重复');

    final Map<String, dynamic> duplicateBillId = _map();
    ((duplicateBillId['bills'] as List<dynamic>)[1] as Map<String, dynamic>)['id'] = 1;
    _expectInvalid(duplicateBillId, '账单 id 重复');
  });

  test('拒绝非法的账户、分类、金额、类型', () {
    final Map<String, dynamic> activeDuplicate = _map();
    ((activeDuplicate['accounts'] as List<dynamic>)[2] as Map<String, dynamic>)['name'] = '现金';
    _expectInvalid(activeDuplicate, '未归档账户里有重名');

    final Map<String, dynamic> badAccountType = _map();
    ((badAccountType['accounts'] as List<dynamic>)[0] as Map<String, dynamic>)['type'] = 9;
    _expectInvalid(badAccountType, '不是支持的账户类型');

    final Map<String, dynamic> badArchived = _map();
    ((badArchived['accounts'] as List<dynamic>)[0] as Map<String, dynamic>)['archived'] = 2;
    _expectInvalid(badArchived, 'archived 只能是 0 或 1');

    final Map<String, dynamic> badCategoryType = _map();
    ((badCategoryType['categories'] as List<dynamic>)[0] as Map<String, dynamic>)['type'] = 2;
    _expectInvalid(badCategoryType, '只能是 0(支出) 或 1(收入)');

    final Map<String, dynamic> duplicateCategory = _map();
    ((duplicateCategory['categories'] as List<dynamic>)[1] as Map<String, dynamic>)
      ..['name'] = '餐饮'
      ..['archived'] = 0;
    _expectInvalid(duplicateCategory, '同类型下未归档的分类重名');

    final Map<String, dynamic> badIcon = _map();
    ((badIcon['categories'] as List<dynamic>)[0] as Map<String, dynamic>)['icon'] = 123;
    _expectInvalid(badIcon, 'icon 应为字符串');

    final Map<String, dynamic> zeroAmount = _map();
    ((zeroAmount['bills'] as List<dynamic>)[0] as Map<String, dynamic>)['amount_cents'] = 0;
    _expectInvalid(zeroAmount, 'amount_cents 必须大于 0');

    final Map<String, dynamic> floatAmount = _map();
    ((floatAmount['bills'] as List<dynamic>)[0] as Map<String, dynamic>)['amount_cents'] = 12.5;
    _expectInvalid(floatAmount, '应为整数');

    final Map<String, dynamic> badBillType = _map();
    ((badBillType['bills'] as List<dynamic>)[0] as Map<String, dynamic>)['type'] = 3;
    _expectInvalid(badBillType, '只能是 0(支出)');

    final Map<String, dynamic> badNote = _map();
    ((badNote['bills'] as List<dynamic>)[0] as Map<String, dynamic>)['note'] = 42;
    _expectInvalid(badNote, 'note 应为字符串');
  });

  test('拒绝断裂的引用与非法转账', () {
    final Map<String, dynamic> missingAccount = _map();
    ((missingAccount['bills'] as List<dynamic>)[0] as Map<String, dynamic>)['account_id'] = 999;
    _expectInvalid(missingAccount, '不存在的账户 999');

    final Map<String, dynamic> missingCategory = _map();
    ((missingCategory['bills'] as List<dynamic>)[0] as Map<String, dynamic>)['category_id'] = 999;
    _expectInvalid(missingCategory, '不存在的分类 999');

    final Map<String, dynamic> missingTransfer = _map();
    ((missingTransfer['bills'] as List<dynamic>)[1] as Map<String, dynamic>)['transfer_account_id'] = null;
    _expectInvalid(missingTransfer, '缺少转入账户');

    final Map<String, dynamic> sameTransfer = _map();
    ((sameTransfer['bills'] as List<dynamic>)[1] as Map<String, dynamic>)['transfer_account_id'] = 1;
    _expectInvalid(sameTransfer, '转出和转入账户不能相同');

    final Map<String, dynamic> badTransferRef = _map();
    ((badTransferRef['bills'] as List<dynamic>)[1] as Map<String, dynamic>)['transfer_account_id'] = 999;
    _expectInvalid(badTransferRef, '不存在的账户 999');
  });

  test('counts 与实际数量不一致时拒绝（防止被截断或篡改的文件）', () {
    final Map<String, dynamic> map = _map();
    (map['counts'] as Map<String, dynamic>)['bills'] = 99;
    _expectInvalid(map, 'counts.bills');
  });

  test('occurred_day 必须是 YYYY-MM-DD；缺省时由 occurred_at 推导（旧备份）', () {
    final Map<String, dynamic> missing = _map();
    ((missing['bills'] as List<dynamic>)[0] as Map<String, dynamic>)
        .remove('occurred_day');
    final BackupData decoded = BackupCodec.decode(jsonEncode(missing));
    expect(decoded.bills[0].occurredDay, dayKeyFromMillis(_t0));

    final Map<String, dynamic> badFormat = _map();
    ((badFormat['bills'] as List<dynamic>)[0]
        as Map<String, dynamic>)['occurred_day'] = '2026/12/01';
    _expectInvalid(badFormat, 'occurred_day 应为 YYYY-MM-DD');

    final Map<String, dynamic> wrongType = _map();
    ((wrongType['bills'] as List<dynamic>)[0]
        as Map<String, dynamic>)['occurred_day'] = 20261201;
    _expectInvalid(wrongType, 'occurred_day 应为 YYYY-MM-DD');
  });

  test('三种空列表的合法备份可以被解析', () {
    final BackupData empty = BackupData(
        accounts: <Account>[], categories: <Category>[], bills: <Bill>[]);
    final BackupData decoded = BackupCodec.decode(BackupCodec.encode(empty));
    expect(decoded.accounts, isEmpty);
    expect(decoded.categories, isEmpty);
    expect(decoded.bills, isEmpty);
  });
}
