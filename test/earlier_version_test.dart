import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grimoire_app/app/app_host.dart';
import 'package:grimoire_app/offline/offline_items.dart';
import 'package:grimoire_app/sources/source.dart';
import 'package:grimoire_app/sources/source_store.dart';
import 'package:grimoire_client/grimoire_client.dart';
import 'package:grimoire_mobile/earlier_version.dart';
import 'package:path/path.dart' as p;

class _Store implements SourceStore {
  List<Source> sources = [];
  String? active;
  final credentials = <String, Credentials>{};

  @override
  Future<SavedSources> load() async => SavedSources(sources, active);

  @override
  Future<void> saveList(List<Source> sources, String? activeId) async {
    this.sources = sources;
    active = activeId;
  }

  @override
  Future<void> saveCredentials(Source s) async => credentials[s.id] = s.credentials;

  @override
  Future<void> deleteCredentials(String id) async => credentials.remove(id);
}

Map<String, Object?> _download(String id, String server, {String status = 'done'}) => {
  'book': {
    'id': id,
    'title': 'Book $id',
    'filename': '$id.pdf',
    'content_token': 'v1',
    'page_count': 3,
  },
  'server_url': server,
  'status': status,
  'total': 3,
  'toc': [
    {'title': 'Panic', 'page': 2, 'level': 1, 'children': <Object?>[]},
  ],
};

void main() {
  late Directory data;
  late _Store store;
  const secure = FlutterSecureStorage();

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    data = await Directory.systemTemp.createTemp('bring-over');
    store = _Store();
  });
  tearDown(() => data.delete(recursive: true));

  void signedIn([Map<String, Object?>? session]) => FlutterSecureStorage.setMockInitialValues({
    'grimoire.session': ?(session == null ? null : jsonEncode(session)),
  });

  Future<void> downloads(List<Map<String, Object?>> books) async {
    final folder = await Directory(p.join(data.path, 'downloads')).create();
    await File(p.join(folder.path, 'manifest.json'))
        .writeAsString(jsonEncode({'version': 1, 'books': books}));
    for (final b in books) {
      final dir = await Directory(p.join(folder.path, '${(b['book']! as Map)['id']}')).create();
      await File(p.join(dir.path, 'book.pdf')).writeAsString('pdf');
      await File(p.join(dir.path, 'cover.webp')).writeAsString('cover');
    }
  }

  Map<String, OfflineItem> kept() {
    final c = ProviderContainer(overrides: [appDataDirProvider.overrideWithValue(data.path)]);
    addTearDown(c.dispose);
    return c.read(offlineItemsProvider);
  }

  test('a new phone has nothing to bring', () async {
    signedIn();
    await bringOver(store: store, appDataDir: data.path);
    expect(store.sources, isEmpty);
    expect(data.listSync(), isEmpty);
  });

  test('the server and its books come over, once', () async {
    signedIn({
      'base_url': 'https://home.example',
      'access_token': 'a',
      'refresh_token': 'r',
      'api_key': null,
      'user': {'id': 'u', 'username': 'rae', 'role': 'gm'},
    });
    await downloads([
      _download('b1', 'https://home.example'),
      _download('b2', 'http://10.0.0.5:9481'),
      _download('b3', 'https://home.example', status: 'failed'),
    ]);
    await bringOver(store: store, appDataDir: data.path);

    expect(
      [for (final s in store.sources) (s.name, s.username)],
      [('home.example', 'rae'), ('10.0.0.5', null)],
    );
    final [home, other] = store.sources;
    expect(store.active, home.id);
    expect(store.credentials, {home.id: const Credentials(accessToken: 'a', refreshToken: 'r')});
    final items = kept();
    expect(items.keys, unorderedEquals(['${home.id}/book/b1', '${other.id}/book/b2']));
    final book = items['${home.id}/book/b1']!;
    expect((book.title, book.size, book.toc.single.title), ('Book b1', 3, 'Panic'));
    expect(book.book.pageCount, 3);
    expect(Directory(p.join(data.path, 'downloads')).existsSync(), isFalse);
    expect(await secure.read(key: 'grimoire.session'), isNull);

    await bringOver(store: store, appDataDir: data.path);
    expect(store.sources, hasLength(2));
  });

  test('cut short, it carries on without a second copy of the server', () async {
    signedIn({'base_url': 'https://home.example', 'api_key': 'k'});
    await downloads([
      _download('b1', 'https://home.example'),
      _download('b2', 'https://home.example'),
    ]);
    // As left by a phone that stopped after moving the first book.
    final home = Source(
      id: 'one',
      name: 'Home',
      kind: SourceKind.remote,
      baseUrl: Uri.parse('https://home.example'),
    );
    store.sources = [home];
    final to = Directory(offlineItemDir(data.path, 'one', 'book', 'b1'))
      ..createSync(recursive: true);
    File(p.join(data.path, 'downloads', 'b1', 'book.pdf'))
        .renameSync(p.join(to.path, offlineFileName('b1.pdf', 'v1')));

    await bringOver(store: store, appDataDir: data.path);
    expect(store.sources, [home]);
    expect(kept().keys, unorderedEquals(['one/book/b1', 'one/book/b2']));
  });

  test('no library is lost or doubled, whatever its address looks like', () async {
    signedIn({'base_url': 'https://Home.Example:443', 'api_key': 'k'});
    Source source(String id) => Source(
      id: id,
      name: id,
      kind: SourceKind.remote,
      baseUrl: Uri.parse('https://home.example'),
    );
    store.sources = [source('mine'), source('guest')];
    await bringOver(store: store, appDataDir: data.path);
    expect([for (final s in store.sources) s.id], ['mine', 'guest']);
  });

  test('a damaged list is left alone, and the app starts', () async {
    signedIn();
    final folder = await Directory(p.join(data.path, 'downloads')).create();
    final list = File(p.join(folder.path, 'manifest.json'));
    await list.writeAsString('{"books": "none"}');
    await bringOver(store: store, appDataDir: data.path);
    expect(list.existsSync(), isTrue);
  });

  test('a sign-in that makes no sense is not kept', () async {
    FlutterSecureStorage.setMockInitialValues({'grimoire.session': 'not json'});
    await bringOver(store: store, appDataDir: data.path);
    expect(await secure.read(key: 'grimoire.session'), isNull);
    expect(store.sources, isEmpty);

    signedIn({'base_url': 'https://home.example', 'access_token': 7});
    await bringOver(store: store, appDataDir: data.path);
    expect(await secure.read(key: 'grimoire.session'), isNull);
    expect(store.credentials.values.single, Credentials.none);
  });

  test('the old pages and browser go, and nothing else', () async {
    final support = Directory(p.join(data.path, 'files'))..createSync();
    final cache = Directory(p.join(data.path, 'cache'))..createSync();
    for (final path in ['cache/pages/a', 'cache/images/b', 'app_webview/Cookies', 'cache/c']) {
      File(p.join(data.path, path))
        ..createSync(recursive: true)
        ..writeAsStringSync('x');
    }
    await clearLeftovers(appDataDir: support.path, cacheDir: cache.path);
    expect(
      [for (final f in data.listSync(recursive: true).whereType<File>()) p.basename(f.path)],
      ['c'],
    );
    expect(support.existsSync(), isTrue);
  });

  test('storage that cannot be read is no reason not to start', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (_) async => throw PlatformException(code: 'locked'),
    );
    await bringOver(store: store, appDataDir: data.path);
    expect(store.sources, isEmpty);
  });
}
