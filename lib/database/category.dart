/*
 * @file category.dart
 * @author Sciroccogti (scirocco_gti@yeah.net)
 * @brief 分类。type 区分支出/收入，记账页据此过滤。
 * @date 2022-08-20 14:50:18
 * @modified: 2026-12-12
 */

class Category {
  int? id;
  String name;

  /// 0 = 支出，1 = 收入（对应 BillType.outlay / BillType.income）
  int type;

  /// 图标名，对应 vars.dart 里的 categoryIcons_
  String? icon;
  int sortOrder;
  int archived;

  Category(
    this.name, {
    this.id,
    this.type = 0,
    this.icon,
    this.sortOrder = 0,
    this.archived = 0,
  });

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      if (id != null) "id": id,
      "name": name,
      "type": type,
      "icon": icon,
      "sort_order": sortOrder,
      "archived": archived,
    };
  }

  factory Category.fromMap(Map<String, dynamic> map) {
    return Category(
      map["name"] ?? "",
      id: map["id"],
      type: map["type"] ?? 0,
      icon: map["icon"],
      sortOrder: map["sort_order"] ?? 0,
      archived: map["archived"] ?? 0,
    );
  }
}
