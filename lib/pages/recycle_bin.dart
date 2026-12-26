/*
 * @file recycle_bin.dart
 * @brief 回收站：查看已删除的账单、恢复、彻底删除与清空。
 * @date 2026-12-26
 */

import 'package:flutter/material.dart';
import 'package:money_tracker/database/bill.dart';
import 'package:money_tracker/database/dbprovider.dart';
import 'package:money_tracker/database/export_service.dart';
import 'package:money_tracker/vars.dart';

import 'bill_actions.dart';

class RecycleBinPage extends StatefulWidget {
  const RecycleBinPage({Key? key}) : super(key: key);

  @override
  State<RecycleBinPage> createState() => _RecycleBinPageState();
}

class _RecycleBinPageState extends State<RecycleBinPage> {
  final DBProvider _provider = DBProvider.getInstance();
  List<Bill> _bills = const <Bill>[];
  bool _loading = true;
  bool _working = false;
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
    final List<Bill> bills = await _provider.queryDeletedBills();
    if (!mounted || token != _loadToken) {
      return;
    }
    setState(() {
      _bills = bills;
      _loading = false;
    });
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _restore(Bill bill) async {
    final int? id = bill.id;
    if (id == null || _working) {
      return;
    }
    setState(() {
      _working = true;
    });
    try {
      await _provider.restoreBill(bill);
      if (mounted) {
        _toast('已恢复：${billLabel(bill)}');
      }
    } finally {
      if (mounted) {
        setState(() {
          _working = false;
        });
      }
    }
  }

  Future<void> _purgeOne(Bill bill) async {
    final int? id = bill.id;
    if (id == null || _working) {
      return;
    }
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('彻底删除这笔账单？'),
          content: Text('「${billLabel(bill)}」将被永久删除，不能再恢复。'),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('彻底删除'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() {
      _working = true;
    });
    try {
      final int removed = await _provider.purgeBill(id);
      if (mounted) {
        _toast(removed > 0 ? '已彻底删除' : '这笔账单已经不在回收站了');
      }
    } finally {
      if (mounted) {
        setState(() {
          _working = false;
        });
      }
    }
  }

  Future<void> _clearAll() async {
    if (_bills.isEmpty || _working) {
      return;
    }
    final int count = _bills.length;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('清空回收站？'),
          content: Text('将永久删除 $count 条账单，不能再恢复。'),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('清空'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() {
      _working = true;
    });
    try {
      final int removed = await _provider.purgeAllDeletedBills();
      if (mounted) {
        _toast('已彻底删除 $removed 条账单');
      }
    } finally {
      if (mounted) {
        setState(() {
          _working = false;
        });
      }
    }
  }

  IconData _iconOf(Bill bill) {
    if (bill.type == BillType.transfer.index) {
      return Icons.swap_horiz;
    }
    final IconData? icon = categoryIcons_[bill.categoryIcon];
    return icon ?? Icons.receipt_long_outlined;
  }

  String _amountText(Bill bill) {
    if (bill.type == BillType.income.index) {
      return '+${formatCents(bill.amountCents)}';
    }
    if (bill.type == BillType.outlay.index) {
      return '-${formatCents(bill.amountCents)}';
    }
    return formatCents(bill.amountCents);
  }

  String _accountText(Bill bill) {
    if (bill.type == BillType.transfer.index) {
      return '${bill.accountName} → ${bill.transferAccountName}';
    }
    return bill.accountName;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('回收站'),
        centerTitle: true,
        actions: <Widget>[
          if (_bills.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.delete_sweep_outlined),
              tooltip: '清空回收站',
              onPressed: _working ? null : _clearAll,
            ),
        ],
      ),
      body: _buildBody(theme),
    );
  }

  Widget _buildBody(ThemeData theme) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_bills.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.delete_outline, size: 56, color: theme.disabledColor),
              const SizedBox(height: 12),
              Text('回收站是空的', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(
                '删除的账单会在这里保留 ${DBProvider.recycleBinRetentionDays} 天，'
                '之后自动清理。\n恢复后，账单会回到原来的日期和账户。',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: <Widget>[
        Container(
          width: double.infinity,
          color: theme.colorScheme.secondaryContainer,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Text(
            '共 ${_bills.length} 条已删除账单 · 保留 ${DBProvider.recycleBinRetentionDays} 天后自动清理',
            style: theme.textTheme.bodySmall,
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.only(bottom: 24),
            itemCount: _bills.length,
            separatorBuilder: (BuildContext context, int index) =>
                const Divider(height: 1),
            itemBuilder: (BuildContext context, int index) {
              return _buildBillTile(theme, _bills[index]);
            },
          ),
        ),
      ],
    );
  }

  /// 自定义布局而不是 ListTile：回收站里信息行数多，窄屏下 trailing 两个按钮
  /// 会把文字挤到溢出；这里让文字自适应换行/省略，操作按钮放在文字下方。
  Widget _buildBillTile(ThemeData theme, Bill bill) {
    final DateTime deletedAt =
        DateTime.fromMillisecondsSinceEpoch(bill.deletedAt ?? 0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          CircleAvatar(
            backgroundColor: theme.colorScheme.secondaryContainer,
            child: Icon(_iconOf(bill), size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  billLabel(bill),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  '${_amountText(bill)} · ${_accountText(bill)}',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  '发生：${ExportService.timeText(bill.occurredAt)}',
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  '删除：${ExportService.timeText(deletedAt.millisecondsSinceEpoch)}',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 4),
                Row(
                  children: <Widget>[
                    TextButton.icon(
                      onPressed: _working ? null : () => _restore(bill),
                      icon: const Icon(Icons.restore, size: 18),
                      label: const Text('恢复'),
                    ),
                    const SizedBox(width: 4),
                    TextButton.icon(
                      onPressed: _working ? null : () => _purgeOne(bill),
                      style: TextButton.styleFrom(
                          foregroundColor: theme.colorScheme.error),
                      icon: const Icon(Icons.delete_forever_outlined, size: 18),
                      label: const Text('彻底删除'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
