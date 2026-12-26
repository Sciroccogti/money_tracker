import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/vars.dart';

void main() {
  tearDown(() {
    appVersion = '';
    appBuildNumber = '';
  });

  test('关于页版本标签来自真实 version + buildNumber', () {
    appVersion = '0.5.0';
    appBuildNumber = '3';
    expect(appVersionLabel, '0.5.0 (3)');
  });

  test('版本信息缺失时不伪造版本号', () {
    appVersion = '';
    appBuildNumber = '';
    expect(appVersionLabel, '未知版本');
    appVersion = '0.5.0';
    appBuildNumber = '';
    expect(appVersionLabel, '0.5.0');
  });
}
