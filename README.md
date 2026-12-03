# Ezy Fajrcall (Fajr Call)

Free Islamic Fajr wake-up app for Android (Flutter). At Fajr time it rings a full-screen
simulated incoming call, even on a locked or silent phone.

## How builds work

Every push to `main` runs `.github/workflows/build_apk.yml` and uploads the APK as the
`FajrCall-APK` artifact.

- The `android/` folder is committed. **Do not run `flutter create .` in CI** and do not
  delete `android/`: it holds the release signing setup, the manifest
  (`showWhenLocked`, `turnScreenOn`, permissions) and the Ezy Fajrcall launcher icon.
- Edit the Android manifest at `android/app/src/main/AndroidManifest.xml`.
- Logo source files are in `assets/branding/` (not bundled into the app).

## Release signing

Every APK is signed with the same release key, so a new APK installs over the old one
and users keep their Fajr Streak and settings.

The key is **never** stored in this repo. The workflow reads it from these GitHub Actions
secrets (Settings → Secrets and variables → Actions):

| Secret | Value |
| --- | --- |
| `FAJR_KEYSTORE_BASE64` | the keystore file, base64-encoded |
| `FAJR_KEYSTORE_PASSWORD` | keystore password |
| `FAJR_KEY_ALIAS` | key alias (`fajrcall`) |
| `FAJR_KEY_PASSWORD` | key password |

If a secret is missing the build stops on purpose, so a debug-signed APK is never shipped.

Keep an offline backup of the keystore file and passwords. If the key is lost, no future
APK can update existing installs, and the Play Store listing cannot be updated either.
