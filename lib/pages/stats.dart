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
import 'package:money_tracker/widgets/skeleton.dart';
import 'package:month_year_picker/month_year_picker.dart';

import 'bill_list.dart';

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
  bool _loaded = false;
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
      _loaded = true;
    });
  }

  /// 某个月的账单（按本地日期键，而不是临时换算毫秒时间戳）
  List<Bill> _billsOfMonth(int year, int month) {
    final String prefix =
        '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-';
    return _bills
        .where((Bill bill) => bill.occurredDay.startsWith(prefix))
        .toList();
  }

  /// 选中月内的账单
  List<Bill> get _monthBills => _billsOfMonth(_year, _month);

  void _showMonth(int year, int month) {
    if (year == _year && month == _month) {
      return;
    }
    setState(() {
      _year = year;
      _month = month;
    });
    _reload();
  }

  void _openCategoryBills(CategoryTotal item) {
    final int? categoryId = item.categoryId;
    if (categoryId == null) {
      return;
    }
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => BillListPage(
        year: _year,
        month: _month,
        type: _pieType,
        categoryId: categoryId,
        title: '$_year年$_month月 · ${item.name}',
      ),
    ));
  }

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
    final BillTotals totals = sumBills(monthBills);
    final List<MonthTotals> months = monthlyTotals(
        _bills, DateTime(_year, _month), _trendMonths);
    final DateTime previousMonth = DateTime(_year, _month - 1);
    final BillTotals previousTotals =
        sumBills(_billsOfMonth(previousMonth.year, previousMonth.month));
    final bool isCurrentMonth =
        _year == _now.year && _month == _now.month;
    final int daysForAverage =
        isCurrentMonth ? _now.day : DateTime(_year, _month + 1, 0).day;
    final int dailyAverageCents = daysForAverage > 0
        ? (totals.outlayCents / daysForAverage).round()
        : 0;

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
      body: !_loaded
          ? const _StatsSkeleton()
          : _bills.isEmpty
          ? const Center(child: Text('这段时间还没有账单'))
          : ListView(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 20),
              children: <Widget>[
                _SummaryCard(
                  label: '$_year年$_month月',
                  totals: totals,
                  previousTotals: previousTotals,
                  dailyAverageCents: dailyAverageCents,
                ),
                const SizedBox(height: 12),
                _TrendCard(
                  months: months,
                  onMonthSelected: (int index) {
                    final MonthTotals month = months[index];
                    _showMonth(month.year, month.month);
                  },
                ),
                const SizedBox(height: 12),
                _PieCard(
                  totals: categoryTotals(monthBills, _pieType),
                  type: _pieType,
                  onCategoryTap: _openCategoryBills,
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
  const _SummaryCard({
    Key? key,
    required this.label,
    required this.totals,
    required this.previousTotals,
    required this.dailyAverageCents,
  }) : super(key: key);

  final String label;
  final BillTotals totals;
  final BillTotals previousTotals;
  final int dailyAverageCents;

  /// 环比文字：上月为 0 时不计算百分比，避免除以 0 或显示无穷大。
  static String _deltaText(int current, int previous) {
    if (previous == 0) {
      return current == 0 ? '与上月持平' : '上月无数据';
    }
    final double percent = (current - previous) * 100 / previous;
    final String sign = percent > 0 ? '+' : '';
    return '$sign${percent.toStringAsFixed(1)}%';
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(label, style: theme.textTheme.labelMedium),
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
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Divider(height: 1, color: theme.dividerColor.withOpacity(0.4)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 14,
              runSpacing: 4,
              children: <Widget>[
                Text(
                  '支出较上月 ${_deltaText(totals.outlayCents, previousTotals.outlayCents)}',
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  '收入较上月 ${_deltaText(totals.incomeCents, previousTotals.incomeCents)}',
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  '日均支出 ${formatCents(dailyAverageCents)}',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatsSkeleton extends StatelessWidget {
  const _StatsSkeleton({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    Widget card(Widget child) => Card(
          child: Padding(padding: const EdgeInsets.all(16), child: child),
        );
    return ListView(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 20),
      children: <Widget>[
        card(const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SkeletonBox(width: 90, height: 12),
            SizedBox(height: 14),
            Row(children: <Widget>[
              Expanded(child: SkeletonBox(height: 34)),
              SizedBox(width: 24),
              Expanded(child: SkeletonBox(height: 34)),
              SizedBox(width: 24),
              Expanded(child: SkeletonBox(height: 34)),
            ]),
            SizedBox(height: 14),
            SkeletonBox(width: 220, height: 10),
          ],
        )),
        const SizedBox(height: 12),
        card(const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SkeletonBox(width: 130, height: 14),
            SizedBox(height: 18),
            SkeletonBox(height: 180, radius: 8),
          ],
        )),
        const SizedBox(height: 12),
        card(const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SkeletonBox(width: 100, height: 14),
            SizedBox(height: 18),
            Row(children: <Widget>[
              SkeletonBox(width: 130, height: 130, radius: 65),
              SizedBox(width: 20),
              Expanded(
                child: Column(children: <Widget>[
                  SkeletonBox(height: 12),
                  SizedBox(height: 12),
                  SkeletonBox(height: 12),
                  SizedBox(height: 12),
                  SkeletonBox(height: 12),
                ]),
              ),
            ]),
          ],
        )),
      ],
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
  const _TrendCard({
    Key? key,
    required this.months,
    required this.onMonthSelected,
  }) : super(key: key);

  final List<MonthTotals> months;
  final ValueChanged<int> onMonthSelected;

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
            const SizedBox(height: 4),
            Text('点任意柱子可切换到那个月',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 10),
            SizedBox(
              height: 200,
              child: BarChart(
                BarChartData(
                  maxY: maxY,
                  alignment: BarChartAlignment.spaceAround,
                  barTouchData: BarTouchData(
                    enabled: true,
                    touchCallback: (FlTouchEvent event,
                        BarTouchResponse? response) {
                      if (event is! FlTapUpEvent) {
                        return;
                      }
                      final int index =
                          response?.spot?.touchedBarGroupIndex ?? -1;
                      if (index >= 0 && index < months.length) {
                        onMonthSelected(index);
                      }
                    },
                  ),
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
    required this.onCategoryTap,
  }) : super(key: key);

  final List<CategoryTotal> totals;
  final int type;
  final ValueChanged<int> onTypeChanged;
  final ValueChanged<CategoryTotal> onCategoryTap;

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
            const SizedBox(height: 4),
            if (slices.isNotEmpty)
              Text('点分类查看该月账单',
                  style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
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
                    pieTouchData: PieTouchData(
                      touchCallback: (FlTouchEvent event,
                          PieTouchResponse? response) {
                        if (event is! FlTapUpEvent) {
                          return;
                        }
                        final int index =
                            response?.touchedSection?.touchedSectionIndex ?? -1;
                        if (index >= 0 && index < slices.length) {
                          onCategoryTap(slices[index]);
                        }
                      },
                    ),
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
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: slices[i].categoryId == null
                      ? null
                      : () => onCategoryTap(slices[i]),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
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
                        if (slices[i].categoryId != null)
                          const Padding(
                            padding: EdgeInsets.only(left: 2),
                            child: Icon(Icons.chevron_right, size: 18),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
