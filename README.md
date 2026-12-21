# FlowLy

Flutter music app with local playback, provider-based catalog discovery and optional FlowLy API integration. When `FLOWLY_API_BASE_URL` is configured, the app creates an anonymous device profile, synchronizes listening events and loads personalized recommendations. Registration is optional.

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

## Personalized recommendations

- First launch creates a stable anonymous profile; no email or password is required.
- Optional Firebase registration upgrades the same API guest profile, preserving its listening events. Existing account sign-ins authenticate against FlowLy API; sign-out rotates back to a fresh guest profile.
- Device ID is stored locally and the device secret / bearer token use encrypted platform storage.
- Playback, completion, skip, repeat, like, unlike and custom-playlist events are queued locally and batch-synced when the API is available.
- The existing Home "Для тебя" section consumes server-ranked candidates while preserving local ranking and cached candidates as an offline fallback.
- Per-track radio prefers the FlowLy API and falls back to Deezer Radio.
- The API receives metadata identifiers and listening signals only; audio is still resolved and played on Android.

Backend endpoints and setup are documented in the [FlowLy-API repository](https://github.com/FrezzDEV/FlowLy-API).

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
