/*
 * @file bill_list.dart
 * @brief 统计下钻页：某月 / 某分类 / 某收支类型的账单列表。
 * @date 2026-12-26
 */

import 'package:flutter/material.dart';
import 'package:money_tracker/database/bill.dart';
import 'package:money_tracker/database/bill_stats.dart';
import 'package:money_tracker/database/dbprovider.dart';
import 'package:money_tracker/vars.dart';
import 'package:money_tracker/widgets/bill_day_card.dart';

import 'bill_actions.dart';
import 'submit.dart';

class BillListPage extends StatefulWidget {
  const BillListPage({
    Key? key,
    required this.year,
    required this.month,
    this.type,
    this.categoryId,
    this.title,
  }) : super(key: key);

  final int year;
  final int month;

  /// 只查某一收支类型；null 表示全部
  final int? type;

  /// 只查某个分类；null 表示全部
  final int? categoryId;

  final String? title;

  @override
  State<BillListPage> createState() => _BillListPageState();
}

class _BillListPageState extends State<BillListPage> {
  final DBProvider _provider = DBProvider.getInstance();
  List<Bill>? _bills;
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

  Future<void> _reload() async {
    final int token = ++_loadToken;
    final List<Bill> bills = await _provider.queryBills(
      start: DateTime(widget.year, widget.month),
      endExclusive: DateTime(widget.year, widget.month + 1),
      type: widget.type,
      categoryId: widget.categoryId,
    );
    if (!mounted || token != _loadToken) {
      return;
    }
    setState(() {
      _bills = bills;
    });
  }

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

  String get _title =>
      widget.title ??
      '${widget.year}年${widget.month}月${widget.categoryId == null ? '' : '账单'}';

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<Bill>? bills = _bills;

    return Scaffold(
      appBar: AppBar(title: Text(_title), centerTitle: true),
      body: bills == null
          ? const Center(child: CircularProgressIndicator())
          : bills.isEmpty
              ? Center(
                  child: Text('这里还没有账单',
                      style: theme.textTheme.bodyMedium),
                )
              : _buildList(theme, bills),
    );
  }

  Widget _buildList(ThemeData theme, List<Bill> bills) {
    final BillTotals totals = sumBills(bills);
    final List<BillDayGroup> groups = groupBillsByDay(bills);

    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text('共 ${bills.length} 笔', style: theme.textTheme.bodySmall),
                  Text('支 ${formatCents(totals.outlayCents)}',
                      style: theme.textTheme.bodySmall),
                  Text('收 ${formatCents(totals.incomeCents)}',
                      style: theme.textTheme.bodySmall),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 16),
            itemCount: groups.length,
            itemBuilder: (BuildContext context, int index) {
              final BillDayGroup group = groups[index];
              return BillDayCard(
                day: group.day,
                bills: group.bills,
                onTap: (Bill bill) => openBillEditor(context, bill),
                onLongPress: (Bill bill) => showBillMenu(context, bill,
                    onEdit: () => openBillEditor(context, bill)),
                onMore: (Bill bill) => showBillMenu(context, bill,
                    onEdit: () => openBillEditor(context, bill)),
                onSwipeConfirm: (Bill bill) => confirmDeleteBill(context, bill),
                onSwipeDismissed: _deleteBySwipe,
              );
            },
          ),
        ),
      ],
    );
  }
}
