import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  String? clipboard;
  var reads = 0;

  setUp(() {
    clipboard = 'on the clipboard';
    reads = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          switch (call.method) {
            case 'Clipboard.setData':
              final arguments = call.arguments as Map<Object?, Object?>;
              clipboard = arguments['text'] as String?;
              return null;
            case 'Clipboard.getData':
              reads++;
              return <String, Object?>{'text': clipboard};
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  test('a write goes to the system clipboard', () async {
    await const PlatformClipboardAccess().writeText('copied');
    expect(clipboard, 'copied');
  });

  test('a read in a user gesture gives the text', () async {
    final text = await const PlatformClipboardAccess().readText(
      userGesture: true,
    );
    expect(text, 'on the clipboard');
  });

  test('a read outside a gesture is refused without touching it', () async {
    final text = await const PlatformClipboardAccess().readText(
      userGesture: false,
    );
    expect(text, isNull);
    expect(reads, 0);
  });
}
