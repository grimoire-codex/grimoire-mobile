import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grimoire_app/connect/single_sign_on.dart';
import 'package:grimoire_app/widgets/open_file.dart';
import 'package:grimoire_client/grimoire_client.dart';
import 'package:grimoire_mobile/phone.dart';

/// Answers for the phone: where its temporary files go, and what its own
/// dialogs were asked.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory temp;
  late List<(String, String)> saved;
  String? answer;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('phone');
    saved = [];
    answer = '/chosen';
    messenger
      ..setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => temp.path,
      )
      ..setMockMethodCallHandler(const MethodChannel('flutter_file_dialog'), (call) async {
        final path = (call.arguments as Map)['sourceFilePath'] as String;
        saved.add(((call.arguments as Map)['fileName'] as String, File(path).readAsStringSync()));
        return answer;
      });
  });
  tearDown(() => temp.delete(recursive: true));

  List<FileSystemEntity> left() => temp.listSync(recursive: true).whereType<File>().toList();

  StreamedDownload download(List<String> parts, {bool breaks = false}) =>
      StreamedDownload(() async* {
        for (final part in parts) {
          yield part.codeUnits;
        }
        if (breaks) throw const GrimoireException('cut off');
      }());

  test('saves by handing the phone a file, and clears it up', () async {
    expect(
      await saveBytesOnPhone('Ilse / Moth.json', Uint8List.fromList('{}'.codeUnits)),
      '/chosen',
    );
    expect(await saveStreamOnPhone('map.png', () async => download(['ab', 'cd'])), '/chosen');
    expect(saved, [('Ilse - Moth.json', '{}'), ('map.png', 'abcd')]);
    expect(left(), isEmpty);
  });

  test('cancelled, or cut off, nothing is saved', () async {
    answer = null;
    expect(await saveBytesOnPhone('a.txt', Uint8List(0)), isNull);
    saved.clear();
    await expectLater(
      saveStreamOnPhone('map.png', () async => download(['ab'], breaks: true)),
      throwsA(isA<GrimoireException>()),
    );
    expect(saved, isEmpty);
    expect(left(), isEmpty);
  });

  test('never opens a file that could run', () async {
    expect(await openFileOnPhone('install.apk', Uint8List(0)), isFalse);
    expect(left(), isEmpty);
  });

  test('what was opened elsewhere is forgotten at the next start', () async {
    messenger.setMockMethodCallHandler(
      const MethodChannel('open_file'),
      (_) async => '{"type":0,"message":"done"}',
    );
    expect(await openFileOnPhone('map.pdf', Uint8List.fromList([1])), isTrue);
    expect(left(), hasLength(1));
    await forgetPassingFiles();
    expect(left(), isEmpty);
  });

  test('signs in through the system, and closing its window gives up', () async {
    final client = GrimoireClient(baseUrl: Uri.parse('https://home.example'));
    Object answer = 'grimoire://oauth?code=c&state=s';
    late Uri page;
    messenger.setMockMethodCallHandler(const MethodChannel('flutter_web_auth_2'), (call) async {
      if (call.method != 'authenticate') return null;
      page = Uri.parse((call.arguments as Map)['url'] as String);
      expect((call.arguments as Map)['callbackUrlScheme'], 'grimoire');
      return answer is Exception ? throw answer : answer;
    });
    expect(await signInOnPhone(SingleSignOn(client)), Uri.parse('grimoire://oauth?code=c&state=s'));
    expect(page.path, '/api/auth/openid/login');
    expect(page.queryParameters['redirect_uri'], 'grimoire://oauth');
    answer = PlatformException(code: 'CANCELED');
    expect(await signInOnPhone(SingleSignOn(client)), isNull);
    answer = PlatformException(code: 'EUNKNOWN');
    await expectLater(signInOnPhone(SingleSignOn(client)), throwsA(isA<GrimoireException>()));
  });

  test('a photo is named for what it is', () {
    Upload photo(String name, List<int> bytes) => photoUpload(name, Uint8List.fromList(bytes));
    final jpeg = photo('IMG_1.HEIC', [0xFF, 0xD8, 0xFF, 0xE0]);
    expect((jpeg.filename, jpeg.contentType), ('IMG_1.jpg', 'image/jpeg'));
    final webp = photo('a.png', [...'RIFF'.codeUnits, 0, 0, 0, 0, ...'WEBP'.codeUnits]);
    expect((webp.filename, webp.contentType), ('a.webp', 'image/webp'));
    expect(photo('b', 'GIF89a'.codeUnits).contentType, 'image/gif');
    expect(photo('c.png', [0x89, 0x50]).contentType, 'image/png');
  });

  test('asks the phone its time zone', () async {
    messenger.setMockMethodCallHandler(
      const MethodChannel('flutter_timezone'),
      (_) async => throw PlatformException(code: 'no'),
    );
    expect(await phoneTimeZone(), isNull);
  });

  test('the phone app has tabs and no local folders', () {
    final host = phoneHost();
    expect((host.phone, host.device, host.localLibraries), (true, 'phone', null));
    expect(host.userAgent, startsWith('GrimoireMobile/dev ('));
  });
}
