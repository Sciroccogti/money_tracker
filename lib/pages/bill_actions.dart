/*
 * @file bill_actions.dart
 * @brief 账单的删除（二次确认 + 撤销）与操作菜单，编辑页、账单页、搜索页共用。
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

/// 删除前的二次确认弹窗；返回 true 表示用户确认删除。
///
/// 只负责确认、不写库：左滑删除用它做 confirmDismiss，确认后再在 onDismissed 里真正删除。
Future<bool> confirmDeleteBill(BuildContext context, Bill bill) async {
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
  return confirmed == true;
}

/// 真正软删除并显示带「撤销」的提示条。
///
/// 失败时只弹提示、不抛出；调用方可以随后重新查询一次来恢复界面。
Future<void> deleteBillWithUndo(BuildContext context, Bill bill) async {
  final int? id = bill.id;
  if (id == null) {
    return;
  }
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final DBProvider provider = DBProvider.getInstance();
  try {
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
  } catch (error) {
    messenger.showSnackBar(SnackBar(content: Text('删除失败：$error')));
  }
}

/// 二次确认后删除一笔账单，并在底部提示条里提供「撤销」。返回 true 表示确实删除了。
Future<bool> deleteBillWithConfirm(BuildContext context, Bill bill) async {
  if (bill.id == null) {
    return false;
  }
  final bool confirmed = await confirmDeleteBill(context, bill);
  if (!confirmed || !context.mounted) {
    return false;
  }
  await deleteBillWithUndo(context, bill);
  return true;
}

/// 点击「更多」/ 长按账单弹出的底部操作菜单。
Future<void> showBillMenu(
  BuildContext context,
  Bill bill, {
  required VoidCallback onEdit,
}) {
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
                onEdit();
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
