/*
 * @file account.dart
 * @brief 账户（现金 / 支付宝 / 微信 / 银行卡…），账单的归属维度。
 * @date 2026-12-12
 */

/// 账户类型，目前只用于展示分组，还没有余额计算。
class AccountType {
  static const int cash = 0;
  static const int debitCard = 1;
  static const int creditCard = 2;
  static const int eWallet = 3;

  static String label(int type) {
    switch (type) {
      case cash:
        return '现金';
      case debitCard:
        return '借记卡';
      case creditCard:
        return '信用卡';
      case eWallet:
        return '电子钱包';
      default:
        return '其他';
    }
  }
}

class Account {
  int? id;
  String name;
  int type;
  int sortOrder;
  int archived;

  Account(
    this.name, {
    this.id,
    this.type = AccountType.cash,
    this.sortOrder = 0,
    this.archived = 0,
  });

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      if (id != null) "id": id,
      "name": name,
      "type": type,
      "sort_order": sortOrder,
      "archived": archived,
    };
  }

  factory Account.fromMap(Map<String, dynamic> map) {
    return Account(
      map["name"] ?? "",
      id: map["id"],
      type: map["type"] ?? AccountType.cash,
      sortOrder: map["sort_order"] ?? 0,
      archived: map["archived"] ?? 0,
    );
  }
}
