# FlowLy

Flutter mobile UI prototype for the FlowLy music app. The current phase is intentionally UI-only: catalogue, playback, mixes, profile data and search results are demonstration content. No external music provider, backend, or remote API is connected.

## Requirements
- Flutter stable (Dart 3.3+)
- Android SDK (for local APK builds)

## Run locally
```bash
flutter pub get
flutter run
```

## Build APK locally
```bash
flutter build apk --release
mv build/app/outputs/flutter-apk/app-release.apk build/app/outputs/flutter-apk/FlowLy.apk
```
Artifact: `build/app/outputs/flutter-apk/FlowLy.apk`.

## Download APK

- **Latest stable build:** [Download FlowLy.apk](https://github.com/FrezzDEV/FlowLy-v2/releases/latest/download/FlowLy.apk)
- **Latest preview build:** [Download FlowLy.apk](https://github.com/FrezzDEV/FlowLy-v2/releases/download/preview/FlowLy.apk)

The feature-branch workflow publishes the APK as a direct release asset, so you do not need to download the ZIP-wrapped Actions artifact. Every build uses the GitHub Actions run number as Android's version code, allowing a newer APK to replace an installed older build.

## GitHub Actions
Workflow `.github/workflows/android-apk.yml` runs on pushes, pull requests and manual dispatch. It resolves dependencies, runs static analysis and widget tests, builds a release APK and uploads it as the `FlowLy-release-apk` artifact. Open the Actions run and download the artifact.

## Structure
```
lib/
  app.dart
  main.dart
  core/
    storage/
    theme/
    ui/
  features/
    home/
    search/
    library/
    player/
    settings/
  navigation/
test/widget_test.dart
.github/workflows/android-apk.yml
```

## UI notes
- Dark theme, responsive 3×3 quick-access grid, horizontally scrolling popular tracks and mixes, recent track list with context menus.
- Four working bottom tabs: Home, Search, Library, Profile.
- Playback, catalogue search and settings actions are deliberately placeholders until the UI is approved.


## Music source architecture

The Android player can resolve full-length YouTube audio locally through NewPipe Extractor after the FlowLy API returns a cached `yt_video_id`. The API base URL is injected at build time with the GitHub Actions repository variable `FLOWLY_API_BASE_URL`. If it is not configured, the app keeps the Deezer preview fallback. The API returns IDs and metadata only; audio URLs and audio bytes are resolved and consumed on the Android device.

NewPipe Extractor is distributed under GPL-3.0-or-later. See `THIRD_PARTY_NOTICES.md` before distributing builds.
