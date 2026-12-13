/*
 * @file stats.dart
 * @brief 统计页：月度收支汇总 + 近 6 个月趋势 + 分类占比。
 *        数据全部来自数据库（以前这里用的是 vars.dart 里的假数据）。
 * @date 2022-08-10 21:53:00
 * @modified: 2026-12-12
 */

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:money_tracker/database/bill.dart';
import 'package:money_tracker/database/bill_stats.dart';
import 'package:money_tracker/database/dbprovider.dart';
import 'package:money_tracker/vars.dart';
import 'package:month_year_picker/month_year_picker.dart';

/// 饼图配色，循环使用
const List<Color> _pieColors = <Color>[
  Color(0xFFE57373),
  Color(0xFF64B5F6),
  Color(0xFF81C784),
  Color(0xFFFFB74D),
  Color(0xFFBA68C8),
  Color(0xFF4DB6AC),
  Color(0xFFF06292),
  Color(0xFF9575CD),
];

/// 饼图最多画几个分类，其余合并成「其他」
const int _maxPieSlices = 7;

/// 趋势图看几个月
const int _trendMonths = 6;

class StatsPage extends StatefulWidget {
  const StatsPage({Key? key}) : super(key: key);

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  final DBProvider _provider = DBProvider.getInstance();
  final DateTime _now = DateTime.now();

  late int _year = _now.year;
  late int _month = _now.month;

  /// 选中月往前 [_trendMonths] 个月的全部账单，一次查完
  List<Bill> _bills = const <Bill>[];
  int _loadToken = 0;

  /// 饼图看支出还是收入
  int _pieType = BillType.outlay.index;

  @override
  void initState() {
    super.initState();
    _provider.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    _provider.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    final int token = ++_loadToken;
    final List<Bill> bills = await _provider.queryBills(
      start: DateTime(_year, _month - (_trendMonths - 1)),
      endExclusive: DateTime(_year, _month + 1),
    );
    if (!mounted || token != _loadToken) {
      return;
    }
    setState(() {
      _bills = bills;
    });
  }

  /// 选中月内的账单
  List<Bill> get _monthBills => _bills.where((Bill bill) {
        final DateTime time = bill.occurredDateTime;
        return time.year == _year && time.month == _month;
      }).toList();

  Future<void> _pickMonth() async {
    final Locale localeObj = Localizations.localeOf(context);
    final DateTime? selected = await showMonthYearPicker(
      context: context,
      initialDate: DateTime(_year, _month),
      firstDate: DateTime(1999),
      lastDate: _now,
      locale: localeObj,
    );
    if (selected == null) {
      return;
    }
    setState(() {
      _year = selected.year;
      _month = selected.month;
    });
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final List<Bill> monthBills = _monthBills;

    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: InkWell(
          onTap: _pickMonth,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text("$_year-${_month.toString().padLeft(2, '0')}"),
              const Icon(Icons.arrow_drop_down),
            ],
          ),
        ),
      ),
      body: _bills.isEmpty
          ? const Center(child: Text('这段时间还没有账单'))
          : ListView(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 20),
              children: <Widget>[
                _SummaryCard(totals: sumBills(monthBills)),
                const SizedBox(height: 12),
                _TrendCard(
                  months: monthlyTotals(_bills, DateTime(_year, _month),
                      _trendMonths),
                ),
                const SizedBox(height: 12),
                _PieCard(
                  totals: categoryTotals(monthBills, _pieType),
                  type: _pieType,
                  onTypeChanged: (int type) {
                    setState(() {
                      _pieType = type;
                    });
                  },
                ),
              ],
            ),
    );
  }
}

