/*
 * @file more.dart
 * @brief 「我的」Tab：分类、备份、回收站、设置与关于的入口。
 * @date 2026-12-26
 */

import 'package:flutter/material.dart';
import 'package:money_tracker/vars.dart';

import 'about.dart';
import 'categories.dart';
import 'data.dart';
import 'recycle_bin.dart';
import 'settings.dart';

class MorePage extends StatelessWidget {
  const MorePage({Key? key}) : super(key: key);

  void _open(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('我的'), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
        children: <Widget>[
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
              child: Row(
                children: <Widget>[
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: theme.colorScheme.primaryContainer,
                    child: Icon(Icons.account_balance_wallet,
                        color: theme.colorScheme.onPrimaryContainer),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('记账本',
                            style: theme.textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text('版本 $appVersionLabel · 数据只保存在这台设备',
                            style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: <Widget>[
                ListTile(
                  leading: const Icon(Icons.category_outlined),
                  title: const Text('分类管理'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _open(context, const CategoriesPage()),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.backup_outlined),
                  title: const Text('导出与恢复'),
                  subtitle: const Text('CSV、完整 JSON 备份与恢复前快照'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _open(context, const DataPage()),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.delete_outline),
                  title: const Text('回收站'),
                  subtitle: const Text('已删除的账单保留 30 天'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _open(context, const RecycleBinPage()),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: <Widget>[
                ListTile(
                  leading: const Icon(Icons.palette_outlined),
                  title: const Text('设置'),
                  subtitle: const Text('外观主题'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _open(context, const SettingsPage()),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: const Text('关于'),
                  subtitle: Text('版本 $appVersionLabel'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _open(context, const AboutPage()),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: Text('本地优先 · 无账号 · 无网络请求',
                style: theme.textTheme.bodySmall),
          ),
        ],
      ),
    );
  }
}
