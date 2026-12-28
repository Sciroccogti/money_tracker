/*
 * @file submit.dart
 * @author Sciroccogti (scirocco_gti@yeah.net)
 * @brief 
 * @date 2022-08-11 16:51:29
 * @modified: 2022-08-11 16:51:53
 */

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:money_tracker/database/account.dart';
import 'package:money_tracker/database/bill.dart';
import 'package:money_tracker/database/bill_repository.dart';
import 'package:money_tracker/database/category.dart';
import 'package:money_tracker/database/dbprovider.dart';
import 'package:money_tracker/money_input.dart';
import 'package:money_tracker/vars.dart';

import 'bill_actions.dart';

class SubmitPage extends StatefulWidget {
  const SubmitPage({Key? key, this.restorationId, this.bill}) : super(key: key);

  final String? restorationId;

  /// 传入表示「编辑这笔账单」，为 null 表示「记一笔」
  final Bill? bill;

  @override
  State<StatefulWidget> createState() => _SubmitPageState();
}

class _SubmitPageState extends State<SubmitPage>
    with TickerProviderStateMixin, RestorationMixin {
  late TabController _tabController;
  final RestorableDateTime _selectedDate =
      RestorableDateTime(DateTime.now()); // 选中的日期
  int? _selectedCategoryId;
  int? _selectedAccountId;

  /// 转账的转入账户（仅转账 Tab 用）
  int? _transferAccountId;

  /// 用来判断 Tab 真的换了，避免 TabController 动画每帧都 setState
  int _lastTabIndex = 0;

  /// 保存中：防止快速点两次确认按钮插入两笔相同的账单
  bool _saving = false;

  // 金额和备注由 controller 持有。之前是每次 build 新建一个临时 Bill 对象、
  // 靠 validator 的副作用往里塞值——只要中间发生一次 rebuild（比如点分类），
  // 已经输入的金额就会被丢掉，确认按钮静默失效。
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();

  static final ButtonStyle _pickerButtonStyle = OutlinedButton.styleFrom(
    visualDensity: VisualDensity.compact,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    textStyle: const TextStyle(fontSize: 13),
  );

  /// 是否处于编辑模式
  bool get _isEditing => widget.bill != null;

  @override
  String? get restorationId => widget.restorationId;
  late final RestorableRouteFuture<DateTime?> _restorableDatePickerRouteFuture =
      RestorableRouteFuture<DateTime?>(
    onComplete: (DateTime? newSelectedDate) {
      if (newSelectedDate != null) {
        final DateTime old = _selectedDate.value;
        setState(() {
          // DatePicker 只返回日期（时分是 00:00），这里保留用户已经选好的时分
          _selectedDate.value = DateTime(newSelectedDate.year,
              newSelectedDate.month, newSelectedDate.day, old.hour, old.minute);
        });
      }
    },
    onPresent: (NavigatorState navigator, Object? arguments) {
      return navigator.restorablePush(
        _datePickerRoute,
        arguments: _selectedDate.value.millisecondsSinceEpoch,
      );
    },
  );

  static Route<DateTime> _datePickerRoute(
    BuildContext context,
    Object? arguments,
  ) {
    return DialogRoute<DateTime>(
      context: context,
      builder: (BuildContext context) {
        return DatePickerDialog(
          restorationId: 'date_picker_dialog',
          initialEntryMode: DatePickerEntryMode.calendarOnly,
          initialDate: DateTime.fromMillisecondsSinceEpoch(arguments! as int),
          firstDate: DateTime(1999),
          lastDate: DateTime.now(),
        );
      },
    );
  }

  // restore the date as selected
  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(_selectedDate, 'selected_date');
    registerForRestoration(
        _restorableDatePickerRouteFuture, 'date_picker_route_future');
  }

  /// Bill.type 超出「支出/收入/转账」三个 Tab 时回落到支出，避免 initialIndex 越界
  static int _tabIndexFor(int? type) {
    if (type == null || type < 0 || type > 2) {
      return 0;
    }
    return type;
  }

  @override
  void initState() {
    super.initState();
    final Bill? bill = widget.bill;
    if (bill != null) {
      // 编辑模式：把原账单回填到表单
      _selectedDate.value = DateTime.fromMillisecondsSinceEpoch(bill.occurredAt);
      _selectedCategoryId = bill.categoryId;
      _selectedAccountId = bill.accountId;
      _transferAccountId = bill.transferAccountId;
      _amountController.text = centsToAmountText(bill.amountCents);
      _noteController.text = bill.note;
    } else {
      // 新增默认用第一个账户，省一次点击
      final List<Account> accounts = DBProvider.getInstance().accounts_;
      _selectedAccountId = accounts.isEmpty ? null : accounts.first.id;
    }
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: _tabIndexFor(bill?.type),
    );
    _lastTabIndex = _tabController.index;
    // 切到「转账」时底部账户选择器要隐藏，所以得跟着 Tab 重建
    _tabController.addListener(_onTabChanged);
  }

  void _onTabChanged() {
    if (_tabController.index == _lastTabIndex) {
      return;
    }
    _lastTabIndex = _tabController.index;
    if (!mounted) {
      return;
    }
    final int tab = _tabController.index;
    final Category? selectedCategory = _selectedCategoryId == null
        ? null
        : DBProvider.getInstance().catesById_[_selectedCategoryId];
    setState(() {
      // 支出/收入切 Tab 后，旧分类可能属于另一套类型；不能带着它提交
      if (tab != BillType.transfer.index &&
          (selectedCategory == null || selectedCategory.type != tab)) {
        _selectedCategoryId = null;
      }
    });
  }

  /// 当前是否在「转账」Tab
  bool get _isTransferTab => _tabController.index == BillType.transfer.index;

  @override
  void dispose() {
    _tabController.dispose();
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Widget buildCategoryList(int tabIndex) {
    // 转账没有分类概念，换成「转出 → 转入」面板
    if (tabIndex == BillType.transfer.index) {
      return _buildTransferPanel(context);
    }

    final DBProvider provider = DBProvider.getInstance();
    final List<Category> cates = provider.categoriesOfType(tabIndex);

    return GridView.builder(
        itemCount: cates.length,
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 80),
        itemBuilder: (BuildContext context, int index) {
          final Category curCate = cates[index];
          final bool selected =
              _selectedCategoryId != null && _selectedCategoryId == curCate.id;
          final Color color = selected
              ? typeColors_[tabIndex]
              : Theme.of(context).disabledColor;

          return GridTile(
            footer: Center(
                child: Text(
              curCate.name,
              style: TextStyle(color: color),
            )),
            child: TextButton(
              child: Icon(
                categoryIcons_[curCate.icon] ?? Icons.category_outlined,
                color: color,
              ),
              onPressed: () {
                setState(() {
                  _selectedCategoryId = curCate.id;
                });
              },
            ),
          );
        });
  }

  /// 转账 Tab：选转出、转入两个账户
  Widget _buildTransferPanel(BuildContext context) {
    final List<Account> accounts = DBProvider.getInstance().accounts_;
    // 键盘弹出后这块区域会被压得比较矮，做成可滚动避免溢出。
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            '转账只是在两个账户之间划转，不计入收入或支出',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 20),
          Row(
            children: <Widget>[
              Expanded(
                child: _AccountDropdown(
                  accounts: accounts,
                  value: _selectedAccountId,
                  hint: '转出账户',
                  isExpanded: true,
                  onChanged: (int? value) {
                    setState(() {
                      _selectedAccountId = value;
                    });
                  },
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(Icons.arrow_forward, size: 18),
              ),
              Expanded(
                child: _AccountDropdown(
                  accounts: accounts,
                  value: _transferAccountId,
                  hint: '转入账户',
                  isExpanded: true,
                  onChanged: (int? value) {
                    setState(() {
                      _transferAccountId = value;
                    });
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 日期按钮只显示到「天」，时分由旁边的时间按钮负责，
  /// 免得出现「今天 00:00」这种界面承诺了精度、数据却没有的假象。
  String _dateLabel(DateTime date, DateTime now) {
    if (date.year == now.year &&
        date.month == now.month &&
        date.day == now.day) {
      return '今天';
    }
    if (date.year == now.year) {
      return '${date.month}月${date.day}日';
    }
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  String _timeLabel(DateTime date) =>
      '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';

  /// 只改时分，不动日期
  Future<void> _pickTime() async {
    final DateTime current = _selectedDate.value;
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedDate.value = DateTime(current.year, current.month,
            current.day, picked.hour, picked.minute);
      });
    }
  }

  /// 校验并写入（或更新）一笔账单；成功返回 true，由调用方决定是否 pop
  Future<bool> _submit() async {
    final DBProvider provider = DBProvider.getInstance();
    // 字符串直接换整数「分」，不经过 double：2.675 这类值不会因浮点误差少 1 分。
    final int? parsedCents = parseAmountCents(_amountController.text);
    final int amountCents = parsedCents ?? 0;
    final int? categoryId = _selectedCategoryId;
    final int? accountId = _selectedAccountId;
    final int? transferAccountId = _transferAccountId;
    final bool isTransfer = _isTransferTab;

    if (parsedCents == null || amountCents <= 0 || accountId == null) {
      _toast('请填写正确的金额并选择账户');
      return false;
    }
    if (isTransfer) {
      if (transferAccountId == null) {
        _toast('请选择转入账户');
        return false;
      }
      if (transferAccountId == accountId) {
        _toast('转出和转入不能是同一个账户');
        return false;
      }
    } else if (categoryId == null) {
      _toast('请选择分类');
      return false;
    }

    final Bill? editing = widget.bill;
    final DateTime d = _selectedDate.value;
    final DateTime occurred =
        DateTime(d.year, d.month, d.day, d.hour, d.minute);
    final Bill bill = Bill(
      accountId,
      _tabController.index,
      amountCents,
      // 归一化到「分」，避免带上打开页面那一刻的秒/毫秒
      occurred.millisecondsSinceEpoch,
      _noteController.text.trim(),
      id: editing?.id,
      occurredDay: dayKeyFromDateTime(occurred),
      // 转账没有分类，只在账户之间划转
      categoryId: isTransfer ? null : categoryId,
      transferAccountId: isTransfer ? transferAccountId : null,
      refundOf: editing?.refundOf,
    );

    try {
      if (bill.id == null) {
        await provider.insertBill(bill);
      } else {
        await provider.updateBill(bill);
      }
    } on LedgerValidationException catch (error) {
      if (mounted) {
        _toast(error.message);
      }
      return false;
    } catch (error) {
      if (mounted) {
        _toast('保存失败：$error');
      }
      return false;
    }
    return true;
  }

  /// 确认按钮：保存期间禁用按钮，成功后关闭页面，失败则留在表单里改。
  Future<void> _saveAndClose() async {
    if (_saving) {
      return;
    }
    setState(() {
      _saving = true;
    });
    final bool ok = await _submit();
    if (!mounted) {
      return;
    }
    if (ok) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _saving = false;
    });
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  /// 编辑模式下的删除：确认并删除后关掉当前页
  Future<void> _delete() async {
    final Bill? bill = widget.bill;
    if (bill == null) {
      return;
    }
    final NavigatorState navigator = Navigator.of(context);
    final bool deleted = await deleteBillWithConfirm(context, bill);
    if (deleted) {
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final DBProvider provider = DBProvider.getInstance();
    DateTime now = DateTime.now();
    DateTime date = _selectedDate.value;

    return Scaffold(
        appBar: AppBar(
          backgroundColor: Theme.of(context).secondaryHeaderColor,
          actions: _isEditing
              ? <Widget>[
                  IconButton(
                    onPressed: _delete,
                    icon: const Icon(Icons.delete_outline),
                    tooltip: '删除',
                  ),
                ]
              : null,
          title: TabBar(
            controller: _tabController,
            labelColor: Theme.of(context).colorScheme.onSecondaryContainer,
            labelStyle:
                const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            unselectedLabelColor: Theme.of(context).disabledColor,
            unselectedLabelStyle:
                const TextStyle(fontWeight: FontWeight.normal, fontSize: 16),
            indicatorColor: Theme.of(context).dividerColor,
            tabs: const [
              Tab(text: "支出"),
              Tab(text: "收入"),
              Tab(text: "转账"),
            ],
          ),
        ),
        // 用「上面分类可伸缩 + 下面输入区固定」的 Column，而不是把两块
        // 都塞进一个不可滚动的 GridView。Scaffold 默认会因键盘收缩 body，
        // GridView 的子项高度却仍按内容算，键盘弹出后金额/备注那一块就被
        // 挤到视口外、看不见也点不到。Column 里输入区始终贴在键盘上方，
        // 分类区不够高时自己滚动。
        body: Column(
          children: <Widget>[
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: <Widget>[
                  buildCategoryList(0),
                  buildCategoryList(1),
                  buildCategoryList(2),
                ],
              ),
            ),
            Container(
              color: Theme.of(context).colorScheme.secondaryContainer,
              padding: const EdgeInsets.all(10),
              child: Column(children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    OutlinedButton(
                      style: _pickerButtonStyle,
                      onPressed: () {
                        _restorableDatePickerRouteFuture.present();
                      },
                      child: Text(_dateLabel(date, now)),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton(
                      style: _pickerButtonStyle,
                      onPressed: _pickTime,
                      child: Text(_timeLabel(date)),
                    ),
                    Expanded(
                      child: TextFormField(
                        controller: _amountController,
                        textAlign: TextAlign.end,
                        decoration: const InputDecoration(
                          hintText: "0.0",
                          border: InputBorder.none,
                        ),
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        validator: (String? value) {
                          final int? amount = parseAmountCents(value);
                          if (amount == null || amount <= 0) {
                            return "请输入正确的金额！";
                          }
                          return null;
                        },
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        // 只允许合法的金额输入（最多两位小数），不合法就保留旧值
                        inputFormatters: const <TextInputFormatter>[
                          AmountTextInputFormatter(),
                        ],
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    // 转账 Tab 的账户在面板里选（转出/转入），这里就不重复显示了
                    if (!_isTransferTab)
                      _AccountDropdown(
                        accounts: provider.accounts_,
                        value: _selectedAccountId,
                        onChanged: (int? value) {
                          setState(() {
                            _selectedAccountId = value;
                          });
                        },
                      ),
                    Expanded(
                      child: TextFormField(
                        controller: _noteController,
                        decoration: const InputDecoration(
                          hintText: "备注",
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                    ElevatedButton(
                      onPressed: _saving ? null : _saveAndClose,
                      child: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.check),
                    )
                  ],
                ),
              ]),
            ),
          ],
        ));
  }
}

/// 打开记账页；传入 [bill] 即为编辑模式。
void openBillEditor(BuildContext context, Bill bill) {
  Navigator.of(context).push(MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => SubmitPage(bill: bill),
  ));
}

/// 账户选择器。
///
/// 账户列表可能还没加载完、或者选中的账户被归档了，value 不在 items 里时
/// DropdownButton 会直接断言崩溃，所以这里先回落成「未选择」。
class _AccountDropdown extends StatelessWidget {
  const _AccountDropdown({
    Key? key,
    required this.accounts,
    required this.value,
    required this.onChanged,
    this.hint = '账户',
    this.isExpanded = false,
  }) : super(key: key);

  final List<Account> accounts;
  final int? value;
  final ValueChanged<int?> onChanged;
  final String hint;
  final bool isExpanded;

  @override
  Widget build(BuildContext context) {
    final List<Account> available =
        accounts.where((Account account) => account.id != null).toList();
    final int? current =
        available.any((Account account) => account.id == value) ? value : null;

    return DropdownButton<int>(
      value: current,
      hint: Text(hint),
      isExpanded: isExpanded,
      underline: const SizedBox.shrink(),
      style: Theme.of(context).textTheme.bodyMedium,
      items: available
          .map((Account account) => DropdownMenuItem<int>(
                value: account.id,
                child: Text(account.name),
              ))
          .toList(),
      onChanged: onChanged,
    );
  }
}
