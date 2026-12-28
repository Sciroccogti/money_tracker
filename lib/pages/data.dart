/*
 * @file data.dart
 * @brief 数据导出与恢复：CSV 复制/分享、完整 JSON 备份分享、从备份恢复、恢复前快照。
 * @date 2026-12-12
 */

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:money_tracker/database/backup_format.dart';
import 'package:money_tracker/database/bill.dart';
import 'package:money_tracker/database/dbprovider.dart';
import 'package:money_tracker/database/export_service.dart';
import 'package:money_tracker/platform_file_bridge.dart';

class DataPage extends StatefulWidget {
  const DataPage({Key? key}) : super(key: key);

  @override
  State<DataPage> createState() => _DataPageState();
}

class _DataPageState extends State<DataPage> {
  final DBProvider _provider = DBProvider.getInstance();
  final DateTime _now = DateTime.now();

  bool _allTime = true;
  List<Bill> _bills = const <Bill>[];
  List<BackupFileInfo> _localBackups = const <BackupFileInfo>[];
  bool _busy = false;
  int _loadToken = 0;
  int _backupsToken = 0;

  @override
  void initState() {
    super.initState();
    _provider.addListener(_reload);
    _reload();
    _loadLocalBackups();
  }

  @override
  void dispose() {
    _provider.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    final int token = ++_loadToken;
    final List<Bill> bills = await _provider.queryBills(
      start: _allTime ? null : DateTime(_now.year, _now.month),
      endExclusive: _allTime ? null : DateTime(_now.year, _now.month + 1),
    );
    if (!mounted || token != _loadToken) {
      return;
    }
    setState(() {
      _bills = bills;
    });
  }

  Future<void> _loadLocalBackups() async {
    final int token = ++_backupsToken;
    List<BackupFileInfo> backups = const <BackupFileInfo>[];
    try {
      backups = await ExportService.listLocalBackups();
    } catch (_) {
      // 列出历史快照失败不影响导出/恢复主流程
    }
    if (!mounted || token != _backupsToken) {
      return;
    }
    setState(() {
      _localBackups = backups;
    });
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _copyCsv() async {
    if (_bills.isEmpty) {
      _toast('这段时间没有账单');
      return;
    }
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(
      text: ExportService.toCsv(_bills),
    ));
    messenger.showSnackBar(SnackBar(
      content: Text('已复制 ${_bills.length} 条账单的 CSV，可直接粘进 Excel'),
    ));
  }

  String _stamp() {
    final DateTime now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${now.year}${two(now.month)}${two(now.day)}_'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}';
  }

  String _errorText(Object error) {
    if (error is PlatformException) {
      return error.message ?? error.code;
    }
    if (error is MissingPluginException) {
      return '当前平台不支持系统分享或文件选择';
    }
    return error.toString();
  }

  Future<void> _shareCsv() async {
    if (_busy) {
      return;
    }
    if (_bills.isEmpty) {
      _toast('这段时间没有账单');
      return;
    }
    await _shareContent(
      fileName: 'money_tracker_bills_${_stamp()}.csv',
      content: ExportService.toCsvFile(_bills),
      mimeType: 'text/csv',
      chooserTitle: '分享 CSV 账单',
    );
  }

