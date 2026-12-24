# Releasing

Push a version tag, and `.github/workflows/release.yml` tests the app, builds a signed APK and
publishes it as a GitHub pre-release with its checksum:

```bash
git tag v0.2.0
git push origin v0.2.0
```

The version comes from the tag, so nothing in `pubspec.yaml` needs changing. A tag that isn't
`v` and three numbers is refused, and so is a release without the signing key.

## The signing key

Android installs an update only when it is signed with the same key as the version before it.
So one key signs every release, for good. **Lose it and everyone has to uninstall the app,
losing their downloads, to get a newer one.** Keep a copy somewhere safe, with its password.

Make it once (`keytool` comes with Java and Android Studio):

```bash
keytool -genkeypair -v -keystore grimoire-release.jks -alias grimoire \
  -keyalg RSA -keysize 4096 -validity 20000
```

Then add these repository secrets (Settings → Secrets and variables → Actions):

| Secret | What it is |
|---|---|
| `ANDROID_KEYSTORE` | The file, as base64: `base64 -i grimoire-release.jks \| pbcopy` |
| `ANDROID_KEYSTORE_PASSWORD` | The password you gave it |

The key is only used by the job that signs, which runs none of the app's own code. Anyone who
can push a `v*` tag can start a release, so limit who can with a tag ruleset (Settings → Rules
→ Rulesets).

Never commit the key. `*.jks` and `key.properties` are ignored by git.

## Building one by hand

Without the key, `flutter build apk --release` signs with your machine's debug key. That is
fine for your own phone, but such a build can't update a published one, or be updated by it.
To sign with the real key, write `android/key.properties`:

```properties
storeFile=/path/to/grimoire-release.jks
storePassword=...
keyAlias=grimoire
keyPassword=...
```
