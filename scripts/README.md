# Project Automation

Local builds run on Windows through PowerShell 5.1. Set the version in
[release.json](../release.json) using the existing release tag format.
Each publication needs a unique tag. The script supplies the UTC build
automatically, including local builds without `-Publish`.

| Example tag | Generated build (UTC) | Clients eligible for this update |
| --- | --- | --- |
| `v0.0.5-dev.1` | `20250612090000` | Dev |
| `v0.0.5-beta.4` | `20250612093000` | Beta, Dev |
| `v0.0.5-dev.2` | `20250612100000` | Dev |
| `v0.0.5` | `20250612110000` | Stable, Dev |

The script writes `build/releases/v<VERSION>/release.json` once per run.
All targets compile the same `version` and numeric `build` via Flutter's
`--dart-define-from-file`. Clients select the highest eligible `build`
(`yyyyMMddHHmmss`) strictly newer than the installed one. GitHub publication
dates and version order do not affect that choice. Releases without build
metadata are skipped. Existing clients still use the version in the tag and
the original installer filenames. A beta such as `0.0.5-beta.4` lets users of
`0.0.5-beta.3` install the new comparison logic.

Keep the build machine's clock accurate and start releases at least one second
apart. Android's versionCode counts seconds since 2020-01-01 UTC (maximum
2100000000). The MSI version splits that number into 8, 8 and 16 bits, most
significant field first. Windows file versions append a zero to the MSI version.
Run `./scripts/test_release_metadata.ps1` to check the clock and installer order.

## Prerequisites

- Flutter, Rust with the selected target toolchains, Git for Windows and LLVM
  (`clang-cl` on `PATH`). Set `FFMPEG_BASH` if using a different MSYS2 Bash.
- Windows: Visual Studio C++ build tools with CMake and the selected architecture's
  toolchain/runtime, plus WiX 5.0.2 and `WixToolset.UI.wixext/5.0.2`.
- Android: Android SDK, a compatible JDK, `cargo-ndk` and the NDK version specified
  in [ffmpeg.json](build_ffmpeg/ffmpeg.json). The SDK is located through
  `ANDROID_HOME`, falling back to `%LOCALAPPDATA%/Android/Sdk`.

Toolchains and signing keys must be installed beforehand. Build dependencies such
as FFmpeg sources and Flutter artifacts are downloaded and cached as needed.

On Windows, install the pinned WiX CLI alongside the build tools without changing
your global WiX version. Run from the repository root:

```powershell
dotnet tool install wix --version 5.0.2 --tool-path ./build/tools/wix
& ./build/tools/wix/wix.exe extension add -g WixToolset.UI.wixext/5.0.2
```

The release build prefers this CLI over `wix` on `PATH` and checks both versions
before building.

## Build

### UI targets

Each app is built from a separate Dart entrypoint. Window dimensions adapt the
layout within the selected UI; they never choose a different UI target.

| Target | Development command |
| --- | --- |
| Windows desktop | `flutter run -d windows --target lib/main_desktop.dart` |
| Android mobile | `flutter run --flavor mobile --target lib/main_mobile.dart` |
| Android TV | `flutter run --flavor tv --target lib/main_tv.dart` |

VS Code debug tasks generate `build/debug/release.json` automatically. For a
timestamped manual debug run, run `./scripts/release_metadata.ps1 -DebugBuild`
and add `--dart-define-from-file=build/debug/release.json` to the Flutter command.
A direct Flutter run without that file uses the source version and build zero.

Select an Android TV device or emulator for TV. It installs beside mobile as `com.joie96.mashin.tv`
and shares the native engine and Media3 playback service with mobile. TV has
its own Music Assistant session and artwork provider; Android Auto remains
mobile-only. TV browsing and playback use the signed-in Music Assistant session.
The TV debug manifest also exposes a standard launcher for `flutter run`;
the release launcher is Leanback-only.
For a standalone TV test APK, use `flutter build apk --debug --flavor tv --target lib/main_tv.dart`.
Run Android host unit tests with `./android/gradlew.bat -p android -Ptarget=lib/main_mobile.dart :app:testMobileDebugUnitTest`.

Keep the entrypoint's transitive imports free of other UI targets; the
[UI target test](../test/ui_build_targets_test.dart) checks this. Future
target-specific assets must be scoped separately from shared Flutter assets.

### Release builds

Run from the repository root, selecting one or more platforms:

```powershell
./scripts/build_release.ps1 -Platforms windows-arm64
./scripts/build_release.ps1 -Platforms windows-x64,android-arm64
./scripts/build_release.ps1 -Platforms windows-x64,windows-arm64,android-arm64
./scripts/build_release.ps1 -Platforms android-tv-arm64
./scripts/build_release.ps1 -Platforms windows-x64,windows-arm64,android-arm64,android-tv-arm64 -Publish
```

Equivalent VS Code tasks: `Build Release: <platform>`, `Build Release: All Platforms`
and `Build Release & Publish: All Platforms`. Both all-platform tasks include TV.

Android signing uses `$HOME/.keys/mashin-release.jks`, alias `mashin`. Passwords
are prompted securely; an empty key password reuses the keystore password.
Credentials are passed only through the temporary build environment.

Outputs: `build/releases/v<VERSION>/<PLATFORM>/`, containing Windows MSI/portable
ZIP or Android APK, SHA-256 checksums and JSON metadata. Builds run sequentially
and stop on failure. Do not run builds concurrently in one checkout.

| Target | Package names |
| --- | --- |
| Windows Desktop | `Mashin-<VERSION>-desktop-windows-<ARCH>.msi`, `Mashin-<VERSION>-desktop-windows-<ARCH>-portable.zip` |
| Android Mobile | `Mashin-<VERSION>-mobile-android-arm64.apk` |
| Android TV | `Mashin-<VERSION>-tv-android-arm64.apk` |

Install the first release with these names manually when upgrading from a
version that searches for the old filenames. Later updates use the new names.

## Publish

`-Publish` requires all four targets (`windows-x64`, `windows-arm64`,
`android-arm64`, `android-tv-arm64`), GitHub CLI
authentication (`gh auth login`) and Git push access. Existing releases/drafts and
conflicting tags are rejected. Publication also checks that the build timestamp
is newer than all previously stamped builds, including drafts.
The script tags the source commit, builds, pushes
the tag and uploads packages, checksums and the generated `release.json` to
a draft before publishing. The asset label `Build <UTC timestamp>` allows
clients to read the build directly from the GitHub release list. Per-package
manifests stay local. Without `-Publish`, no tags or GitHub releases are created.

Uncommitted changes are allowed and included in the build. Local artifact metadata
records them as `isDirty`; the Git tag and commit-based release notes still refer
to the source commit and do not capture uncommitted changes.

Release notes list commit subjects with links to each commit and the full comparison.
The baseline is the most recently published release eligible for the new channel:

- Dev: any release, including prereleases.
- Beta: only beta releases.
- Stable: a stable release, skipping all prereleases.

Pure version-bump commits are omitted. If no eligible previous release exists,
the complete history is listed.
The previous release tag is fetched if missing locally and must be an ancestor
of the source commit.

## Scripts

- [build_release.ps1](build_release.ps1): builds and optionally publishes releases.
- [build_mashin_engine.ps1](build_mashin_engine/build_mashin_engine.ps1): builds or
  tests the native engine (`-Action Test`, optional `-TestFilter`; Windows targets only).
- [build_ffmpeg.ps1](build_ffmpeg/build_ffmpeg.ps1): builds FFmpeg and stages licenses/sources.
- [package_windows.ps1](package_windows/package_windows.ps1): validates and packages Windows bundles.
