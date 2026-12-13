/*
 * @file data.dart
 * @brief 数据导出页：复制 CSV / 导出 JSON 备份。
 * @date 2026-12-12
 */

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:money_tracker/database/bill.dart';
import 'package:money_tracker/database/dbprovider.dart';
import 'package:money_tracker/database/export_service.dart';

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
  String? _lastPath;
  bool _busy = false;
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

  Future<void> _exportJson() async {
    if (_busy) {
      return;
    }
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
    });
    try {
      final String json = ExportService.toJson(
        bills: _bills,
        accounts: _provider.allAccounts_,
        categories: _provider.categories_,
      );
      final String path = await ExportService.writeBackup(json);
      if (!mounted) {
        return;
      }
      setState(() {
        _lastPath = path;
      });
      messenger.showSnackBar(const SnackBar(content: Text('备份已写入文件')));
    } catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('导出失败：$error')));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _copyPath() async {
    final String? path = _lastPath;
    if (path == null) {
      return;
    }
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: path));
    messenger.showSnackBar(const SnackBar(content: Text('路径已复制')));
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final String? lastPath = _lastPath;

    return Scaffold(
      appBar: AppBar(title: const Text('导出数据'), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: <Widget>[
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('导出范围', style: Theme.of(context).textTheme.labelMedium),
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      ChoiceChip(
                        label: const Text('全部'),
                        selected: _allTime,
                        onSelected: (_) {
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
                        onSelected: (_) {
                          setState(() {
                            _allTime = false;
                          });
                          _reload();
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text('共 ${_bills.length} 条账单',
                      style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: <Widget>[
                ListTile(
                  leading: const Icon(Icons.content_copy_outlined),
                  title: const Text('复制为 CSV'),
                  subtitle: const Text('带分类和账户名，可以直接粘到 Excel / 微信'),
                  onTap: _bills.isEmpty ? null : _copyCsv,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.save_alt),
                  title: const Text('导出 JSON 备份'),
                  subtitle: const Text('保存到应用私有目录，含账户与分类'),
                  onTap: _bills.isEmpty || _busy ? null : _exportJson,
                  trailing: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : null,
                ),
              ],
            ),
          ),
          if (lastPath != null) ...<Widget>[
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('最近一次备份',
                        style: Theme.of(context).textTheme.labelMedium),
                    const SizedBox(height: 8),
                    SelectableText(
                      lastPath,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: _copyPath,
                        icon: const Icon(Icons.copy, size: 16),
                        label: const Text('复制路径'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            '备份文件在应用私有目录里，卸载应用会一起删掉。'
            'Android 11 之后手机文件管理器可能看不到这个目录，'
            '建议定期把 JSON 复制到电脑或网盘。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