// ------------------------------------------------------------------ 月度汇总

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({Key? key, required this.totals}) : super(key: key);

  final BillTotals totals;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('本月', style: Theme.of(context).textTheme.labelMedium),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: _Figure(
                    label: '支出',
                    cents: totals.outlayCents,
                    color: typeColors_[BillType.outlay.index],
                  ),
                ),
                Expanded(
                  child: _Figure(
                    label: '收入',
                    cents: totals.incomeCents,
                    color: typeColors_[BillType.income.index],
                  ),
                ),
                Expanded(
                  child: _Figure(
                    label: '结余',
                    cents: (totals.incomeCents - totals.outlayCents),
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({
    Key? key,
    required this.label,
    required this.cents,
    required this.color,
  }) : super(key: key);

  final String label;
  final int cents;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            formatCents(cents),
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ 趋势图

/// 坐标轴上的短金额：1200 → 1.2k，25000 → 2.5万
String _shortMoney(double yuan) {
  final double abs = yuan.abs();
  if (abs >= 10000) {
    return '${(yuan / 10000).toStringAsFixed(1)}万';
  }
  if (abs >= 1000) {
    return '${(yuan / 1000).toStringAsFixed(1)}k';
  }
  return yuan.round().toString();
}

class _TrendCard extends StatelessWidget {
  const _TrendCard({Key? key, required this.months}) : super(key: key);

  final List<MonthTotals> months;

  @override
  Widget build(BuildContext context) {
    double maxY = 0;
    for (final MonthTotals month in months) {
      maxY = <double>[
        maxY,
        month.outlayCents / 100,
        month.incomeCents / 100,
      ].reduce((double a, double b) => a > b ? a : b);
    }
    // 全 0 时给个 1，避免 fl_chart 坐标轴退化
    maxY = maxY <= 0 ? 1 : maxY * 1.2;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 14, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Text('近 $_trendMonths 个月趋势',
                    style: Theme.of(context).textTheme.titleSmall),
                const Spacer(),
                _LegendDot(
                    color: typeColors_[BillType.outlay.index], label: '支出'),
                const SizedBox(width: 10),
                _LegendDot(
                    color: typeColors_[BillType.income.index], label: '收入'),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 200,
              child: BarChart(
                BarChartData(
                  maxY: maxY,
                  alignment: BarChartAlignment.spaceAround,
                  barTouchData: BarTouchData(enabled: false),
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    horizontalInterval: maxY / 4,
                    getDrawingHorizontalLine: (double value) => FlLine(
                      color: Theme.of(context).dividerColor.withOpacity(0.3),
                      strokeWidth: 1,
                    ),
                  ),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 46,
                        getTitlesWidget: (double value, TitleMeta meta) {
                          if (value <= 0) {
                            return const SizedBox.shrink();
                          }
                          return SideTitleWidget(
                            axisSide: meta.axisSide,
                            child: Text(
                              _shortMoney(value),
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          );
                        },
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 26,
                        getTitlesWidget: (double value, TitleMeta meta) {
                          final int index = value.toInt();
                          if (index < 0 || index >= months.length) {
                            return const SizedBox.shrink();
                          }
                          return SideTitleWidget(
                            axisSide: meta.axisSide,
                            child: Text(
                              months[index].label,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barGroups: <BarChartGroupData>[
                    for (int i = 0; i < months.length; i++)
                      BarChartGroupData(
                        x: i,
                        barsSpace: 4,
                        barRods: <BarChartRodData>[
                          BarChartRodData(
                            toY: months[i].outlayCents / 100,
                            width: 10,
                            color: typeColors_[BillType.outlay.index],
                            borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(3)),
                          ),
                          BarChartRodData(
                            toY: months[i].incomeCents / 100,
                            width: 10,
                            color: typeColors_[BillType.income.index],
                            borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(3)),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({Key? key, required this.color, required this.label})
      : super(key: key);

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(label, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }
}

// ------------------------------------------------------------------ 分类占比

class _PieCard extends StatelessWidget {
  const _PieCard({
    Key? key,
    required this.totals,
    required this.type,
    required this.onTypeChanged,
  }) : super(key: key);

  final List<CategoryTotal> totals;
  final int type;
  final ValueChanged<int> onTypeChanged;

  /// 超过 [_maxPieSlices] 个分类时，把小的合并成「其他」
  List<CategoryTotal> get _slices {
    if (totals.length <= _maxPieSlices) {
      return totals;
    }
    final List<CategoryTotal> head =
        totals.take(_maxPieSlices - 1).toList();
    int rest = 0;
    for (final CategoryTotal item in totals.skip(_maxPieSlices - 1)) {
      rest += item.cents;
    }
    return <CategoryTotal>[...head, CategoryTotal('其他', rest)];
  }

  @override
  Widget build(BuildContext context) {
    final List<CategoryTotal> slices = _slices;
    final int sum = slices.fold<int>(
        0, (int acc, CategoryTotal item) => acc + item.cents);

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Text('分类占比', style: Theme.of(context).textTheme.titleSmall),
                const Spacer(),
                ChoiceChip(
                  label: const Text('支出'),
                  selected: type == BillType.outlay.index,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => onTypeChanged(BillType.outlay.index),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: const Text('收入'),
                  selected: type == BillType.income.index,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => onTypeChanged(BillType.income.index),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (slices.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text(
                    type == BillType.outlay.index ? '本月没有支出' : '本月没有收入',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              )
            else ...<Widget>[
              SizedBox(
                height: 180,
                child: PieChart(
                  PieChartData(
                    sectionsSpace: 2,
                    centerSpaceRadius: 46,
                    startDegreeOffset: -90,
                    sections: <PieChartSectionData>[
                      for (int i = 0; i < slices.length; i++)
                        PieChartSectionData(
                          value: slices[i].cents.toDouble(),
                          color: _pieColors[i % _pieColors.length],
                          radius: 38,
                          showTitle: false,
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              for (int i = 0; i < slices.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: <Widget>[
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: _pieColors[i % _pieColors.length],
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(slices[i].name)),
                      Text(
                        formatCents(slices[i].cents),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      SizedBox(
                        width: 56,
                        child: Text(
                          '${(slices[i].cents * 100 / sum).toStringAsFixed(1)}%',
                          textAlign: TextAlign.right,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
