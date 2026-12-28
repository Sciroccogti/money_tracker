/*
 * @file bill.dart
 * @author Sciroccogti (scirocco_gti@yeah.net)
 * @brief 一笔账单。金额以「分」存整数，时间存毫秒时间戳 + 本地日期键。
 * @date 2022-08-10 21:56:29
 * @modified: 2026-12-26
 */

/// 本地日期键：App 写入时记下「当时当地的自然日」，之后跨时区查看也不漂移。
///
/// 格式固定为 `YYYY-MM-DD`，可以直接按字符串比较大小。
String dayKeyFromDateTime(DateTime time) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)}';
}

/// 毫秒时间戳 → 设备本地时区的日期键。
String dayKeyFromMillis(int millis) =>
    dayKeyFromDateTime(DateTime.fromMillisecondsSinceEpoch(millis));

bool isValidDayKey(String value) =>
    RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value);

class Bill {
  int? id;

  /// 归属账户，对应 Accounts.id
  int accountId;

  /// 转账的转入账户（仅 type = transfer 时有意义）
  int? transferAccountId;

  /// 0 支出 / 1 收入 / 2 转账（见 vars.dart 的 BillType）
  int type;

  /// 金额，单位「分」。用整数是为了避免 0.1 + 0.2 这类浮点误差进账本
  int amountCents;

  /// 发生时间，毫秒时间戳
  int occurredAt;

  /// 发生日期（本地自然日，`YYYY-MM-DD`）。
  ///
  /// 按天分组、按月查询都看这个键；毫秒时间戳只负责排序与显示时分。
  /// 老数据没有这一列时由 [dayKeyFromMillis] 兜底计算。
  String occurredDay;

  /// 分类 id，对应 Categories.id
  int? categoryId;

  /// 备注
  String note;

  /// 退款关联的原账单 id
  int? refundOf;

  /// 软删除时间；非 null 表示已删除（回收站）
  int? deletedAt;

  int createdAt;
  int updatedAt;

  // 下面几个是联表查询带出来的展示字段，不参与写库
  String categoryName;
  String categoryIcon;
  String accountName;
  String transferAccountName;

  Bill(
    this.accountId,
    this.type,
    this.amountCents,
    this.occurredAt,
    this.note, {
    this.id,
    this.categoryId,
    this.transferAccountId,
    this.refundOf,
    this.deletedAt,
    this.createdAt = 0,
    this.updatedAt = 0,
    String? occurredDay,
    this.categoryName = "",
    this.categoryIcon = "",
    this.accountName = "",
    this.transferAccountName = "",
  }) : occurredDay = (occurredDay == null || occurredDay.isEmpty)
            ? dayKeyFromMillis(occurredAt)
            : occurredDay;

  /// 金额（元），仅用于展示
  double get amount => amountCents / 100;

  DateTime get occurredDateTime =>
      DateTime.fromMillisecondsSinceEpoch(occurredAt);

  /// `occurredDay` 对应的本地零点；格式异常时回落到时间戳所在的本地自然日。
  DateTime get occurredDayDateTime {
    final List<String> parts = occurredDay.split('-');
    if (parts.length == 3) {
      final int? year = int.tryParse(parts[0]);
      final int? month = int.tryParse(parts[1]);
      final int? day = int.tryParse(parts[2]);
      if (year != null && month != null && day != null) {
        return DateTime(year, month, day);
      }
    }
    final DateTime time = occurredDateTime;
    return DateTime(time.year, time.month, time.day);
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      if (id != null) "id": id,
      "account_id": accountId,
      "transfer_account_id": transferAccountId,
      "type": type,
      "amount_cents": amountCents,
      "occurred_at": occurredAt,
      "occurred_day": occurredDay,
      "category_id": categoryId,
      "note": note,
      "refund_of": refundOf,
      "deleted_at": deletedAt,
      "created_at": createdAt,
      "updated_at": updatedAt,
    };
  }

  factory Bill.fromMap(Map<String, dynamic> map) {
    final int occurredAt = map["occurred_at"] ?? 0;
    return Bill(
      map["account_id"] ?? 0,
      map["type"] ?? 0,
      map["amount_cents"] ?? 0,
      occurredAt,
      map["note"] ?? "",
      id: map["id"],
      occurredDay: map["occurred_day"] is String && (map["occurred_day"] as String).isNotEmpty
          ? map["occurred_day"] as String
          : null,
      categoryId: map["category_id"],
      transferAccountId: map["transfer_account_id"],
      refundOf: map["refund_of"],
      deletedAt: map["deleted_at"],
      createdAt: map["created_at"] ?? 0,
      updatedAt: map["updated_at"] ?? 0,
      categoryName: map["category_name"] ?? "",
      categoryIcon: map["category_icon"] ?? "",
      accountName: map["account_name"] ?? "",
      transferAccountName: map["transfer_account_name"] ?? "",
    );
  }
}
