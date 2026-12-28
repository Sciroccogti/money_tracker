import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/platform_file_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final List<MethodCall> calls = <MethodCall>[];
  Object? shareResult = true;
  Object? pickResult = <String, String>{'name': 'backup.json', 'content': '{"a":1}'};

  setUp(() {
    calls.clear();
    shareResult = true;
    pickResult = <String, String>{'name': 'backup.json', 'content': '{"a":1}'};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(PlatformFileBridge.channel, (MethodCall call) async {
      calls.add(call);
      if (call.method == 'shareFile') {
        return shareResult;
      }
      if (call.method == 'pickBackupFile') {
        return pickResult;
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(PlatformFileBridge.channel, null);
  });

  test('shareFile 把文件名/内容/MIME/标题传给原生侧', () async {
    await PlatformFileBridge.shareFile(
      fileName: 'backup.json',
      content: '{"hello":"世界"}',
      mimeType: 'application/json',
      chooserTitle: '分享账本备份',
    );
    expect(calls.length, 1);
    expect(calls.single.method, 'shareFile');
    final Map<dynamic, dynamic> args = calls.single.arguments as Map<dynamic, dynamic>;
    expect(args['fileName'], 'backup.json');
    expect(args['content'], '{"hello":"世界"}');
    expect(args['mimeType'], 'application/json');
    expect(args['chooserTitle'], '分享账本备份');
  });

  test('shareFile 原生返回非 true 时抛 PlatformException', () async {
    shareResult = false;
    await expectLater(
      PlatformFileBridge.shareFile(fileName: 'a.csv', content: 'x', mimeType: 'text/csv'),
      throwsA(isA<PlatformException>()),
    );
  });

  test('pickBackupFile 解码原生返回的 name/content', () async {
    final PickedBackupFile? picked = await PlatformFileBridge.pickBackupFile();
    expect(picked, isNotNull);
    expect(picked!.name, 'backup.json');
    expect(picked.content, '{"a":1}');
  });

  test('pickBackupFile 用户取消时返回 null', () async {
    pickResult = null;
    expect(await PlatformFileBridge.pickBackupFile(), isNull);
  });

  test('pickBackupFile 遇到无法识别的原生结果时报错', () async {
    pickResult = 42;
    await expectLater(
      PlatformFileBridge.pickBackupFile(),
      throwsA(isA<PlatformException>()),
    );
  });
}
