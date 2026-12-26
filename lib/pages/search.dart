/*
 * @file search.dart
 * @brief 账单搜索：关键词 + 类型 / 分类 / 时间范围筛选。
 * @date 2026-12-12
 */

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:money_tracker/database/bill.dart';
import 'package:money_tracker/database/bill_stats.dart';
import 'package:money_tracker/database/category.dart';
import 'package:money_tracker/database/dbprovider.dart';
import 'package:money_tracker/vars.dart';
import 'package:money_tracker/widgets/bill_day_card.dart';

import 'bill_actions.dart';
import 'submit.dart';

/// 搜索结果上限，防止「全部时间 + 空关键词」把整库拉出来
const int _kResultLimit = 200;

/// 时间范围预设
enum _DateScope { all, thisMonth, lastMonth, lastQuarter, thisYear }

String _scopeLabel(_DateScope scope) {
  switch (scope) {
    case _DateScope.thisMonth:
      return '本月';
    case _DateScope.lastMonth:
      return '上月';
    case _DateScope.lastQuarter:
      return '近三个月';
    case _DateScope.thisYear:
      return '今年';
    case _DateScope.all:
      return '全部时间';
  }
}

/// 返回 [start, endExclusive)；「全部时间」返回两个 null
List<DateTime?> _scopeRange(_DateScope scope) {
  final DateTime now = DateTime.now();
  switch (scope) {
    case _DateScope.thisMonth:
      return <DateTime?>[
        DateTime(now.year, now.month),
        DateTime(now.year, now.month + 1),
      ];
    case _DateScope.lastMonth:
      return <DateTime?>[
        DateTime(now.year, now.month - 1),
        DateTime(now.year, now.month),
      ];
    case _DateScope.lastQuarter:
      return <DateTime?>[
        DateTime(now.year, now.month - 2),
        DateTime(now.year, now.month + 1),
      ];
    case _DateScope.thisYear:
      return <DateTime?>[DateTime(now.year), DateTime(now.year + 1)];
    case _DateScope.all:
      return <DateTime?>[null, null];
  }
}

class SearchPage extends StatefulWidget {
  const SearchPage({Key? key}) : super(key: key);

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final DBProvider _provider = DBProvider.getInstance();
  final TextEditingController _keywordController = TextEditingController();

  Timer? _debounce;
  int? _type; // null = 全部类型
  int _categoryId = -1; // -1 = 全部分类
  _DateScope _scope = _DateScope.all;

  List<Bill> _results = const <Bill>[];
  bool _searching = false;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    // 从搜索结果点进编辑/删除后回来，结果要跟着刷新
    _provider.addListener(_run);
    _run();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _provider.removeListener(_run);
    _keywordController.dispose();
    super.dispose();
  }

  /// 输入防抖，别每敲一个字就查一次库
  void _onKeywordChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), _run);
  }

  /// 当前类型下可选的分类：选了支出/收入就只列对应那一套
  List<Category> _categoryOptions() {
    final int? type = _type;
    if (type == BillType.outlay.index || type == BillType.income.index) {
      return _provider.categoriesOfType(type!);
    }
    return _provider.categories_;
  }

  Future<void> _run() async {
    final int token = ++_token;
    setState(() {
      _searching = true;
    });

    // 类型切换后原来选中的分类可能已经不在候选里，避免拿一个无效 id 去查
    final List<Category> options = _categoryOptions();
    final bool categoryValid = _categoryId < 0 ||
        options.any((Category cate) => cate.id == _categoryId);

    final List<DateTime?> range = _scopeRange(_scope);
    final List<Bill> results = await _provider.queryBills(
      keyword: _keywordController.text,
      type: _type,
      categoryId: (categoryValid && _categoryId >= 0) ? _categoryId : null,
      start: range[0],
      endExclusive: range[1],
      limit: _kResultLimit,
    );

    if (!mounted || token != _token) {
      return;
    }
    setState(() {
      _results = results;
      _searching = false;
    });
  }

  Future<void> _deleteBySwipe(Bill bill) async {
    final int? id = bill.id;
    if (id == null) {
      return;
    }
    setState(() {
      _results = _results.where((Bill item) => item.id != id).toList();
    });
    await deleteBillWithUndo(context, bill);
    if (mounted) {
      await _run();
    }
  }

  Widget _typeChip(String label, int? value) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label),
        selected: _type == value,
        onSelected: (bool selected) {
          setState(() {
            _type = value;
            // 换类型后如果已选分类不在新候选里，就重置成「全部」
            final List<Category> options = _categoryOptions();
            if (!options.any((Category cate) => cate.id == _categoryId)) {
              _categoryId = -1;
            }
          });
          _run();
        },
      ),
    );
  }

  Widget _buildFilterBar(BuildContext context) {
    final List<Category> options =
        _categoryOptions().where((Category cate) => cate.id != null).toList();
    final int categoryValue =
        options.any((Category cate) => cate.id == _categoryId) ? _categoryId : -1;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Row(children: <Widget>[
        _typeChip('全部', null),
        _typeChip('支出', BillType.outlay.index),
        _typeChip('收入', BillType.income.index),
        _typeChip('转账', BillType.transfer.index),
        const SizedBox(width: 6),
        DropdownButton<int>(
          value: categoryValue,
          underline: const SizedBox.shrink(),
          items: <DropdownMenuItem<int>>[
            const DropdownMenuItem<int>(value: -1, child: Text('全部分类')),
            ...options.map((Category cate) => DropdownMenuItem<int>(
                  value: cate.id,
                  child: Text(cate.name),
                )),
          ],
          onChanged: (int? value) {
            setState(() {
              _categoryId = value ?? -1;
            });
            _run();
          },
        ),
        const SizedBox(width: 12),
        DropdownButton<_DateScope>(
          value: _scope,
          underline: const SizedBox.shrink(),
          items: _DateScope.values
              .map((_DateScope scope) => DropdownMenuItem<_DateScope>(
                    value: scope,
                    child: Text(_scopeLabel(scope)),
                  ))
              .toList(),
          onChanged: (_DateScope? value) {
            if (value == null) {
              return;
            }
            setState(() {
              _scope = value;
            });
            _run();
          },
        ),
      ]),
    );
  }

  Widget _buildSummary(BuildContext context, BillTotals totals) {
    final TextStyle? style = Theme.of(context).textTheme.bodySmall;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Text('共 ${_results.length} 笔', style: style),
          Text('支 ${formatCents(totals.outlayCents)}', style: style),
          Text('收 ${formatCents(totals.incomeCents)}', style: style),
        ],
      ),
    );
  }

  Widget _buildResults(BuildContext context) {
    if (_searching && _results.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_results.isEmpty) {
      return const Center(child: Text('没有匹配的账单'));
    }

    final List<BillDayGroup> groups = groupBillsByDay(_results);
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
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
          onSwipeConfirm: (Bill bill) => confirmDeleteBill(context, bill),
          onSwipeDismissed: _deleteBySwipe,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final BillTotals totals = sumBills(_results);

    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _keywordController,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: '搜索备注 / 分类',
            border: InputBorder.none,
          ),
          onChanged: _onKeywordChanged,
          onSubmitted: (String value) {
            _run();
          },
        ),
      ),
      body: Column(
        children: <Widget>[
          _buildFilterBar(context),
          _buildSummary(context, totals),
          const Divider(height: 1),
          Expanded(child: _buildResults(context)),
        ],
      ),
    );
  }
}
