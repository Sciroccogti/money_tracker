/*
 * @file main.dart
 * @author Sciroccogti (scirocco_gti@yeah.net)
 * @brief 入口：初始化数据库、读取真实版本与主题设置，再启动四 Tab 界面。
 * @date 2022-08-10 13:24:46
 * @modified: 2026-12-26
 */

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:money_tracker/database/dbprovider.dart';
import 'package:money_tracker/pages/accounts.dart';
import 'package:money_tracker/pages/home.dart';
import 'package:money_tracker/pages/more.dart';
import 'package:money_tracker/pages/stats.dart';
import 'package:money_tracker/pages/submit.dart';
import 'package:money_tracker/theme_controller.dart';
import 'package:money_tracker/vars.dart';
import 'package:month_year_picker/month_year_picker.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 等真实版本信息拿到再启动，保证「关于」首次打开显示的就是当前安装包版本
  try {
    final PackageInfo packageInfo = await PackageInfo.fromPlatform();
    appName = packageInfo.appName;
    packageName = packageInfo.packageName;
    appVersion = packageInfo.version;
    appBuildNumber = packageInfo.buildNumber;
  } catch (error) {
    debugPrint('读取应用版本信息失败：$error');
  }

  final DBProvider provider = await DBProvider.getInstanceAndInit();

  // 必须等分类/账户加载完再启动：否则记账页首帧读到的是空分类，
  // 而加载完成后又没有任何通知，界面会一直空着
  await provider.loadMeta();

  // 回收站只保留最近 30 天，启动时顺手清掉过期的；清理失败不影响启动。
  try {
    await provider.purgeExpiredDeletedBills();
  } catch (error) {
    debugPrint('清理过期回收站账单失败：$error');
  }

  await ThemeController.instance.load();

  runApp(MultiProvider(
    providers: <ChangeNotifierProvider<ChangeNotifier>>[
      ChangeNotifierProvider<DBProvider>.value(value: provider),
      ChangeNotifierProvider<ThemeController>.value(
          value: ThemeController.instance),
    ],
    child: const MyApp(),
  ));
}

class MyApp extends StatelessWidget {
  const MyApp({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final ThemeMode themeMode = context.watch<ThemeController>().mode;
    final Color seed = primaryColorDark;

    return MaterialApp(
      title: '记账本',
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: seed,
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: seed,
        brightness: Brightness.dark,
      ),
      themeMode: themeMode,
      home: const MyStatefulWidget(),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        MonthYearPickerLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[
        Locale('zh', 'CN'),
        Locale('en', 'US'),
      ],
      locale: const Locale('zh', 'CN'),
      debugShowCheckedModeBanner: false,
    );
  }
}

class MyStatefulWidget extends StatefulWidget {
  const MyStatefulWidget({Key? key}) : super(key: key);

  @override
  State<MyStatefulWidget> createState() => _MyStatefulWidgetState();
}

class _MyStatefulWidgetState extends State<MyStatefulWidget> {
  int _curPageIndex = 0;

  static const List<Widget> _pages = <Widget>[
    HomePage(),
    StatsPage(),
    AccountsPage(),
    MorePage(),
  ];

  void _openAddBill() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (BuildContext context) => const SubmitPage(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final bool showAddBill = _curPageIndex <= 1;

    return Scaffold(
      // IndexedStack 保留每个 Tab 的滚动位置和已加载数据
      body: IndexedStack(
        index: _curPageIndex,
        children: _pages,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _curPageIndex,
        onDestinationSelected: (int index) {
          setState(() {
            _curPageIndex = index;
          });
        },
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: const <NavigationDestination>[
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: '账单',
          ),
          NavigationDestination(
            icon: Icon(Icons.insert_chart_outlined),
            selectedIcon: Icon(Icons.insert_chart),
            label: '统计',
          ),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet),
            label: '账户',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: '我的',
          ),
        ],
      ),
      floatingActionButton: showAddBill
          ? FloatingActionButton(
              heroTag: 'add-bill-fab',
              onPressed: _openAddBill,
              tooltip: '记一笔',
              child: const Icon(Icons.add),
            )
          : null,
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
    );
  }
}
