/*
 * @file accounts.dart
 * @brief 账户管理：余额一览 + 新增 / 编辑 / 归档。
 * @date 2026-12-12
 */

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:money_tracker/database/account.dart';
import 'package:money_tracker/database/dbprovider.dart';
import 'package:money_tracker/money_input.dart';
import 'package:money_tracker/vars.dart';

class AccountsPage extends StatefulWidget {
  const AccountsPage({Key? key}) : super(key: key);

  @override
  State<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends State<AccountsPage> {
  final DBProvider _provider = DBProvider.getInstance();
  Map<int, int> _balances = <int, int>{};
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
    final Map<int, int> balances = await _provider.accountBalancesCents();
    if (!mounted || token != _loadToken) {
      return;
    }
    setState(() {
      _balances = balances;
    });
  }

  int get _totalCents {
    int total = 0;
    // 含已归档账户：余额查询里也算上了它们，否则归档会让总资产少一块
    for (final Account account in _provider.allAccounts_) {
      final int? id = account.id;
      if (id != null) {
        total += _balances[id] ?? account.initialBalanceCents;
      }
    }
    return total;
  }

  static String _money(int cents) => formatCents(cents);

  static IconData _iconFor(int type) {
    switch (type) {
      case AccountType.debitCard:
        return Icons.credit_card;
      case AccountType.creditCard:
        return Icons.credit_score_outlined;
      case AccountType.eWallet:
        return Icons.account_balance_wallet_outlined;
      case AccountType.cash:
      default:
        return Icons.payments_outlined;
    }
  }

