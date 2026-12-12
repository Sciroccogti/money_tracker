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
import 'package:month_year_picker/month_year_picker.dart';

import 'bill_actions.dart';
import 'drawer.dart';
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
            onPressed: () {},
            icon: const Icon(Icons.move_to_inbox),
            tooltip: "导入账单",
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
      drawer: const MyDrawer(),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    final List<Bill>? bills = _bills;
    if (bills == null) {
      return const Center(child: CircularProgressIndicator());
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
        Expanded(child: _MonthBillList(bills: bills)),
      ],
    );
  }
}

/// 按天分组的账单列表
class _MonthBillList extends StatelessWidget {
  const _MonthBillList({Key? key, required this.bills}) : super(key: key);

  final List<Bill> bills;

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
            _showBillActions(context, bill);
          },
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

/// 长按一条账单 → 编辑 / 删除
///
/// 菜单项直接触发动作，避免「await 弹窗结果之后再用 context」的老问题。
Future<void> _showBillActions(BuildContext context, Bill bill) {
  return showModalBottomSheet<void>(
    context: context,
    builder: (BuildContext sheetContext) {
      void close() => Navigator.of(sheetContext).pop();

      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('编辑'),
              onTap: () {
                close();
                openBillEditor(context, bill);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('删除'),
              onTap: () {
                close();
                deleteBillWithConfirm(context, bill);
              },
            ),
          ],
        ),
      );
    },
  );
}
