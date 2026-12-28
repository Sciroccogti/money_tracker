/*
 * @file platform_file_bridge.dart
 * @brief 系统分享 / 选择备份文件的 Dart 侧桥接（Android 原生实现见 MainActivity.kt）。
 * @date 2026-12-26
 */

import 'package:flutter/services.dart';

/// 原生文件选择器返回的一份备份。
class PickedBackupFile {
  final String name;
  final String content;

  const PickedBackupFile({required this.name, required this.content});
}

class PlatformFileBridge {
  const PlatformFileBridge._();

  static const MethodChannel channel =
      MethodChannel('com.sciroccogti.money_tracker/files');

  /// 让 Android 通过系统分享面板分享一段文本内容（由原生侧写入 cache/share/）。
  static Future<void> shareFile({
    required String fileName,
    required String content,
    required String mimeType,
    String chooserTitle = '分享',
  }) async {
    final bool? ok = await channel.invokeMethod<bool>('shareFile', <String, dynamic>{
      'fileName': fileName,
      'content': content,
      'mimeType': mimeType,
      'chooserTitle': chooserTitle,
    });
    if (ok != true) {
      throw PlatformException(
        code: 'SHARE_FAILED',
        message: '系统没有完成分享',
      );
    }
  }

  /// 打开系统文件选择器选择一份备份；用户取消时返回 null。
  static Future<PickedBackupFile?> pickBackupFile() async {
    final dynamic result = await channel.invokeMethod<dynamic>('pickBackupFile');
    if (result == null) {
      return null;
    }
    if (result is Map) {
      return PickedBackupFile(
        name: result['name']?.toString() ?? '备份文件',
        content: result['content']?.toString() ?? '',
      );
    }
    throw PlatformException(
      code: 'BAD_RESULT',
      message: '文件选择器返回了无法识别的数据',
    );
  }
}
