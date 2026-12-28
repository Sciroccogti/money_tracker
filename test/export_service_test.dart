import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/database/bill.dart';
import 'package:money_tracker/database/export_service.dart';

void main() {
  final int t1 = DateTime(2026, 12, 26, 9, 5).millisecondsSinceEpoch;
  final int t2 = DateTime(2026, 1, 2, 3, 4).millisecondsSinceEpoch;

  test('timeText 两位补零', () {
    expect(ExportService.timeText(t2), '2026-01-02 03:04');
  });

  test('typeLabel 覆盖支出/收入/转账/未知类型', () {
    expect(ExportService.typeLabel(0), '支出');
    expect(ExportService.typeLabel(1), '收入');
    expect(ExportService.typeLabel(2), '转账');
    expect(ExportService.typeLabel(9), '其他');
  });

  test('CSV 金额由整数分直接生成、特殊字符正确转义', () {
    final Bill outlay = Bill(1, 0, 1234, t1, '午饭, "加蛋"\n第二行',
        id: 1, categoryName: '餐饮', accountName: '现金');
    final Bill transfer = Bill(3, 2, 500, t1, '',
        id: 2,
        transferAccountId: 4,
        accountName: '支付宝',
        transferAccountName: '微信');
    final String csv = ExportService.toCsv(<Bill>[outlay, transfer]);
    final List<String> lines = csv.split('\n');

    expect(lines.first, '时间,类型,金额,分类,账户,转入账户,备注');
    expect(csv, contains('2026-12-26 09:05,支出,12.34,餐饮,现金,,"午饭, ""加蛋""'));
    expect(csv, contains('2026-12-26 09:05,转账,5.00,,支付宝,微信,'));
    expect(csv.endsWith('\n'), isTrue);
  });

  test('CSV 文件带 UTF-8 BOM，剪贴板版本不带', () {
    final Bill bill = Bill(1, 0, 5, t1, '', id: 1, accountName: '现金');
    final List<Bill> bills = <Bill>[bill];
    expect(ExportService.toCsvFile(bills), '\uFEFF${ExportService.toCsv(bills)}');
    expect(ExportService.toCsv(bills).startsWith('\uFEFF'), isFalse);
    // 0.05 元，不能被浮点格式化成别的值
    expect(ExportService.toCsv(bills), contains(',0.05,'));
  });

  test('sizeText', () {
    expect(ExportService.sizeText(0), '0 B');
    expect(ExportService.sizeText(1024), '1.0 KB');
    expect(ExportService.sizeText(1024 * 1024), '1.0 MB');
  });
}
