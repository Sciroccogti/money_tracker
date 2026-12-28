/*
 * @file about.dart
 * @brief 关于页：显示从安装包 PackageInfo 读到的真实版本、构建号与包名。
 * @date 2026-12-26
 */

import 'package:flutter/material.dart';
import 'package:money_tracker/vars.dart';
import 'package:url_launcher/url_launcher.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({Key? key}) : super(key: key);

  static const String _repoUrl = 'https://github.com/Sciroccogti/money_tracker';

  Future<void> _openRepo(BuildContext context) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final Uri url = Uri.parse(_repoUrl);
    try {
      final bool ok = await launchUrl(url, mode: LaunchMode.externalApplication);
      if (!ok) {
        messenger.showSnackBar(const SnackBar(content: Text('无法打开浏览器')));
      }
    } catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('无法打开链接：$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('关于'), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 28, 16, 24),
        children: <Widget>[
          Center(
            child: CircleAvatar(
              radius: 40,
              backgroundColor: theme.colorScheme.primaryContainer,
              child: Icon(Icons.account_balance_wallet,
                  size: 42, color: theme.colorScheme.onPrimaryContainer),
            ),
          ),
          const SizedBox(height: 14),
          Center(
            child: Text(
              appName.isEmpty ? '记账本' : appName,
              style: theme.textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 6),
          Center(
            child: Text('本地优先的记账应用，数据只保存在这台设备上',
                style: theme.textTheme.bodyMedium),
          ),
          const SizedBox(height: 24),
          Card(
            child: Column(
              children: <Widget>[
                ListTile(
                  leading: const Icon(Icons.sell_outlined),
                  title: const Text('版本'),
                  trailing: Text(
                    appVersionLabel,
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.fingerprint),
                  title: const Text('包名'),
                  trailing: Text(
                    packageName.isEmpty ? '未知' : packageName,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: <Widget>[
                ListTile(
                  leading: const Icon(Icons.code),
                  title: const Text('GitHub 仓库'),
                  subtitle: const Text(_repoUrl),
                  trailing: const Icon(Icons.open_in_new, size: 18),
                  onTap: () => _openRepo(context),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: const Text('开源许可'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    showLicensePage(
                      context: context,
                      applicationName: appName.isEmpty ? '记账本' : appName,
                      applicationVersion: appVersionLabel,
                      applicationLegalese: 'By Sciroccogti & AnhaoROMA',
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Center(
            child: Text(
              '版本号来自安装包的构建信息（PackageInfo），随每次构建自动更新。',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}
