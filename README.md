# Grimoire Mobile

> [!WARNING]
> **Early alpha.** Grimoire Mobile is in early development. Expect bugs, missing features and changes
> between versions that may mean signing in or setting it up again. Keep your
> server's backups turned on.
> Please report what breaks in this repository's Issues.

A phone-first Android and iOS app for a self-hosted [Grimoire](https://github.com/hunter-read/grimoire)
server: your TTRPG library, campaigns and characters, at the table or on the train.

There is no hosted service: the app always connects to a Grimoire you run yourself, or one
someone has given you a sign-in for.

## Install

**Android**

1. On your phone, download `Grimoire-<version>-android.apk` from the
   [Releases](https://github.com/grimoire-codex/grimoire-mobile/releases) page.
2. Open it. Android asks whether your browser may install apps: choose **Settings**, turn on
   **Allow from this source**, and go back.
3. Choose **Install**. If Play Protect says it doesn't know the app, choose **More details**,
   then **Install anyway**.

To update, install the newer version over the old one. Your sign-ins and downloads stay. To
check a download, compare it with `SHA256SUMS.txt` on the same page.

**iPhone and iPad**

Apple only allows apps from its App Store and TestFlight, and Grimoire isn't on either yet. With a Mac
and Xcode you can [build it](#development) onto your own device.

## What it does

Everything [Grimoire for desktop](https://github.com/grimoire-codex/grimoire-desktop) does
with a server, laid out for a phone:

- **Read** your books with a swipe or a tap, pinch to zoom, and jump by page, contents or
  bookmark. **Search** the text of every page.
- **Keep things offline.** Books, maps, tokens and audio you choose stay on the phone, and
  open from there by themselves when the server can't be reached.
- **Play.** Character sheets with live formulas and pickers, campaigns with their notes,
  maps, schedule and handouts, and a music player and soundboard.
- **Run the server.** Metadata, tags, duplicates, people, backups, add-ons and the rest of
  Settings, for those allowed to.
- **Several servers**, each with its own sign-in, switched from the More tab.

Folders of PDFs without a server are for the desktop app only. The map editor and the token
creator are on the web only for now.

Sign in with a password, the server's single sign-on (Authentik and the like), an API key or a
guest invite code. Single sign-on needs a server newer than Grimoire 1.12.1, connected at the
address you open it at in a browser; until then, a server with nothing else needs an API key.

## Development

Requires Flutter 3.50+ (Dart 3.14).

```bash
flutter pub get
flutter run                     # on a connected device or simulator
flutter analyze                 # lint (CI enforces this)
flutter test                    # CI enforces this
flutter build apk --release     # Android
flutter build ios               # iOS (needs Xcode and a signing team)
```

The screens live in the [grimoire-desktop](https://github.com/grimoire-codex/grimoire-desktop)
repository, in `packages/grimoire_app`. To change one, check that repository out beside this
one as `desktop-app` and copy `pubspec_overrides.yaml.example` to `pubspec_overrides.yaml`.

See [`docs/architecture.md`](docs/architecture.md) for how the app is put together,
[`docs/releasing.md`](docs/releasing.md) for how a release is made, and
[`docs/roadmap.md`](docs/roadmap.md) for what is planned next.

## License

GPL-3.0, the same as Grimoire. See [`LICENSE`](LICENSE).
