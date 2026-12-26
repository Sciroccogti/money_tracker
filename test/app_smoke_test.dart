import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/database/bill.dart';
import 'package:money_tracker/database/dbprovider.dart';
import 'package:money_tracker/main.dart';
import 'package:money_tracker/theme_controller.dart';
import 'package:money_tracker/vars.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfiNoIsolate, sqfliteFfiInit;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late DBProvider provider;

  setUpAll(() async {
    sqfliteFfiInit();
    sqflite.databaseFactory = databaseFactoryFfiNoIsolate;
    tempDir = await Directory.systemTemp.createTemp('money_tracker_app_test_');
    provider = await DBProvider.initForTesting(
        p.join(tempDir.path, 'money_tracker_test.db'));
    await provider.loadMeta();
    await ThemeController.instance.load();

    appName = 'money_tracker';
    packageName = 'com.sciroccogti.money_tracker';
    appVersion = '0.5.0';
    appBuildNumber = '3';
  });

  tearDownAll(() async {
    try {
      final sqflite.Database db = await provider.db;
      await db.close();
    } catch (_) {
      // ignore
    }
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {
      // ignore
    }
    appVersion = '';
    appBuildNumber = '';
  });

  Widget buildApp() {
    return MultiProvider(
      providers: <ChangeNotifierProvider<ChangeNotifier>>[
        ChangeNotifierProvider<DBProvider>.value(value: provider),
        ChangeNotifierProvider<ThemeController>.value(
            value: ThemeController.instance),
      ],
      child: const MyApp(),
    );
  }

  testWidgets('四 Tab 底部导航：我的页显示真实版本、设置可切换主题、关于页有版本号',
      (WidgetTester tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    // 四个底部 Tab 都在
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(find.text('账单'), findsOneWidget);
    expect(find.text('统计'), findsOneWidget);
    expect(find.text('账户'), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);

    // 切到「我的」
    await tester.tap(find.byIcon(Icons.person_outline));
    await tester.pumpAndSettle();
    expect(find.text('版本 0.5.0 (3) · 数据只保存在这台设备'), findsOneWidget);

    // 进关于页，版本号来自 globals（真实 PackageInfo）
    await tester.tap(find.text('关于'));
    await tester.pumpAndSettle();
    expect(find.text('0.5.0 (3)'), findsOneWidget);
    expect(find.text('com.sciroccogti.money_tracker'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    // 进设置页，切深色 → ThemeController 状态与持久化值都变
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    expect(find.text('跟随系统'), findsOneWidget);
    expect(find.text('深色'), findsOneWidget);
    await tester.tap(find.text('深色'));
    await tester.pumpAndSettle();
    expect(ThemeController.instance.mode, ThemeMode.dark);
    expect(await provider.getSetting(ThemeController.settingKey), 'dark');

    // 恢复默认，避免影响同文件其他测试
    await tester.tap(find.text('跟随系统'));
    await tester.pumpAndSettle();
    expect(ThemeController.instance.mode, ThemeMode.system);
  });

  testWidgets('切到统计/账户 Tab 不报错；空数据统计有提示', (WidgetTester tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.insert_chart_outlined));
    await tester.pumpAndSettle();
    expect(find.text('这段时间还没有账单'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.account_balance_wallet_outlined));
    await tester.pumpAndSettle();
    expect(find.text('总资产'), findsOneWidget);
    expect(find.text('现金'), findsWidgets);
  });

  testWidgets('统计下钻：点分类图例进入该月分类账单列表', (WidgetTester tester) async {
    final DateTime now = DateTime.now();
    final DateTime day = DateTime(now.year, now.month, 10);
    await provider.insertBill(Bill(
      1,
      0,
      12345,
      DateTime(now.year, now.month, 10, 12).millisecondsSinceEpoch,
      '统计测试支出',
      categoryId: 1,
      occurredDay: dayKeyFromDateTime(day),
    ));

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.insert_chart_outlined));
    await tester.pumpAndSettle();
    expect(find.text('${now.year}年${now.month}月'), findsOneWidget);
    expect(find.textContaining('日均支出'), findsOneWidget);
    expect(find.text('餐饮'), findsWidgets);

    await tester.ensureVisible(find.text('餐饮').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('餐饮').last);
    await tester.pumpAndSettle();
    expect(find.text('${now.year}年${now.month}月 · 餐饮'), findsOneWidget);
    expect(find.text('统计测试支出'), findsOneWidget);
  });

  testWidgets('账单左滑删除：确认 → 从列表消失 → 点撤销恢复', (WidgetTester tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    expect(find.text('统计测试支出'), findsOneWidget);

    await tester.drag(find.text('统计测试支出'), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('删除这笔账单？'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, '删除'));
    await tester.pumpAndSettle();
    expect(find.text('统计测试支出'), findsNothing);
    expect(await provider.queryBills(), isEmpty);
    expect((await provider.queryDeletedBills()).length, 1);

    // 提示条里的撤销走软删除恢复
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(find.text('统计测试支出'), findsOneWidget);
    expect((await provider.queryDeletedBills()), isEmpty);
  });
}