  Future<void> _editAccount([Account? account]) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);

    final TextEditingController nameController =
        TextEditingController(text: account?.name ?? '');
    final TextEditingController balanceController = TextEditingController(
      text: centsToAmountText(account?.initialBalanceCents ?? 0),
    );
    int type = account?.type ?? AccountType.cash;

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setDialogState) {
            return AlertDialog(
              title: Text(account == null ? '新增账户' : '编辑账户'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    TextField(
                      controller: nameController,
                      decoration: const InputDecoration(labelText: '账户名'),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      value: type,
                      decoration: const InputDecoration(labelText: '类型'),
                      items: <DropdownMenuItem<int>>[
                        for (final int value in <int>[
                          AccountType.cash,
                          AccountType.debitCard,
                          AccountType.creditCard,
                          AccountType.eWallet,
                        ])
                          DropdownMenuItem<int>(
                            value: value,
                            child: Text(AccountType.label(value)),
                          ),
                      ],
                      onChanged: (int? value) {
                        if (value != null) {
                          setDialogState(() {
                            type = value;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: balanceController,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true, signed: true),
                      decoration: const InputDecoration(
                        labelText: '期初余额',
                        helperText: '信用卡等负债可以填负数',
                      ),
                      inputFormatters: const <TextInputFormatter>[
                        SignedAmountTextInputFormatter(),
                      ],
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
      messenger.showSnackBar(const SnackBar(content: Text('账户名不能为空')));
      return;
    }
    final String balanceText = balanceController.text.trim();
    final int? parsedBalance =
        balanceText.isEmpty ? 0 : parseSignedAmountCents(balanceText);
    if (parsedBalance == null) {
      messenger.showSnackBar(
          const SnackBar(content: Text('期初余额格式不正确，最多两位小数')));
      return;
    }
    final int cents = parsedBalance;

    if (account == null) {
      final bool ok = await _provider.insertAccount(Account(
        name,
        type: type,
        initialBalanceCents: cents,
        sortOrder: _provider.accounts_.length,
      ));
      if (!ok) {
        messenger.showSnackBar(const SnackBar(content: Text('已经有同名账户了')));
      }
    } else {
      account.name = name;
      account.type = type;
      account.initialBalanceCents = cents;
      final bool ok = await _provider.updateAccount(account);
      if (!ok) {
        messenger.showSnackBar(const SnackBar(content: Text('已经有同名账户了')));
      }
    }
  }

  Future<void> _archiveAccount(Account account) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final int? id = account.id;
    if (id == null) {
      return;
    }
    if (_provider.accounts_.length <= 1) {
      messenger.showSnackBar(const SnackBar(content: Text('至少要保留一个账户')));
      return;
    }
    // 还有余额就归档，会让这笔钱从总资产里凭空消失
    final int balance = _balances[id] ?? account.initialBalanceCents;
    if (balance != 0) {
      messenger.showSnackBar(SnackBar(
        content: Text('这个账户还有 ${_money(balance)}，先转出或改成 0 再归档'),
      ));
      return;
    }

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text('归档「${account.name}」？'),
          content: const Text('归档后不再出现在记账页的账户列表里，随时可以在这里恢复。'),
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
      await _provider.archiveAccount(id);
    }
  }

  Future<void> _unarchiveAccount(Account account) async {
    final int? id = account.id;
    if (id == null) {
      return;
    }
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final bool ok = await _provider.unarchiveAccount(id);
    if (!ok) {
      messenger.showSnackBar(
          const SnackBar(content: Text('已有同名的未归档账户，无法恢复')));
    }
  }

  Widget _buildAccountTile(Account account) {
    final int balance = _balances[account.id] ?? account.initialBalanceCents;
    final Color? negativeColor =
        balance < 0 ? Theme.of(context).colorScheme.error : null;
    return ListTile(
      leading: Icon(_iconFor(account.type)),
      title: Text(account.name),
      subtitle: Text(AccountType.label(account.type)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            _money(balance),
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: negativeColor,
            ),
          ),
          PopupMenuButton<String>(
            onSelected: (String value) {
              if (value == 'edit') {
                _editAccount(account);
              } else if (value == 'archive') {
                _archiveAccount(account);
              }
            },
            itemBuilder: (BuildContext context) {
              return const <PopupMenuEntry<String>>[
                PopupMenuItem<String>(value: 'edit', child: Text('编辑')),
                PopupMenuItem<String>(value: 'archive', child: Text('归档')),
              ];
            },
          ),
        ],
      ),
    );
  }

  Widget _buildArchivedTile(Account account) {
    final int balance = _balances[account.id] ?? account.initialBalanceCents;
    final Color muted = Theme.of(context).disabledColor;
    return ListTile(
      leading: Icon(_iconFor(account.type), color: muted),
      title: Text(account.name, style: TextStyle(color: muted)),
      subtitle: Text('已归档 · 余额 ${_money(balance)}'),
      trailing: TextButton(
        onPressed: () => _unarchiveAccount(account),
        child: const Text('恢复'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<Account> accounts = _provider.accounts_;
    final List<Account> archived = _provider.archivedAccounts_;
    final int total = _totalCents;

    return Scaffold(
      appBar: AppBar(title: const Text('账户'), centerTitle: true),
      floatingActionButton: FloatingActionButton(
        heroTag: 'add-account-fab',
        onPressed: () => _editAccount(),
        tooltip: '新增账户',
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: <Widget>[
          _TotalCard(totalCents: total),
          Expanded(
            child: (accounts.isEmpty && archived.isEmpty)
                ? const Center(child: Text('还没有账户'))
                : ListView(
                    children: <Widget>[
                      ...accounts.map(_buildAccountTile),
                      if (archived.isNotEmpty) ...<Widget>[
                        const Divider(height: 24),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                          child: Text('已归档',
                              style: Theme.of(context).textTheme.titleSmall),
                        ),
                        ...archived.map(_buildArchivedTile),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _TotalCard extends StatelessWidget {
  const _TotalCard({Key? key, required this.totalCents}) : super(key: key);

  final int totalCents;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('总资产', style: Theme.of(context).textTheme.labelMedium),
            const SizedBox(height: 4),
            Text(
              formatCents(totalCents),
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w700,
                color: totalCents < 0
                    ? Theme.of(context).colorScheme.error
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
