/*
 * @file backup_format.dart
 * @brief JSON 备份格式 v1：编码、解码与校验。纯 Dart，不依赖 Flutter / 数据库。
 * @date 2026-12-26
 */

import 'dart:convert';

import 'account.dart';
import 'bill.dart';
import 'category.dart';

/// 数据库版本。
/// v1 → v2：分类区分收支、金额改存「分」、账单存分类 id、加账户维度、加软删除。
/// v2 → v3：账户加期初余额（转账双账户 + 账户余额功能）。
/// v3 → v4：分类/账户去重后加唯一约束，防止同名。
/// v4 → v5：账单加本地日期键 `occurred_day`（回填历史数据）、加 `Settings` 表、
/// 用部分索引替换旧的整表索引。
const int kDbVersion = 5;

/// 备份文件格式版本（文件自身的结构，不等同于数据库 schema 版本）。
/// v1：app / formatVersion / schemaVersion / exportedAt / counts / accounts / categories / bills。
const int kBackupFormatVersion = 1;

/// 单份备份的大小上限（原生选文件时也会按这个值拦截一次）。
const int kBackupMaxBytes = 20 * 1024 * 1024;

/// 备份数据不是本应用的、结构不合法、引用不一致等错误。
class BackupFormatException implements Exception {
  final String message;

  const BackupFormatException(this.message);

  @override
  String toString() => message;
}

/// 一次完整备份的全部内容：含已归档账户/分类、含回收站里的账单。
class BackupData {
  final List<Account> accounts;
  final List<Category> categories;
  final List<Bill> bills;

  /// 备份文件的导出时间；旧版文件可能没有，为 null。
  final DateTime? exportedAt;

  BackupData({
    required this.accounts,
    required this.categories,
    required this.bills,
    this.exportedAt,
  });

  int get activeBillCount =>
      bills.where((Bill bill) => bill.deletedAt == null).length;

  int get deletedBillCount => bills.length - activeBillCount;

  int get activeAccountCount =>
      accounts.where((Account account) => account.archived == 0).length;

  int get archivedAccountCount => accounts.length - activeAccountCount;

  int get activeCategoryCount =>
      categories.where((Category category) => category.archived == 0).length;
}

/// 备份 JSON 的编解码与校验。
///
/// 校验原则：先全部校验、再动数据库；宁可拒绝一份可疑文件，也不导入半套数据。
class BackupCodec {
  const BackupCodec._();

