/*
 * @file categories.dart
 * @brief 分类管理：按收支分组，支持新增 / 编辑 / 排序 / 归档。
 * @date 2026-12-12
 */

import 'package:flutter/material.dart';
import 'package:money_tracker/database/category.dart';
import 'package:money_tracker/database/dbprovider.dart';
import 'package:money_tracker/vars.dart';

class CategoriesPage extends StatefulWidget {
  const CategoriesPage({Key? key}) : super(key: key);

  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage> {
  final DBProvider _provider = DBProvider.getInstance();

  @override
  void initState() {
    super.initState();
    _provider.addListener(_onChanged);
  }

  @override
  void dispose() {
    _provider.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  /// 新增前先选是支出分类还是收入分类
  Future<void> _addCategory() async {
    final int? type = await showModalBottomSheet<int>(
      context: context,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                leading: const Icon(Icons.remove_circle_outline),
                title: const Text('新增支出分类'),
                onTap: () =>
                    Navigator.of(sheetContext).pop(BillType.outlay.index),
              ),
              ListTile(
                leading: const Icon(Icons.add_circle_outline),
                title: const Text('新增收入分类'),
                onTap: () =>
                    Navigator.of(sheetContext).pop(BillType.income.index),
              ),
            ],
          ),
        );
      },
    );
    if (type == null || !mounted) {
      return;
    }
    await _editCategory(type: type);
  }

  Future<void> _editCategory({Category? category, required int type}) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);

    final TextEditingController nameController =
        TextEditingController(text: category?.name ?? '');
    String iconValue = category?.icon ?? '';

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setDialogState) {
            return AlertDialog(
              title: Text(category == null
                  ? (type == BillType.income.index ? '新增收入分类' : '新增支出分类')
                  : '编辑分类'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    TextField(
                      controller: nameController,
                      decoration: const InputDecoration(labelText: '分类名'),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: iconValue,
                      decoration: const InputDecoration(labelText: '图标'),
                      items: <DropdownMenuItem<String>>[
                        const DropdownMenuItem<String>(
                          value: '',
                          child: Text('默认图标'),
                        ),
                        for (final MapEntry<String, IconData> entry
                            in categoryIcons_.entries)
                          DropdownMenuItem<String>(
                            value: entry.key,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(entry.value, size: 18),
                                const SizedBox(width: 8),
                                Text(entry.key),
                              ],
                            ),
                          ),
                      ],
                      onChanged: (String? value) {
                        setDialogState(() {
                          iconValue = value ?? '';
                        });
                      },
                    ),
                  ],
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: const Text('取消'),
                ),
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                  child: const Text('保存'),
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmed != true) {
      return;
    }

    final String name = nameController.text.trim();
    if (name.isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('分类名不能为空')));
      return;
    }
    final String? icon = iconValue.isEmpty ? null : iconValue;

    bool ok;
    if (category == null) {
      ok = await _provider.insertCategory(Category(
        name,
        type: type,
        icon: icon,
        sortOrder: _provider.categoriesOfType(type).length,
      ));
    } else {
      category.name = name;
      category.icon = icon;
      ok = await _provider.updateCategory(category);
    }
    if (!ok) {
      messenger.showSnackBar(
        const SnackBar(content: Text('同类型下已经有同名分类了，换个名字吧')),
      );
    }
  }

  Future<void> _archiveCategory(Category category) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final int? id = category.id;
    if (id == null) {
      return;
    }

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text('归档「${category.name}」？'),
          content: const Text('归档后不再出现在记账页的分类里，历史账单的分类显示不受影响。'),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('归档'),
            ),
          ],
        );
      },
    );
    if (confirmed == true) {
      await _provider.archiveCategory(id);
      messenger.showSnackBar(SnackBar(content: Text('已归档「${category.name}」')));
    }
  }

  Widget _buildSection(BuildContext context, String title, int type) {
    final List<Category> list = _provider.categoriesOfType(type);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(title, style: Theme.of(context).textTheme.titleSmall),
        ),
        if (list.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text('暂无分类'),
          ),
        for (int index = 0; index < list.length; index++)
          ListTile(
            dense: true,
            leading: Icon(
              categoryIcons_[list[index].icon] ?? Icons.category_outlined,
            ),
            title: Text(list[index].name),
            trailing: PopupMenuButton<String>(
              onSelected: (String value) {
                final Category cate = list[index];
                switch (value) {
                  case 'up':
                    _provider.moveCategory(cate.id!, -1);
                    break;
                  case 'down':
                    _provider.moveCategory(cate.id!, 1);
                    break;
                  case 'edit':
                    _editCategory(category: cate, type: cate.type);
                    break;
                  case 'archive':
                    _archiveCategory(cate);
                    break;
                }
              },
              itemBuilder: (BuildContext context) {
                return <PopupMenuEntry<String>>[
                  PopupMenuItem<String>(
                    value: 'up',
                    enabled: index > 0,
                    child: const Text('上移'),
                  ),
                  PopupMenuItem<String>(
                    value: 'down',
                    enabled: index < list.length - 1,
                    child: const Text('下移'),
                  ),
                  const PopupMenuDivider(),
                  const PopupMenuItem<String>(
                      value: 'edit', child: Text('编辑')),
                  const PopupMenuItem<String>(
                      value: 'archive', child: Text('归档')),
                ];
              },
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('分类管理'), centerTitle: true),
      floatingActionButton: FloatingActionButton(
        heroTag: 'add-category-fab',
        onPressed: _addCategory,
        tooltip: '新增分类',
        child: const Icon(Icons.add),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 88),
        children: <Widget>[
          _buildSection(context, '支出分类', BillType.outlay.index),
          const Divider(height: 24),
          _buildSection(context, '收入分类', BillType.income.index),
        ],
      ),
    );
  }
}
