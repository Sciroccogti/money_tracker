/*
 * @file bill_day_card.dart
 * @brief 一天的账单卡片：日期头 + 当天收支 + 明细列表。
 *        账单页和搜索页共用，只负责渲染，数据由上层一次查好传进来。
 * @date 2026-12-12
 */

import 'package:flutter/material.dart';
import 'package:money_tracker/database/bill.dart';
import 'package:money_tracker/database/bill_stats.dart';
import 'package:money_tracker/vars.dart';

class BillDayCard extends StatelessWidget {
  const BillDayCard({
    Key? key,
    required this.day,
    required this.bills,
    this.onTap,
    this.onLongPress,
    this.onMore,
    this.onSwipeConfirm,
    this.onSwipeDismissed,
  }) : super(key: key);

  /// 卡片对应的那一天（时分秒无意义）
  final DateTime day;

  /// 当天的账单，顺序即展示顺序
  final List<Bill> bills;

  final void Function(Bill bill)? onTap;
  final void Function(Bill bill)? onLongPress;

  /// 点金额旁边的「⋯」按钮
  final void Function(Bill bill)? onMore;

  /// 左滑删除：先弹确认框（只确认、不写库）
  final Future<bool> Function(Bill bill)? onSwipeConfirm;

  /// 左滑确认后真正删除；调用方负责在下一次 build 前把这一行从列表移除
  final void Function(Bill bill)? onSwipeDismissed;

  /// 类型颜色。type 可能是 3/4（退款/存入）等尚未录入的枚举值，
  /// 直接索引 typeColors_ 会越界崩溃，这里回落到第一个颜色。
  static Color _colorOf(int type) {
    final int index = (type >= 0 && type < typeColors_.length) ? type : 0;
    return typeColors_[index];
  }

  static String _prefixOf(int type) {
    if (type == BillType.outlay.index) {
      return '-';
    }
    if (type == BillType.income.index) {
      return '+';
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final BillTotals totals = sumBills(bills);

    return Card(
      child: Column(children: <Widget>[
        Container(
          padding: const EdgeInsets.all(10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(
                "${day.month}月${day.day}日 ${chineseWeek[day.weekday]}",
                style: Theme.of(context).textTheme.titleSmall,
              ),
              Text("支:${formatCents(totals.outlayCents)}"),
              Text("收:${formatCents(totals.incomeCents)}"),
            ],
          ),
        ),
        ...bills.map((Bill bill) {
          final Color color = _colorOf(bill.type);
          final bool isTransfer = bill.type == BillType.transfer.index;
          // 有备注时标题用备注、副标题补分类；没备注就直接用分类当标题
          final bool hasNote = bill.note.trim().isNotEmpty;
          final String title = hasNote
              ? bill.note
              : (bill.categoryName.isNotEmpty
                  ? bill.categoryName
                  : (isTransfer ? '转账' : ''));
          final List<String> subtitleParts = <String>[];
          if (hasNote && bill.categoryName.isNotEmpty) {
            subtitleParts.add(bill.categoryName);
          }
          if (isTransfer) {
            if (bill.accountName.isNotEmpty) {
              subtitleParts.add(bill.transferAccountName.isEmpty
                  ? bill.accountName
                  : '${bill.accountName} → ${bill.transferAccountName}');
            }
          } else if (bill.accountName.isNotEmpty) {
            subtitleParts.add(bill.accountName);
          }
          final String subtitle = subtitleParts.join(' · ');

          final Widget tile = ListTile(
            dense: true,
            title: Text(title),
            subtitle: subtitle.isEmpty
                ? null
                : Text(subtitle,
                    style: Theme.of(context).textTheme.bodySmall),
            leading: Icon(
              isTransfer
                  ? Icons.swap_horiz
                  : (categoryIcons_[bill.categoryIcon] ??
                      Icons.category_outlined),
              color: color,
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  "${_prefixOf(bill.type)}${formatCents(bill.amountCents)}",
                  style: TextStyle(color: color),
                ),
                if (onMore != null)
                  IconButton(
                    icon: const Icon(Icons.more_horiz, size: 20),
                    tooltip: '更多操作',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 32, minHeight: 32),
                    onPressed: () => onMore!(bill),
                  ),
              ],
            ),
            onTap: onTap == null ? null : () => onTap!(bill),
            onLongPress:
                onLongPress == null ? null : () => onLongPress!(bill),
          );

          if (onSwipeConfirm == null || onSwipeDismissed == null) {
            return tile;
          }
          return Dismissible(
            key: ValueKey<String>('bill-${bill.id}'),
            direction: DismissDirection.endToStart,
            confirmDismiss: (DismissDirection direction) =>
                onSwipeConfirm!(bill),
            onDismissed: (DismissDirection direction) =>
                onSwipeDismissed!(bill),
            background: Container(
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 20),
              color: Theme.of(context).colorScheme.errorContainer,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(Icons.delete_outline,
                      color: Theme.of(context).colorScheme.onErrorContainer),
                  const SizedBox(width: 4),
                  Text(
                    '删除',
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onErrorContainer),
                  ),
                ],
              ),
            ),
            child: tile,
          );
        }),
      ]),
    );
  }
}
