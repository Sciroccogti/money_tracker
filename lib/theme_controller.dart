/*
 * @file theme_controller.dart
 * @brief 外观模式（跟随系统 / 浅色 / 深色）的全局状态，持久化在本机 Settings 表。
 * @date 2026-12-26
 */

import 'package:flutter/material.dart';
import 'package:money_tracker/database/dbprovider.dart';

class ThemeController extends ChangeNotifier {
  ThemeController._();

  static final ThemeController instance = ThemeController._();

  static const String settingKey = 'theme_mode';

  ThemeMode _mode = ThemeMode.system;
  ThemeMode get mode => _mode;

  Future<void> load() async {
    try {
      _mode = _parse(await DBProvider.getInstance().getSetting(settingKey));
    } catch (error) {
      debugPrint('读取主题设置失败，回落为跟随系统：$error');
      _mode = ThemeMode.system;
    }
  }

  Future<void> setMode(ThemeMode mode) async {
    if (mode == _mode) {
      return;
    }
    await DBProvider.getInstance().setSetting(settingKey, mode.name);
    _mode = mode;
    notifyListeners();
  }

  static ThemeMode _parse(String? value) {
    for (final ThemeMode mode in ThemeMode.values) {
      if (mode.name == value) {
        return mode;
      }
    }
    return ThemeMode.system;
  }
}
