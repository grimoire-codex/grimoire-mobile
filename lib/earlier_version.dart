import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:grimoire_app/offline/offline_items.dart';
import 'package:grimoire_app/sources/source.dart';
import 'package:grimoire_app/sources/source_store.dart';
import 'package:grimoire_app/sources/sources_controller.dart';
import 'package:grimoire_client/grimoire_client.dart';
import 'package:path/path.dart' as p;

const _sessionKey = 'grimoire.session';

typedef _Json = Map<String, Object?>;

/// Brings over what version 0.1 of this app kept: the server it was signed in
/// to, and the books downloaded from it. It does nothing once they are moved.
///
/// Each step can be done again, and the old records go last, so a phone that
/// dies half way carries on at the next start.
Future<void> bringOver({
  required SourceStore store,
  required String appDataDir,
  FlutterSecureStorage secure = const FlutterSecureStorage(),
}) async {
  try {
    final record = await secure.read(key: _sessionKey);
    final session = _map(_decode(record));
    final folder = Directory(p.join(appDataDir, 'downloads'));
    final manifest = File(p.join(folder.path, 'manifest.json'));
    final books = [
      if (await manifest.exists())
        for (final b
            in (_map(_decode(await manifest.readAsString()))?['books'] as List?) ?? const [])
          if (_map(b) case final book? when book['status'] == 'done') book,
    ];
    if (record == null && books.isEmpty) return;

    final sources = await _servers(store, session, books);
    await _moveBooks(books, sources, folder, appDataDir);
    if (record != null) await secure.delete(key: _sessionKey);
    if (await folder.exists()) await folder.delete(recursive: true);
  } on PlatformException {
    // Secure storage that can't be read: signing in again makes a new record.
  } on FileSystemException {
    // Tried again at the next start.
  } on Object {
    // Records that make no sense are left as they are: the app must still open.
  }
}

/// Deletes what version 0.1 left that this one has no use for: the pages it
/// kept, and what its built-in browser remembered of the server.
Future<void> clearLeftovers({required String appDataDir, required String cacheDir}) async {
  final home = p.dirname(appDataDir);
  for (final path in [
    p.join(cacheDir, 'pages'),
    p.join(cacheDir, 'images'),
    p.join(cacheDir, 'WebView'), // Android
    p.join(cacheDir, 'WebKit'), // iPhone and iPad
    p.join(home, 'app_webview'), // Android
    p.join(home, 'WebKit'), // iPhone and iPad
    p.join(home, 'Cookies'),
    p.join(home, 'HTTPStorages'),
  ]) {
    try {
      await Directory(path).delete(recursive: true);
    } on FileSystemException {
      // Not there.
    }
  }
}

/// The sign-in in an old record, or none where it makes no sense.
Credentials _credentials(_Json session) {
  try {
    return Credentials.fromJson(session);
  } on TypeError {
    return Credentials.none;
  }
}

/// A library for the server signed in to, and for any other that books came
/// from (signed out). Returns them by address.
Future<Map<String, Source>> _servers(SourceStore store, _Json? session, List<_Json> books) async {
  final saved = await store.load();
  final list = [...saved.sources];
  final sources = <String, Source>{};
  final signedIn = session?['base_url'];
  final wanted = {if (signedIn is String) signedIn, for (final b in books) '${b['server_url']}'};
  for (final address in wanted) {
    final url = Uri.tryParse(address);
    if (url == null || url.host.isEmpty) continue;
    final had = list.where((s) => s.baseUrl == url).firstOrNull;
    if (had != null) {
      sources[address] = had;
      continue;
    }
    final mine = address == signedIn;
    final name = _map(session?['user'])?['username'];
    final source = Source(
      id: SourcesController.newId(),
      name: url.host,
      kind: SourceKind.remote,
      baseUrl: url,
      credentials: mine ? _credentials(session!) : Credentials.none,
      username: mine && name is String ? name : null,
    );
    if (mine) await store.saveCredentials(source);
    list.add(source);
    sources[address] = source;
  }
  await store.saveList(list, saved.activeId ?? sources[signedIn]?.id);
  return sources;
}

Future<void> _moveBooks(
  List<_Json> books,
  Map<String, Source> sources,
  Directory folder,
  String appDataDir,
) async {
  final manifest = File(offlineManifest(appDataDir));
  final kept = <String, _Json>{
    if (await manifest.exists())
      for (final i in (_map(_decode(await manifest.readAsString()))?['items'] as List?) ?? const [])
        if (OfflineItem.fromJson(i) case final item?) item.key: item.toJson(),
  };
  for (final entry in books) {
    final book = _map(entry['book']);
    final source = sources['${entry['server_url']}'];
    final id = book?['id'];
    if (book == null || source == null || id is! String) continue;
    final from = Directory(p.join(folder.path, p.basename(id)));
    final to = await Directory(offlineItemDir(appDataDir, source.id, 'book', id))
        .create(recursive: true);
    final filename = '${book['filename'] ?? ''}';
    final file = File(p.join(to.path, offlineFileName(filename, book['content_token'])));
    await _move(File(p.join(from.path, 'cover.webp')), File(p.join(to.path, 'cover')));
    await _move(File(p.join(from.path, 'book.pdf')), file);
    if (!await file.exists()) continue;
    final item = OfflineItem.fromJson({
      'source_id': source.id,
      'type': 'book',
      'id': id,
      'title': book['title'],
      'filename': filename,
      'detail': book,
      'toc': entry['toc'],
      'size': await file.length(),
    });
    if (item != null) kept[item.key] = item.toJson();
  }
  if (kept.isEmpty) return;
  await manifest.parent.create(recursive: true);
  await manifest.writeAsString(
    jsonEncode({
      'version': 1,
      'items': [...kept.values],
    }),
    flush: true,
  );
}

Future<void> _move(File from, File to) async {
  if (await from.exists()) await from.rename(to.path);
}

Object? _decode(String? raw) {
  if (raw == null) return null;
  try {
    return jsonDecode(raw);
  } on FormatException {
    return null;
  }
}

_Json? _map(Object? value) => value is Map ? value.cast<String, Object?>() : null;
