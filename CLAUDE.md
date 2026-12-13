# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

Tally (package `budget_app`) is an Android-first Flutter personal-finance app (GBP, local-only ledger, no backend). Web is supported for development only. Verified with Flutter 3.47.9 / Dart 3.13.7.

Flutter, JDK 17 and the Android SDK live under `~/development` and `~/Android/Sdk` (not necessarily on `PATH`; use `~/development/flutter/bin/flutter`). The emulator AVD is `tally_pixel`.

## Commands

```sh
flutter pub get
flutter run -d <android-device-id>      # list with `flutter devices`
flutter analyze                          # flutter_lints; android/ios/web/etc. excluded
flutter test                             # whole suite
flutter test test/widget_test.dart --plain-name "<test name>"   # single test
flutter build apk --release              # -> build/app/outputs/flutter-apk/app-release.apk
```

Ledger logic and UI flows are tested in `test/widget_test.dart` (sample data comes from `test/demo_fixture.dart`); native file storage is tested in `test/storage_native_test.dart`.

## Architecture

- `lib/main.dart` — `TallyApp` loads the `Ledger` (a `ChangeNotifier`) and rebuilds on changes; also reads Android wallpaper accent colours over the `tally/system-colours` method channel (Android only).
- `lib/data/ledger.dart` — the single source of truth: accounts, entries, budgets, privacy flag. Every mutation goes through `_serial()` (a promise-chain queue so writes never interleave) and then `_save()`, which writes the whole snapshot to storage and only *then* applies it in memory and notifies. Failed writes surface as `LedgerException` with a user-facing message; validate and throw that in mutations.
- `lib/data/ledger_snapshot.dart` — versioned JSON (de)serialisation shared by on-disk storage and the user-facing backup file (`tally-backup` format, 32 MiB restore limit). Changing the schema means bumping/handling `_version`.
- `lib/data/storage.dart` — `LedgerStorage` interface plus `LocalLedgerStorage`, which uses conditional import: `storage_native.dart` (file via `path_provider`) or `storage_web.dart` (`localStorage` guarded by Web Locks, with optimistic check against the last-read value so a stale second tab refuses to save). Tests inject their own `LedgerStorage`/clock into `Ledger`.
- `Category` (in `lib/data/models.dart`) is a class, not an enum: built-ins are static consts whose ids are the old enum names stored in ledger files (never rename or reorder them); custom categories live in `Ledger` and the snapshot's `categories` list (schema version 2; version 1 files still load). `fromJson` takes a `CategoryLookup`; use `ledger.categoriesFor(type)` for pickers.
- `lib/data/models.dart` — `Account`, `Entry` (expense/income/transfer, with per-item lines), `Budget`, pay-period logic. Money is stored as integer minor units; amounts are bounded by `maximumAmount`.
- `lib/ui/` — one file per tab/feature (`transactions`, `accounts`, `analysis`, `budgets`, `backup_panel`, forms) plus `design.dart` (theme and shared widgets) and `charts.dart` (custom-painted). `backup_picker_options*.dart` is another conditional-import pair for web file picking.

Pay periods are central: paycheck entries flagged "Start new pay period" define period boundaries used by Analysis and pay-period budgets; weekly/yearly budgets follow calendar schedules, and history before the first marked payday falls back to calendar months.

## Release notes

- Release builds are signed with the debug keystore and verify the certificate matches published APKs; never change the signing key without an upgrade/restore path (see README "Build and test").
- Android cloud backup/device transfer deliberately excludes the ledger; the manual JSON export is the backup mechanism.
- Version lives in `pubspec.yaml` (`version: x.y.z+build`); releases are committed as "Release Tally x.y.z".
