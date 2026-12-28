import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/database/dbprovider.dart';
import 'package:money_tracker/pages/submit.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfiNoIsolate, sqfliteFfiInit;

/// 退回 v0.5.0 的问题：记账页把「分类区 + 底部输入区」一起塞进了一个
/// NeverScrollableScrollPhysics 的 GridView。键盘弹出后 Scaffold 会压缩 body，
/// 但 GridView 的子项仍按固定高度排布，导致金额/备注那一块被键盘挡住。
/// 这里用真实的 viewInsets 模拟软键盘，确认输入框始终在键盘上方。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late DBProvider provider;

  setUpAll(() async {
    sqfliteFfiInit();
    sqflite.databaseFactory = databaseFactoryFfiNoIsolate;
    tempDir = await Directory.systemTemp.createTemp('money_tracker_submit_test_');
    provider = await DBProvider.initForTesting(
        p.join(tempDir.path, 'money_tracker_submit_test.db'));
    await provider.loadMeta();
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
  });

  Future<void> pumpSubmit(
    WidgetTester tester, {
    Size size = const Size(393, 851),
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: SubmitPage()));
    await tester.pumpAndSettle();
  }

  testWidgets('键盘弹出后金额、备注和确认按钮仍完整位于键盘上方', (WidgetTester tester) async {
    await pumpSubmit(tester);

    final Finder amountField = find.byType(TextFormField).at(0);
    final Finder noteField = find.byType(TextFormField).at(1);
    expect(find.byType(TextFormField), findsNWidgets(2));

    // 模拟用户点了金额输入框，系统弹出高 300 的键盘。
    await tester.tap(amountField);
    await tester.pump();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();

    const double keyboardTop = 851 - 300;
    final Rect amountRect = tester.getRect(amountField);
    final Rect noteRect = tester.getRect(noteField);
    final Rect checkRect = tester.getRect(find.byIcon(Icons.check));

    expect(amountRect.top, greaterThanOrEqualTo(0));
    expect(amountRect.bottom, lessThanOrEqualTo(keyboardTop));
    expect(noteRect.bottom, lessThanOrEqualTo(keyboardTop));
    expect(checkRect.bottom, lessThanOrEqualTo(keyboardTop));

    // 输入完金额和备注后，内容仍在键盘上方。
    await tester.enterText(amountField, '23.50');
    await tester.pump();
    await tester.enterText(noteField, '午饭');
    await tester.pump();
    expect(find.text('23.50'), findsOneWidget);
    expect(find.text('午饭'), findsOneWidget);
    expect(tester.getRect(amountField).bottom, lessThanOrEqualTo(keyboardTop));
    expect(tester.getRect(noteField).bottom, lessThanOrEqualTo(keyboardTop));
    expect(tester.takeException(), isNull);
  });

  testWidgets('小屏 + 键盘时分类区可滚动，切换转账 Tab 不溢出', (WidgetTester tester) async {
    await pumpSubmit(tester, size: const Size(393, 640));

    final Finder amountField = find.byType(TextFormField).at(0);
    await tester.tap(amountField);
    await tester.pump();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();

    const double keyboardTop = 640 - 300;
    expect(tester.getRect(amountField).bottom, lessThanOrEqualTo(keyboardTop));
    expect(tester.getRect(find.byType(TextFormField).at(1)).bottom,
        lessThanOrEqualTo(keyboardTop));

    // 分类区被压缩后仍能滚动看到最后一行分类。
    final Finder grid = find.byType(GridView).first;
    expect(tester.getRect(grid).bottom,
        lessThanOrEqualTo(tester.getRect(amountField).top));
    await tester.drag(grid, const Offset(0, -240));
    await tester.pumpAndSettle();
    final Rect lastCategory = tester.getRect(find.text('其他支出'));
    expect(lastCategory.bottom,
        lessThanOrEqualTo(tester.getRect(grid).bottom + 0.01));
    expect(lastCategory.top, greaterThanOrEqualTo(tester.getRect(grid).top));

    // 键盘还在时切到转账，两个账户选择器仍然可见、不溢出。
    await tester.tap(find.text('转账'));
    await tester.pumpAndSettle();
    expect(find.byType(DropdownButton<int>), findsNWidgets(2));
    expect(find.text('转入账户'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
