# Ezy Fajrcall (Fajr Call)

Free Islamic Fajr wake-up app for Android (Flutter). At Fajr time it rings a full-screen
simulated incoming call, even on a locked or silent phone.

## How the wake-up call works

- The app keeps the next 14 days of Fajr calls armed with Android's alarm-clock API
  (`alarm` plugin + `USE_EXACT_ALARM`), so it rings on time with the screen off, the
  phone locked, the app closed, after a reboot, and in silent / Do-not-disturb mode.
- Each call rings for 60 s (`assets/audio/ring_*.mp3`). Not answered, cut, or the
  message not heard to 100% → it calls again 2 minutes later, up to 3 calls (3/4/5 in
  Settings).
- If the last call is missed too, the user's chosen buddies (2-3 friends who also have
  the app, linked by 6-letter code in Settings) get a high-priority alert with a Call
  button. Free: uses the Supabase free plan, see `supabase/README.md`.
- The main switch on the home screen turns everything off (no rings, no buddy alerts).
- Code: `lib/scheduler.dart` (alarms + retries), `lib/buddy_api.dart` /
  `lib/buddy_watch.dart` (buddy alerts), `lib/screens/` (UI).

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