  /// 生成并分享完整 JSON 备份：全部账户/分类（含归档）与全部账单（含回收站）。
  Future<void> _shareJson() async {
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
    });
    try {
      final BackupData data = await _provider.loadBackupData();
      final String json = BackupCodec.encode(data);
      await PlatformFileBridge.shareFile(
        fileName: 'money_tracker_backup_${_stamp()}.json',
        content: json,
        mimeType: 'application/json',
        chooserTitle: '分享账本备份',
      );
    } catch (error) {
      if (mounted) {
        _toast('导出失败：${_errorText(error)}');
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _shareContent({
    required String fileName,
    required String content,
    required String mimeType,
    required String chooserTitle,
  }) async {
    setState(() {
      _busy = true;
    });
    try {
      await PlatformFileBridge.shareFile(
        fileName: fileName,
        content: content,
        mimeType: mimeType,
        chooserTitle: chooserTitle,
      );
    } catch (error) {
      if (mounted) {
        _toast('分享失败：${_errorText(error)}');
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _shareLocalBackup(BackupFileInfo info) async {
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
    });
    try {
      final String content = await File(info.path).readAsString();
      await PlatformFileBridge.shareFile(
        fileName: info.name,
        content: content,
        mimeType: 'application/json',
        chooserTitle: info.isPreRestore ? '分享恢复前快照' : '分享账本备份',
      );
    } catch (error) {
      if (mounted) {
        _toast('分享失败：${_errorText(error)}');
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _showMessage(String title, String message) async {
    if (!mounted) {
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(child: Text(message)),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('好'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _pickAndRestore() async {
    if (_busy) {
      return;
    }
    PickedBackupFile? picked;
    try {
      picked = await PlatformFileBridge.pickBackupFile();
    } catch (error) {
      if (mounted) {
        _toast('无法选择文件：${_errorText(error)}');
      }
      return;
    }
    if (picked == null || !mounted) {
      return;
    }

    final BackupData backup;
    try {
      backup = BackupCodec.decode(picked.content);
    } on BackupFormatException catch (error) {
      await _showMessage('无法导入这份备份', error.message);
      return;
    }
    if (!mounted) {
      return;
    }

    final String backupTime = backup.exportedAt == null
        ? '未知'
        : ExportService.timeText(backup.exportedAt!.millisecondsSinceEpoch);
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('用备份覆盖当前数据？'),
          content: SingleChildScrollView(
            child: Text(
              '文件：${picked!.name}\n'
              '备份时间：$backupTime\n'
              '备份内容：${backup.bills.length} 条账单（其中回收站 ${backup.deletedBillCount} 条）、'
              '${backup.accounts.length} 个账户、${backup.categories.length} 个分类。\n\n'
              '恢复后，当前的全部账单、账户和分类都会被这份备份替换，无法撤销。\n'
              '恢复前会自动把当前数据另存一份快照（保留最近 5 份）。',
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('覆盖恢复'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) {
      return;
    }
    await _restoreFromBackup(backup, picked.name);
  }

  Future<void> _restoreFromBackup(BackupData backup, String fileName) async {
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
    });
    bool replaced = false;
    try {
      // 1. 先完整读出当前数据，2. 写成快照，3. 才允许覆盖。
      //    快照都写不出来就中止恢复，避免"回不去"。
      final BackupData current = await _provider.loadBackupData();
      await ExportService.writeSnapshot(BackupCodec.encode(current));
      await _provider.replaceAllData(backup);
      replaced = true;
      await _loadLocalBackups();
      if (!mounted) {
        return;
      }
      await _showMessage(
        '恢复完成',
        '已从「$fileName」恢复 ${backup.bills.length} 条账单'
            '（回收站 ${backup.deletedBillCount} 条）、${backup.accounts.length} 个账户、'
            '${backup.categories.length} 个分类。\n\n'
            '恢复前的数据已自动存为快照，可在本页「应用内备份文件」里分享出来。',
      );
    } catch (error) {
      if (mounted) {
        await _showMessage(
          replaced ? '恢复后刷新出错' : '恢复失败',
          replaced
              ? '数据已经恢复成功，但后续刷新出错：${_errorText(error)}。'
                  '请返回上一页后重新进入查看。'
              : '${_errorText(error)}\n\n当前数据没有被改动（数据库事务已回滚）。',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('导出与恢复'), centerTitle: true),
      body: Stack(
        children: <Widget>[
          ListView(
            padding: const EdgeInsets.all(12),
            children: <Widget>[
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('CSV 导出范围', style: theme.textTheme.labelMedium),
                      const SizedBox(height: 8),
                      Row(
                        children: <Widget>[
                          ChoiceChip(
                            label: const Text('全部'),
                            selected: _allTime,
                            onSelected: _busy
                                ? null
                                : (_) {
                                    setState(() {
                                      _allTime = true;
                                    });
                                    _reload();
                                  },
                          ),
                          const SizedBox(width: 8),
                          ChoiceChip(
                            label: Text('${_now.year}年${_now.month}月'),
                            selected: !_allTime,
                            onSelected: _busy
                                ? null
                                : (_) {
                                    setState(() {
                                      _allTime = false;
                                    });
                                    _reload();
                                  },
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text('共 ${_bills.length} 条账单（不含回收站）',
                          style: theme.textTheme.bodySmall),
                      const SizedBox(height: 4),
                      Text('范围只影响 CSV；下面的 JSON 备份始终包含全部数据。',
                          style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Card(
                child: Column(
                  children: <Widget>[
                    ListTile(
                      leading: const Icon(Icons.content_copy_outlined),
                      title: const Text('复制为 CSV'),
                      subtitle: const Text('带分类和账户名，可以直接粘到 Excel / 微信'),
                      onTap: _bills.isEmpty || _busy ? null : _copyCsv,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.table_view_outlined),
                      title: const Text('分享 CSV 文件'),
                      subtitle: const Text('生成 .csv 文件，通过系统分享发送或保存'),
                      onTap: _bills.isEmpty || _busy ? null : _shareCsv,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.backup_outlined),
                  title: const Text('分享完整备份（JSON）'),
                  subtitle: const Text(
                      '全部账户、分类与账单（含归档、含回收站）；可通过系统分享存到文件 / 网盘'),
                  onTap: _busy ? null : _shareJson,
                ),
              ),
              const SizedBox(height: 4),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.restore),
                  title: const Text('从备份恢复'),
                  subtitle: const Text('选择 JSON 备份文件；会覆盖当前数据，恢复前自动存快照'),
                  onTap: _busy ? null : _pickAndRestore,
                ),
              ),
              if (_localBackups.isNotEmpty) ...<Widget>[
                const SizedBox(height: 16),
                Text('应用内备份文件', style: theme.textTheme.labelMedium),
                const SizedBox(height: 4),
                Card(
                  child: Column(
                    children: <Widget>[
                      for (int i = 0; i < _localBackups.length; i++) ...<Widget>[
                        if (i > 0) const Divider(height: 1),
                        _BackupFileTile(
                          info: _localBackups[i],
                          onShare: _busy
                              ? null
                              : () => _shareLocalBackup(_localBackups[i]),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Text(
                '· 备份是明文 JSON，包含全部账目、账户名和备注，请不要公开分享。\n'
                '· 恢复会整体替换当前数据；恢复前自动保存的快照只保留最近 5 份。\n'
                '· 删除的账单会在回收站保留 ${DBProvider.recycleBinRetentionDays} 天，之后自动清理。',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 24),
            ],
          ),
          if (_busy)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: LinearProgressIndicator(minHeight: 2),
            ),
        ],
      ),
    );
  }
}

class _BackupFileTile extends StatelessWidget {
  const _BackupFileTile({Key? key, required this.info, required this.onShare})
      : super(key: key);

  final BackupFileInfo info;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    final DateTime time = DateTime.fromMillisecondsSinceEpoch(
        info.modified.millisecondsSinceEpoch);
    return ListTile(
      leading: Icon(info.isPreRestore ? Icons.history : Icons.save_alt),
      title: Text(info.isPreRestore ? '恢复前快照' : '旧版导出备份'),
      subtitle: Text(
        '${ExportService.timeText(time.millisecondsSinceEpoch)} · '
        '${ExportService.sizeText(info.bytes)}\n${info.name}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      isThreeLine: true,
      trailing: IconButton(
        icon: const Icon(Icons.ios_share),
        tooltip: '分享这份备份',
        onPressed: onShare,
      ),
    );
  }
}
