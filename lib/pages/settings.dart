/*
 * @file settings.dart
 * @brief 设置页：外观主题（跟随系统 / 浅色 / 深色），选择即保存到本机。
 * @date 2026-12-26
 */

import 'package:flutter/material.dart';
import 'package:money_tracker/theme_controller.dart';
import 'package:provider/provider.dart';

import 'about.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({Key? key}) : super(key: key);

  static String _label(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.system:
        return '跟随系统';
      case ThemeMode.light:
        return '浅色';
      case ThemeMode.dark:
        return '深色';
    }
  }

  static IconData _icon(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.system:
        return Icons.brightness_auto_outlined;
      case ThemeMode.light:
        return Icons.light_mode_outlined;
      case ThemeMode.dark:
        return Icons.dark_mode_outlined;
    }
  }

  Future<void> _setMode(BuildContext context, ThemeMode mode) async {
    final ThemeController controller = context.read<ThemeController>();
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      await controller.setMode(mode);
    } catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('保存主题设置失败：$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeMode current = context.watch<ThemeController>().mode;
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('设置'), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text('外观', style: theme.textTheme.labelLarge),
          ),
          Card(
            child: Column(
              children: <Widget>[
                for (final ThemeMode mode in ThemeMode.values)
                  RadioListTile<ThemeMode>(
                    value: mode,
                    groupValue: current,
                    onChanged: (ThemeMode? value) {
                      if (value != null && value != current) {
                        _setMode(context, value);
                      }
                    },
                    secondary: Icon(_icon(mode)),
                    title: Text(_label(mode)),
                    subtitle: mode == ThemeMode.system
                        ? const Text('跟随手机的浅色 / 深色模式')
                        : null,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              '主题设置保存在本机，重启后仍然生效；恢复备份不会改动它。',
              style: theme.textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 24),
          Card(
            child: ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('喜欢这个应用？'),
              subtitle: const Text('在「关于」里可以看版本、开源地址和许可信息'),
              onTap: () {
                Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const AboutPage()));
              },
            ),
          ),
        ],
      ),
    );
  }
}
