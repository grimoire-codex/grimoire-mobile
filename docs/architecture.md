# Architecture

This app is a thin shell. Every screen, and the logic behind it, is `grimoire_app`, a package
in the [grimoire-desktop](https://github.com/grimoire-codex/grimoire-desktop) repository that
both apps are built on. That repository's README explains how it is laid out.

```
lib/
├── main.dart              # opens the app's storage and starts grimoire_app
├── phone.dart             # what a phone does its own way
└── earlier_version.dart   # brings over what version 0.1 kept
```

- **`phone.dart`** says which app this is (`AppHost`: tabs along the foot, no local folders)
  and replaces the few things a phone does differently: saving a file (the system's own save
  sheet, given a finished file), opening one in another app, choosing a photo, and the time
  zone.
- **`earlier_version.dart`** moves the sign-in and downloaded books of version 0.1, which had
  its own screens, into the shared package's storage. It can go once nobody has 0.1.

Anything else belongs in `grimoire_app`, where both apps get it. A screen there fits a phone
by asking `isCompact(context)`, and its `phone_tour_test.dart` opens every page at phone size.

## Which version of the shared package

`pubspec.yaml` names an exact commit of grimoire-desktop, so a build here never changes by
itself. To take newer screens, put the new commit in both `ref:` lines, run `flutter pub get`,
and commit `pubspec.lock` with it.

While working on both, `pubspec_overrides.yaml` (ignored by git) points at the checkout beside
this one. CI and releases don't have it, so they always use the named commit.

## Android

`applicationId` is `org.grimoirecodex.grimoire_mobile` and must stay so: it is how an update
finds the app it replaces. Plain `http://` is allowed because servers on a home network often
have nothing else.
