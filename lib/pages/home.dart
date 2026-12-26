/*
 * @file home.dart
 * @author Sciroccogti (scirocco_gti@yeah.net)
 * @brief 账单页：按月查看，整月一次查询后在内存里按天分组。
 * @date 2022-08-10 21:48:00
 * @modified: 2026-12-12
 */

import 'package:flutter/material.dart';
import 'package:money_tracker/database/bill.dart';
import 'package:money_tracker/database/bill_stats.dart';
import 'package:money_tracker/database/dbprovider.dart';
import 'package:money_tracker/vars.dart';
import 'package:money_tracker/widgets/bill_day_card.dart';
import 'package:money_tracker/widgets/skeleton.dart';
import 'package:month_year_picker/month_year_picker.dart';

import 'bill_actions.dart';
import 'data.dart';
import 'search.dart';
import 'submit.dart';

class HomePage extends StatefulWidget {
  const HomePage({Key? key}) : super(key: key);

  @override
  State<StatefulWidget> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final DBProvider _provider = DBProvider.getInstance();
  final DateTime now = DateTime.now();

  late int selectedYear = now.year;
  late int selectedMon = now.month;

  /// 选中月份的全部账单；null 表示首帧查询还没回来
  List<Bill>? _bills;

  /// 连续切月时用来丢弃过期查询的结果
  int _loadToken = 0;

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

  /// 整月一次查询。
  ///
  /// 之前是 31 张日卡各查一次库（每张卡还先白查一次全表），
  /// 现在一次拿全月、在内存里分组，增删改后也只重查一次。
  /// 查询期间保留旧数据，界面不会闪。
  Future<void> _reload() async {
    final int token = ++_loadToken;
    final List<Bill> bills = await _provider.queryBills(
      start: DateTime(selectedYear, selectedMon),
      endExclusive: DateTime(selectedYear, selectedMon + 1),
    );
    if (!mounted || token != _loadToken) {
      return;
    }
    setState(() {
      _bills = bills;
    });
  }

  /// 左滑确认后乐观移除这一行，再真正软删除；失败时重新查询会把数据恢复回来。
  Future<void> _deleteBySwipe(Bill bill) async {
    final int? id = bill.id;
    if (id == null) {
      return;
    }
    setState(() {
      _bills = _bills?.where((Bill item) => item.id != id).toList();
    });
    await deleteBillWithUndo(context, bill);
    if (mounted) {
      await _reload();
    }
  }

  Future<void> _titleOnTap(BuildContext context) async {
    final localeObj = Localizations.localeOf(context);
    final DateTime? selected = await showMonthYearPicker(
      context: context,
      initialDate: DateTime(selectedYear, selectedMon),
      firstDate: DateTime(1999),
      lastDate: now,
      locale: localeObj,
    );
    if (selected == null) {
      return;
    }
    setState(() {
      selectedMon = selected.month;
      selectedYear = selected.year;
    });
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: InkWell(
          onTap: () => _titleOnTap(context),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text("$selectedYear-${selectedMon.toString().padLeft(2, '0')}"),
            const Icon(Icons.arrow_drop_down)
          ]),
        ),
        actions: [
          IconButton(
            onPressed: () {
              Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => const DataPage(),
              ));
            },
            icon: const Icon(Icons.backup_outlined),
            tooltip: "导出与恢复",
          ),
          IconButton(
            onPressed: () {
              Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => const SearchPage(),
              ));
            },
            icon: const Icon(Icons.search),
            tooltip: "搜索账单",
          ),
        ],
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    final List<Bill>? bills = _bills;
    if (bills == null) {
      return const _HomeSkeleton();
    }
    if (bills.isEmpty) {
      return _EmptyMonthHint(year: selectedYear, month: selectedMon);
    }
    // 汇总卡固定在顶部，滚动明细时始终可见
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
          child: _MonthSummaryCard(
            totals: sumBills(bills),
            count: bills.length,
          ),
        ),
        Expanded(
          child: _MonthBillList(
            bills: bills,
            onSwipeConfirm: (Bill bill) => confirmDeleteBill(context, bill),
            onSwipeDismissed: _deleteBySwipe,
          ),
        ),
      ],
    );
  }
}

/// 按天分组的账单列表
class _MonthBillList extends StatelessWidget {
  const _MonthBillList({
    Key? key,
    required this.bills,
    required this.onSwipeConfirm,
    required this.onSwipeDismissed,
  }) : super(key: key);

  final List<Bill> bills;
  final Future<bool> Function(Bill bill) onSwipeConfirm;
  final void Function(Bill bill) onSwipeDismissed;

  @override
  Widget build(BuildContext context) {
    final List<BillDayGroup> groups = groupBillsByDay(bills);

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
      itemCount: groups.length,
      itemBuilder: (BuildContext context, int index) {
        final BillDayGroup group = groups[index];
        return BillDayCard(
          day: group.day,
          bills: group.bills,
          onTap: (Bill bill) {
            openBillEditor(context, bill);
          },
          onLongPress: (Bill bill) {
            showBillMenu(context, bill,
                onEdit: () => openBillEditor(context, bill));
          },
          onMore: (Bill bill) {
            showBillMenu(context, bill,
                onEdit: () => openBillEditor(context, bill));
          },
          onSwipeConfirm: onSwipeConfirm,
          onSwipeDismissed: onSwipeDismissed,
        );
      },
    );
  }
}

class _MonthSummaryCard extends StatelessWidget {
  const _MonthSummaryCard({Key? key, required this.totals, required this.count})
      : super(key: key);

  final BillTotals totals;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('共 $count 笔', style: Theme.of(context).textTheme.labelMedium),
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
                    cents: totals.balanceCents,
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

class _EmptyMonthHint extends StatelessWidget {
  const _EmptyMonthHint({Key? key, required this.year, required this.month})
      : super(key: key);

  final int year, month;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            Icons.receipt_long,
            size: 48,
            color: Theme.of(context).disabledColor,
          ),
          const SizedBox(height: 12),
          Text('$year-${month.toString().padLeft(2, '0')} 还没有账单'),
          const SizedBox(height: 4),
          Text('点右下角「+」记一笔',
              style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

/// 首屏加载时的骨架占位：结构跟真实页面一致，避免空白/转圈闪烁。
class _HomeSkeleton extends StatelessWidget {
  const _HomeSkeleton({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
      children: <Widget>[
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const SkeletonBox(width: 70, height: 12),
                const SizedBox(height: 14),
                Row(
                  children: <Widget>[
                    for (int i = 0; i < 3; i++) ...<Widget>[
                      if (i > 0) const SizedBox(width: 24),
                      const Expanded(child: SkeletonBox(height: 34)),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        for (int card = 0; card < 3; card++) ...<Widget>[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const SkeletonBox(width: 110, height: 12),
                  const SizedBox(height: 14),
                  for (int row = 0; row < 3; row++) ...<Widget>[
                    const Row(
                      children: <Widget>[
                        SkeletonBox(width: 28, height: 28, radius: 14),
                        SizedBox(width: 12),
                        Expanded(child: SkeletonBox(height: 12)),
                        SizedBox(width: 40),
                        SkeletonBox(width: 54, height: 12),
                      ],
                    ),
                    if (row < 2) const SizedBox(height: 16),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
        ],
      ],
    );
  }
}
