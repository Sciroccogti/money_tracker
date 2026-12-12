/*
 * @file bill_stats.dart
 * @brief 账单的聚合工具：按天分组、收支合计。列表页与搜索页共用。
 * @date 2026-12-12
 */

import 'package:money_tracker/database/bill.dart';
import 'package:money_tracker/vars.dart';

/// 某一天的账单分组。
class BillDayGroup {
  const BillDayGroup(this.day, this.bills);

  final DateTime day;
  final List<Bill> bills;
}

/// 按「自然日」把账单分组，日期从新到旧。
///
/// 分组键是完整的年月日，所以跨月的结果集也不会串日期。
/// 组内保持传入顺序（查询已按时间倒序，即当天最新的在前）。
List<BillDayGroup> groupBillsByDay(List<Bill> bills) {
  final Map<DateTime, List<Bill>> grouped = <DateTime, List<Bill>>{};
  for (final Bill bill in bills) {
    final DateTime time = bill.occurredDateTime;
    final DateTime day = DateTime(time.year, time.month, time.day);
    (grouped[day] ??= <Bill>[]).add(bill);
  }
  final List<DateTime> days = grouped.keys.toList()
    ..sort((DateTime a, DateTime b) => b.compareTo(a));
  return days
      .map((DateTime day) => BillDayGroup(day, grouped[day]!))
      .toList();
}

/// 收支合计。转账（type=2）既不算收入也不算支出，直接忽略。
///
/// 内部按「分」累加整数，避免浮点误差；对外仍暴露元为单位的值给展示层。
class BillTotals {
  const BillTotals({required this.incomeCents, required this.outlayCents});

  final int incomeCents;
  final int outlayCents;

  double get income => incomeCents / 100;
  double get outlay => outlayCents / 100;

  /// 结余 = 收入 - 支出
  double get balance => (incomeCents - outlayCents) / 100;
}

BillTotals sumBills(List<Bill> bills) {
  int income = 0;
  int outlay = 0;
  for (final Bill bill in bills) {
    if (bill.type == BillType.income.index) {
      income += bill.amountCents;
    } else if (bill.type == BillType.outlay.index) {
      outlay += bill.amountCents;
    }
  }
  return BillTotals(incomeCents: income, outlayCents: outlay);
}
