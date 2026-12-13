/*
 * @file bill.dart
 * @author Sciroccogti (scirocco_gti@yeah.net)
 * @brief 一笔账单。金额以「分」存整数，时间存毫秒时间戳。
 * @date 2022-08-10 21:56:29
 * @modified: 2026-12-12
 */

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
    this.categoryName = "",
    this.categoryIcon = "",
    this.accountName = "",
    this.transferAccountName = "",
  });

  /// 金额（元），仅用于展示
  double get amount => amountCents / 100;

  DateTime get occurredDateTime =>
      DateTime.fromMillisecondsSinceEpoch(occurredAt);

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      if (id != null) "id": id,
      "account_id": accountId,
      "transfer_account_id": transferAccountId,
      "type": type,
      "amount_cents": amountCents,
      "occurred_at": occurredAt,
      "category_id": categoryId,
      "note": note,
      "refund_of": refundOf,
      "deleted_at": deletedAt,
      "created_at": createdAt,
      "updated_at": updatedAt,
    };
  }

  factory Bill.fromMap(Map<String, dynamic> map) {
    return Bill(
      map["account_id"] ?? 0,
      map["type"] ?? 0,
      map["amount_cents"] ?? 0,
      map["occurred_at"] ?? 0,
      map["note"] ?? "",
      id: map["id"],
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
