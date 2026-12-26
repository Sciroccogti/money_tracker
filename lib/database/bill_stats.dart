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
    final DateTime day = bill.occurredDayDateTime;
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
  int get balanceCents => incomeCents - outlayCents;
  double get balance => balanceCents / 100;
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

/// 单月收支合计
class MonthTotals {
  MonthTotals(this.year, this.month);

  final int year;
  final int month;
  int incomeCents = 0;
  int outlayCents = 0;

  int get balanceCents => incomeCents - outlayCents;
  String get label => '$month月';
}

/// 最近 [months] 个月（含 [now] 所在月）的收支，按时间正序。
/// 没有任何账单的月份也会补一条 0，保证图上月份连续。
List<MonthTotals> monthlyTotals(List<Bill> bills, DateTime now, int months) {
  final List<MonthTotals> result = <MonthTotals>[];
  final Map<int, MonthTotals> index = <int, MonthTotals>{};
  for (int i = months - 1; i >= 0; i--) {
    final DateTime month = DateTime(now.year, now.month - i);
    final MonthTotals totals = MonthTotals(month.year, month.month);
    result.add(totals);
    index[month.year * 100 + month.month] = totals;
  }

  for (final Bill bill in bills) {
    final DateTime time = bill.occurredDayDateTime;
    final MonthTotals? totals = index[time.year * 100 + time.month];
    if (totals == null) {
      continue;
    }
    if (bill.type == BillType.outlay.index) {
      totals.outlayCents += bill.amountCents;
    } else if (bill.type == BillType.income.index) {
      totals.incomeCents += bill.amountCents;
    }
  }
  return result;
}

/// 某个方向（支出/收入）下按分类汇总
class CategoryTotal {
  const CategoryTotal(this.name, this.cents, {this.categoryId});

  final String name;
  final int cents;

  /// 用于下钻到该分类的账单；「其他」合并项或「未分类」为 null
  final int? categoryId;
}

/// 按分类汇总，金额从大到小；没有分类的账单归到「未分类」
List<CategoryTotal> categoryTotals(List<Bill> bills, int type) {
  if (type != BillType.outlay.index && type != BillType.income.index) {
    return const <CategoryTotal>[];
  }
  final Map<int, int> sums = <int, int>{};
  final Map<int, String> names = <int, String>{};
  for (final Bill bill in bills) {
    if (bill.type != type) {
      continue;
    }
    final int key = bill.categoryId ?? -1;
    sums[key] = (sums[key] ?? 0) + bill.amountCents;
    names.putIfAbsent(
        key, () => bill.categoryName.isEmpty ? '未分类' : bill.categoryName);
  }
  final List<CategoryTotal> list = sums.entries
      .map((MapEntry<int, int> entry) => CategoryTotal(
            names[entry.key]!,
            entry.value,
            categoryId: entry.key == -1 ? null : entry.key,
          ))
      .toList()
    ..sort((CategoryTotal a, CategoryTotal b) => b.cents.compareTo(a.cents));
  return list;
}
