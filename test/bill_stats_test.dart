import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/database/bill.dart';
import 'package:money_tracker/database/bill_stats.dart';

void main() {
  final int t = DateTime(2026, 6, 1, 10).millisecondsSinceEpoch;

  test('日期键工具与 Bill 默认值', () {
    expect(dayKeyFromDateTime(DateTime(2026, 1, 2, 3, 4)), '2026-01-02');
    expect(dayKeyFromDateTime(DateTime(2026, 12, 31)), '2026-12-31');
    expect(isValidDayKey('2026-01-02'), isTrue);
    expect(isValidDayKey('2026-1-2'), isFalse);
    expect(isValidDayKey(''), isFalse);

    final Bill bill = Bill(1, 0, 100, t, '');
    expect(bill.occurredDay, dayKeyFromMillis(t));
    expect(bill.occurredDayDateTime, DateTime(2026, 6, 1));

    // 明确传入 occurredDay 时以它为准
    final Bill travelling = Bill(1, 0, 100, t, '', occurredDay: '2026-05-31');
    expect(travelling.occurredDay, '2026-05-31');
    expect(travelling.occurredDayDateTime, DateTime(2026, 5, 31));
  });

  test('按天分组与月度汇总使用 occurred_day，而不是临时换算时间戳', () {
    final Bill endOfMay = Bill(1, 0, 100, DateTime(2026, 6, 1, 0, 10).millisecondsSinceEpoch,
        '跨时区', categoryId: 1, categoryName: '餐饮', occurredDay: '2026-05-31');
    final Bill june = Bill(1, 0, 200, DateTime(2026, 6, 2, 9).millisecondsSinceEpoch,
        '六月', categoryId: 1, categoryName: '餐饮', occurredDay: '2026-06-02');

    final List<BillDayGroup> groups = groupBillsByDay(<Bill>[june, endOfMay]);
    expect(groups.map((BillDayGroup g) => g.day).toList(),
        <DateTime>[DateTime(2026, 6, 2), DateTime(2026, 5, 31)]);
    expect(groups[1].bills.single.note, '跨时区');

    final List<MonthTotals> months =
        monthlyTotals(<Bill>[june, endOfMay], DateTime(2026, 6), 2);
    expect(months.map((MonthTotals m) => '${m.year}-${m.month}').toList(),
        <String>['2026-5', '2026-6']);
    expect(months[0].outlayCents, 100);
    expect(months[1].outlayCents, 200);
    expect(months[0].label, '5月');
  });

  test('categoryTotals 按分类 id 聚合、带 categoryId 供下钻、未分类为 null', () {
    final List<Bill> bills = <Bill>[
      Bill(1, 0, 100, t, '', categoryId: 1, categoryName: '餐饮'),
      Bill(1, 0, 50, t, '', categoryId: 2, categoryName: '餐饮'),
      Bill(1, 0, 30, t, '', categoryId: null, categoryName: ''),
      Bill(1, 1, 999, t, '', categoryId: 3, categoryName: '工资'),
      Bill(1, 2, 500, t, '', transferAccountId: 2),
    ];
    final List<CategoryTotal> totals = categoryTotals(bills, 0);
    expect(totals.length, 3);
    expect(totals[0].name, '餐饮');
    expect(totals[0].cents, 100);
    expect(totals[0].categoryId, 1);
    expect(totals[1].name, '餐饮');
    expect(totals[1].cents, 50);
    expect(totals[1].categoryId, 2);
    expect(totals[2].name, '未分类');
    expect(totals[2].categoryId, isNull);

    expect(categoryTotals(bills, 1).single.name, '工资');
    expect(categoryTotals(bills, 2), isEmpty);
  });

  test('sumBills 只算收支，转账不计入', () {
    final BillTotals totals = sumBills(<Bill>[
      Bill(1, 0, 1234, t, ''),
      Bill(1, 1, 5000, t, ''),
      Bill(1, 2, 9999, t, '', transferAccountId: 2),
    ]);
    expect(totals.outlayCents, 1234);
    expect(totals.incomeCents, 5000);
    expect(totals.balanceCents, 3766);
  });
}
