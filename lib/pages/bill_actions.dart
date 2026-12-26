/*
 * @file bill_actions.dart
 * @brief 账单的删除操作（二次确认 + 撤销），编辑页与账单列表共用。
 * @date 2026-12-12
 */

import 'package:flutter/material.dart';
import 'package:money_tracker/database/bill.dart';
import 'package:money_tracker/database/dbprovider.dart';
import 'package:money_tracker/vars.dart';

/// 提示条里用的名字：优先备注，没有备注就用分类名。
String billLabel(Bill bill) {
  final String note = bill.note.trim();
  if (note.isNotEmpty) {
    return note;
  }
  final String category = bill.categoryName.trim();
  if (category.isNotEmpty) {
    return category;
  }
  if (bill.type == BillType.transfer.index) {
    return '${bill.accountName} → ${bill.transferAccountName}';
  }
  return '未命名账单';
}

/// 二次确认后删除一笔账单，并在底部提示条里提供「撤销」。
///
/// 返回 true 表示确实删除了。撤销走 [DBProvider.restoreBill]，按原 id 写回，
/// 因此不依赖软删除字段，现有 v1 表结构不用改。
Future<bool> deleteBillWithConfirm(BuildContext context, Bill bill) async {
  final int? id = bill.id;
  if (id == null) {
    return false;
  }

  // 先把 messenger 取出来：await 之后不再碰 BuildContext
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final DBProvider provider = DBProvider.getInstance();

  final bool? confirmed = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) {
      return AlertDialog(
        title: const Text('删除这笔账单？'),
        content: Text('「${billLabel(bill)}」删除后，可以在底部提示里点「撤销」，'
            '也可以去「回收站」找回。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      );
    },
  );

  if (confirmed != true) {
    return false;
  }

  await provider.deleteBill(id);
  messenger.showSnackBar(
    SnackBar(
      content: Text('已删除：${billLabel(bill)}'),
      action: SnackBarAction(
        label: '撤销',
        onPressed: () => provider.restoreBill(bill),
      ),
    ),
  );
  return true;
}