  static String encode(BackupData data, {DateTime? now}) {
    final Map<String, dynamic> payload = <String, dynamic>{
      'app': 'money_tracker',
      'formatVersion': kBackupFormatVersion,
      'schemaVersion': kDbVersion,
      'exportedAt': (now ?? DateTime.now()).toIso8601String(),
      'counts': <String, int>{
        'bills': data.bills.length,
        'accounts': data.accounts.length,
        'categories': data.categories.length,
      },
      'accounts': data.accounts
          .map((Account account) => <String, dynamic>{
                'id': account.id,
                'name': account.name,
                'type': account.type,
                'sortOrder': account.sortOrder,
                'archived': account.archived,
                'initialBalanceCents': account.initialBalanceCents,
              })
          .toList(),
      'categories': data.categories
          .map((Category category) => <String, dynamic>{
                'id': category.id,
                'name': category.name,
                'type': category.type,
                'icon': category.icon,
                'sortOrder': category.sortOrder,
                'archived': category.archived,
              })
          .toList(),
      'bills': data.bills.map((Bill bill) => bill.toMap()).toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// 解析并校验备份。格式有问题时抛出 [BackupFormatException]，消息可直接给用户看。
  static BackupData decode(String source) {
    String text = source;
    if (text.startsWith('\uFEFF')) {
      text = text.substring(1);
    }
    if (text.trim().isEmpty) {
      throw const BackupFormatException('备份文件是空的');
    }

    final dynamic decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException catch (error) {
      throw BackupFormatException('不是有效的 JSON 文件：${error.message}');
    }
    final Map<String, dynamic> root = _asMap(decoded, '备份文件');

    if (root['app'] != 'money_tracker') {
      throw const BackupFormatException('这不是 money_tracker 的备份文件');
    }

    final int schemaVersion = _requireInt(root, 'schemaVersion', 'schemaVersion');
    if (schemaVersion < 2 || schemaVersion > kDbVersion) {
      throw BackupFormatException(
          '备份来自数据库 v$schemaVersion，当前只支持 v2 到 v$kDbVersion 的备份');
    }

    final dynamic formatVersionRaw = root['formatVersion'];
    if (formatVersionRaw != null) {
      final int formatVersion = _requireInt(root, 'formatVersion', 'formatVersion');
      if (formatVersion < 1 || formatVersion > kBackupFormatVersion) {
        throw BackupFormatException(
            '备份格式版本是 v$formatVersion，当前应用只支持到 v$kBackupFormatVersion，请升级应用后再试');
      }
    }

    DateTime? exportedAt;
    final dynamic exportedAtRaw = root['exportedAt'];
    if (exportedAtRaw != null) {
      if (exportedAtRaw is! String) {
        throw const BackupFormatException('exportedAt 应为时间字符串');
      }
      exportedAt = DateTime.tryParse(exportedAtRaw);
      if (exportedAt == null) {
        throw BackupFormatException('exportedAt 不是合法的时间：$exportedAtRaw');
      }
    }

    final List<Account> accounts = _decodeAccounts(root);
    final List<Category> categories = _decodeCategories(root);
    final List<Bill> bills = _decodeBills(root, accounts, categories);

    final dynamic countsRaw = root['counts'];
    if (countsRaw != null) {
      final Map<String, dynamic> counts = _asMap(countsRaw, 'counts');
      _checkCount(counts, 'bills', bills.length);
      _checkCount(counts, 'accounts', accounts.length);
      _checkCount(counts, 'categories', categories.length);
    }

    return BackupData(
      accounts: accounts,
      categories: categories,
      bills: bills,
      exportedAt: exportedAt,
    );
  }

  static List<Account> _decodeAccounts(Map<String, dynamic> root) {
    final List<dynamic> raw = _requireList(root, 'accounts');
    final List<Account> accounts = <Account>[];
    final Set<int> ids = <int>{};
    final Set<String> activeNames = <String>{};

    for (int i = 0; i < raw.length; i++) {
      final String where = 'accounts[$i]';
      final Map<String, dynamic> map = _asMap(raw[i], where);
      final int id = _requireInt(map, 'id', '$where.id');
      if (id <= 0) {
        throw BackupFormatException('$where.id 必须大于 0');
      }
      if (!ids.add(id)) {
        throw BackupFormatException('账户 id 重复：$id');
      }

      // 保留原始名字（不 trim），只拒绝全空白的名字：与数据库唯一索引的比较规则一致
      final String name = _requireString(map, 'name', '$where.name');
      if (name.trim().isEmpty) {
        throw BackupFormatException('$where.name 不能为空');
      }

      final int type = _optionalInt(map, 'type', 'type', '$where.type') ?? 0;
      if (type < 0 || type > 3) {
        throw BackupFormatException('$where.type 不是支持的账户类型：$type');
      }
      final int sortOrder =
          _optionalInt(map, 'sortOrder', 'sort_order', '$where.sortOrder') ?? 0;
      final int archived =
          _optionalInt(map, 'archived', 'archived', '$where.archived') ?? 0;
      if (archived != 0 && archived != 1) {
        throw BackupFormatException('$where.archived 只能是 0 或 1');
      }
      final int initialBalanceCents = _optionalInt(map, 'initialBalanceCents',
              'initial_balance_cents', '$where.initialBalanceCents') ??
          0;

      if (archived == 0 && !activeNames.add(name)) {
        throw BackupFormatException('未归档账户里有重名：「$name」');
      }

      accounts.add(Account(
        name,
        id: id,
        type: type,
        sortOrder: sortOrder,
        archived: archived,
        initialBalanceCents: initialBalanceCents,
      ));
    }
    return accounts;
  }

  static List<Category> _decodeCategories(Map<String, dynamic> root) {
    final List<dynamic> raw = _requireList(root, 'categories');
    final List<Category> categories = <Category>[];
    final Set<int> ids = <int>{};
    final Set<String> activeNames = <String>{};

    for (int i = 0; i < raw.length; i++) {
      final String where = 'categories[$i]';
      final Map<String, dynamic> map = _asMap(raw[i], where);
      final int id = _requireInt(map, 'id', '$where.id');
      if (id <= 0) {
        throw BackupFormatException('$where.id 必须大于 0');
      }
      if (!ids.add(id)) {
        throw BackupFormatException('分类 id 重复：$id');
      }

      final String name = _requireString(map, 'name', '$where.name');
      if (name.trim().isEmpty) {
        throw BackupFormatException('$where.name 不能为空');
      }

      final int type = _optionalInt(map, 'type', 'type', '$where.type') ?? 0;
      if (type != 0 && type != 1) {
        throw BackupFormatException('$where.type 只能是 0(支出) 或 1(收入)');
      }

      String? icon;
      final dynamic iconRaw = map['icon'];
      if (iconRaw != null) {
        if (iconRaw is! String) {
          throw BackupFormatException('$where.icon 应为字符串或 null');
        }
        icon = iconRaw;
      }

      final int sortOrder =
          _optionalInt(map, 'sortOrder', 'sort_order', '$where.sortOrder') ?? 0;
      final int archived =
          _optionalInt(map, 'archived', 'archived', '$where.archived') ?? 0;
      if (archived != 0 && archived != 1) {
        throw BackupFormatException('$where.archived 只能是 0 或 1');
      }

      if (archived == 0 && !activeNames.add('$type\u0000$name')) {
        throw BackupFormatException('同类型下未归档的分类重名：「$name」');
      }

      categories.add(Category(
        name,
        id: id,
        type: type,
        icon: icon,
        sortOrder: sortOrder,
        archived: archived,
      ));
    }
    return categories;
  }

  static List<Bill> _decodeBills(
    Map<String, dynamic> root,
    List<Account> accounts,
    List<Category> categories,
  ) {
    final List<dynamic> raw = _requireList(root, 'bills');
    final Set<int> accountIds =
        accounts.map((Account account) => account.id!).toSet();
    final Set<int> categoryIds =
        categories.map((Category category) => category.id!).toSet();
    final Set<int> billIds = <int>{};
    final List<Bill> bills = <Bill>[];

    for (int i = 0; i < raw.length; i++) {
      final String where = 'bills[$i]';
      final Map<String, dynamic> map = _asMap(raw[i], where);
      final int id = _requireInt(map, 'id', '$where.id');
      if (id <= 0) {
        throw BackupFormatException('$where.id 必须大于 0');
      }
      if (!billIds.add(id)) {
        throw BackupFormatException('账单 id 重复：$id');
      }

      final int accountId = _requireInt(map, 'account_id', '$where.account_id');
      if (!accountIds.contains(accountId)) {
        throw BackupFormatException('$where.account_id 指向不存在的账户 $accountId');
      }

      final int? transferAccountId = _optionalInt(
          map, 'transfer_account_id', 'transfer_account_id', '$where.transfer_account_id');
      if (transferAccountId != null && !accountIds.contains(transferAccountId)) {
        throw BackupFormatException(
            '$where.transfer_account_id 指向不存在的账户 $transferAccountId');
      }

      final int type = _requireInt(map, 'type', '$where.type');
      if (type < 0 || type > 2) {
        throw BackupFormatException('$where.type 只能是 0(支出)、1(收入) 或 2(转账)');
      }
      if (type == 2) {
        if (transferAccountId == null) {
          throw BackupFormatException('$where 是转账，但缺少转入账户');
        }
        if (transferAccountId == accountId) {
          throw BackupFormatException('$where 的转出和转入账户不能相同');
        }
      }

      final int amountCents =
          _requireInt(map, 'amount_cents', '$where.amount_cents');
      if (amountCents <= 0) {
        throw BackupFormatException('$where.amount_cents 必须大于 0');
      }

      final int occurredAt =
          _requireInt(map, 'occurred_at', '$where.occurred_at');
      if (occurredAt < 0) {
        throw BackupFormatException('$where.occurred_at 不能为负数');
      }

      final int? categoryId =
          _optionalInt(map, 'category_id', 'category_id', '$where.category_id');
      if (categoryId != null && !categoryIds.contains(categoryId)) {
        throw BackupFormatException('$where.category_id 指向不存在的分类 $categoryId');
      }

      String note = '';
      final dynamic noteRaw = map['note'];
      if (noteRaw != null) {
        if (noteRaw is! String) {
          throw BackupFormatException('$where.note 应为字符串');
        }
        note = noteRaw;
      }

      String? occurredDay;
      final dynamic occurredDayRaw = map['occurred_day'];
      if (occurredDayRaw != null) {
        if (occurredDayRaw is! String || !isValidDayKey(occurredDayRaw)) {
          throw BackupFormatException('$where.occurred_day 应为 YYYY-MM-DD 格式的字符串');
        }
        occurredDay = occurredDayRaw;
      }

      final int? refundOf =
          _optionalInt(map, 'refund_of', 'refund_of', '$where.refund_of');
      final int? deletedAt =
          _optionalInt(map, 'deleted_at', 'deleted_at', '$where.deleted_at');
      final int createdAt = _optionalInt(map, 'created_at', 'created_at', '$where.created_at') ??
          occurredAt;
      final int updatedAt = _optionalInt(map, 'updated_at', 'updated_at', '$where.updated_at') ??
          createdAt;

      bills.add(Bill(
        accountId,
        type,
        amountCents,
        occurredAt,
        note,
        id: id,
        categoryId: categoryId,
        transferAccountId: transferAccountId,
        occurredDay: occurredDay,
        refundOf: refundOf,
        deletedAt: deletedAt,
        createdAt: createdAt,
        updatedAt: updatedAt,
      ));
    }
    return bills;
  }

  static void _checkCount(
      Map<String, dynamic> counts, String key, int actual) {
    final dynamic value = counts[key];
    if (value == null) {
      return;
    }
    if (value is! int) {
      throw BackupFormatException('counts.$key 应为整数');
    }
    if (value != actual) {
      throw BackupFormatException(
          '备份里的 counts.$key 是 $value，但实际有 $actual 条，文件可能被截断或修改过');
    }
  }

  static Map<String, dynamic> _asMap(dynamic value, String where) {
    if (value is Map<String, dynamic>) {
      return value;
    }
    if (value is Map) {
      return Map<String, dynamic>.from(value);
    }
    throw BackupFormatException('$where 应为 JSON 对象');
  }

  static List<dynamic> _requireList(Map<String, dynamic> map, String key) {
    final dynamic value = map[key];
    if (value is List) {
      return value;
    }
    throw BackupFormatException('备份缺少 $key 列表，或它不是数组');
  }

  /// 同时接受 camelCase 与 snake_case 字段名（旧版导出的账户/分类是 camelCase）。
  static int? _optionalInt(Map<String, dynamic> map, String camelKey,
      String snakeKey, String where) {
    dynamic value;
    bool found = false;
    if (map.containsKey(camelKey)) {
      value = map[camelKey];
      found = true;
    } else if (map.containsKey(snakeKey)) {
      value = map[snakeKey];
      found = true;
    }
    if (!found || value == null) {
      return null;
    }
    if (value is! int) {
      throw BackupFormatException('$where 应为整数');
    }
    return value;
  }

  static int _requireInt(Map<String, dynamic> map, String key, String where) {
    final int? value = _optionalInt(map, key, key, where);
    if (value == null) {
      throw BackupFormatException('$where 缺失或为 null');
    }
    return value;
  }

  static String _requireString(
      Map<String, dynamic> map, String key, String where) {
    final dynamic value = map[key];
    if (value is! String) {
      throw BackupFormatException('$where 缺失或不是字符串');
    }
    return value;
  }
}
