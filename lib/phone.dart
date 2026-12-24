import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:grimoire_app/app/app_host.dart';
import 'package:grimoire_app/connect/single_sign_on.dart';
import 'package:grimoire_app/widgets/open_file.dart';
import 'package:grimoire_app/widgets/pick_image.dart';
import 'package:grimoire_app/widgets/save_file.dart';
import 'package:grimoire_client/grimoire_client.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;

/// Given by the release build (`--dart-define`).
const _version = String.fromEnvironment('GRIMOIRE_VERSION', defaultValue: 'dev');

/// The phone app: tabs along the foot, and servers only.
AppHost phoneHost() => AppHost(
  userAgent: 'GrimoireMobile/$_version (${Platform.isIOS ? 'iOS' : 'Android'})',
  device: 'phone',
  phone: true,
);

/// What a phone does its own way: there is no "save as" window to write to and
/// no opening a path in another app.
final phoneFiles = [
  saveBytesProvider.overrideWithValue(saveBytesOnPhone),
  saveStreamProvider.overrideWithValue(saveStreamOnPhone),
  openFileProvider.overrideWithValue(openFileOnPhone),
  imagePickerProvider.overrideWithValue(pickPhoto),
  signInBrowserProvider.overrideWithValue(signInOnPhone),
];

/// Signs in through the system's sign-in window, which closes itself when the
/// server sends it to `grimoire://oauth`. Null when it is closed first.
Future<Uri?> signInOnPhone(SingleSignOn signIn) async {
  final page = signIn.page(Uri.parse('grimoire://oauth'));
  final answer = FlutterWebAuth2.authenticate(url: '$page', callbackUrlScheme: 'grimoire')
      .then<Uri?>(Uri.parse)
      .onError<PlatformException>((e, _) {
        if (e.code == 'CANCELED') return null;
        throw const GrimoireException("Couldn't open the browser to sign in.");
      });
  return Future.any([answer, signIn.cancelled.then((_) => null)]);
}

/// The phone's IANA time zone, or null when it won't say.
Future<String?> phoneTimeZone() async {
  try {
    return (await FlutterTimezone.getLocalTimezone()).identifier;
  } on PlatformException {
    return null;
  }
}

Future<void> _forget(File file) async {
  try {
    await file.parent.delete(recursive: true);
  } on FileSystemException {
    // Goes with the rest when the app next starts.
  }
}

/// Asks where to put a copy of [file]; null when cancelled.
Future<String?> _saveCopy(File file) => FlutterFileDialog.saveFile(
  params: SaveFileDialogParams(sourceFilePath: file.path, fileName: p.basename(file.path)),
);

Future<String?> saveBytesOnPhone(String suggestedName, Uint8List bytes) async {
  final file = await passingFile(suggestedName, saving: true);
  try {
    await file.writeAsBytes(bytes);
    return await _saveCopy(file);
  } finally {
    await _forget(file);
  }
}

/// Downloads first and asks where to put it after: a phone can't be handed a
/// file that is still arriving.
Future<String?> saveStreamOnPhone(
  String suggestedName,
  Future<StreamedDownload> Function() open,
) async {
  final file = await passingFile(suggestedName, saving: true);
  try {
    final download = await open();
    await writeStream(file, download.bytes);
    return await _saveCopy(file);
  } finally {
    await _forget(file);
  }
}

/// Opens a file in the app the person has for it. False when none does.
Future<bool> openFileOnPhone(String name, Uint8List bytes) async {
  if (!canOpenFile(name)) return false;
  final file = await passingFile(name);
  await file.writeAsBytes(bytes); // Kept: the other app reads it from here.
  return (await OpenFilex.open(file.path)).type == ResultType.done;
}

/// Asks for a picture from the photo library; null when cancelled. Giving a
/// largest size also turns a phone's HEIC photos into JPEGs, which Grimoire
/// can read.
Future<Upload?> pickPhoto() async {
  final photo = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    maxWidth: 2400,
    maxHeight: 2400,
  );
  if (photo == null) return null;
  return photoUpload(photo.name, await photo.readAsBytes());
}

/// A photo as Grimoire takes it, its kind read from its first bytes: a phone's
/// photo library doesn't always name a file for what it is.
Upload photoUpload(String name, Uint8List bytes) {
  bool starts(List<int> with_, [int at = 0]) =>
      bytes.length >= at + with_.length &&
      [for (var i = 0; i < with_.length; i++) bytes[at + i] == with_[i]].every((same) => same);
  final (type, ext) = switch (bytes) {
    _ when starts([0xFF, 0xD8, 0xFF]) => ('image/jpeg', 'jpg'),
    _ when starts([0x47, 0x49, 0x46]) => ('image/gif', 'gif'),
    _ when starts([0x52, 0x49, 0x46, 0x46]) && starts([0x57, 0x45, 0x42, 0x50], 8) => (
      'image/webp',
      'webp',
    ),
    _ => ('image/png', 'png'),
  };
  return Upload(bytes, filename: '${p.basenameWithoutExtension(name)}.$ext', contentType: type);
}
