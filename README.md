# Follow Check

See who does not follow you back on Instagram, and who unfollowed you.

- No password and no login. It reads the ZIP file that Instagram gives you.
- Everything stays on the phone. The release app has no internet permission.

## Build the APK on your PC

Run these in this folder:

```
flutter create . --platforms=android --org com.sefedstudio --project-name follow_check
flutter test
flutter build apk --release
```

The first command adds the missing Android files. It does not change the code.

Your APK is here: `build/app/outputs/flutter-apk/app-release.apk`

## Or let GitHub build it

1. Push this folder to a GitHub repo.
2. Open the **Actions** tab and wait for "Build APK".
3. Open the run and download **follow-check-apk**.

## The files

| File | What it does |
|---|---|
| `lib/logic.dart` | Reads the ZIP and compares the lists |
| `lib/store.dart` | Saves data on the phone |
| `lib/home.dart` | The main screen |
| `lib/widgets.dart` | Colour blocks, dots, rows, help page |
| `lib/material.dart` | One place for the Material import |
| `test/` | Tests for the logic and the screen |

## Before the Play Store

- Choose the final app ID (now `com.sefedstudio.follow_check`). You can't change it after you publish.
- Sign the app with your own key. Now it uses the debug key, which is only for testing.
  Each GitHub build has a different debug key, so you must uninstall the old app before you install a new GitHub build. That deletes the saved data.
- Write a privacy policy.
