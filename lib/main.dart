import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:grimoire_app/app/app.dart';
import 'package:grimoire_app/app/app_host.dart';
import 'package:grimoire_app/campaigns/time_zone.dart';
import 'package:grimoire_app/sources/source_store.dart';
import 'package:grimoire_app/sources/sources_controller.dart';
import 'package:grimoire_app/widgets/open_file.dart';
import 'package:path_provider/path_provider.dart';

import 'earlier_version.dart';
import 'phone.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // A decoded phone-width page is roughly 8-15 MB: enough for the pages either
  // side of the open one, plus covers.
  PaintingBinding.instance.imageCache.maximumSizeBytes = 256 << 20;
  final appData = await getApplicationSupportDirectory();
  final store = DeviceSourceStore();
  await bringOver(store: store, appDataDir: appData.path);
  await clearLeftovers(appDataDir: appData.path, cacheDir: (await getTemporaryDirectory()).path);
  await store.forgetStrays().catchError((_) {}); // Tried again at the next start.
  await forgetPassingFiles(saves: true);
  final zone = await phoneTimeZone();
  runApp(
    ProviderScope(
      // Screens offer their own "Try again"; don't retry failed requests behind
      // the user's back (an expired sign-in would just fail again).
      retry: (_, _) => null,
      overrides: [
        appHostProvider.overrideWithValue(phoneHost()),
        appDataDirProvider.overrideWithValue(appData.path),
        sourceStoreProvider.overrideWithValue(store),
        localTimeZoneProvider.overrideWithValue(zone),
        ...phoneFiles,
      ],
      child: const GrimoireApp(),
    ),
  );
}
