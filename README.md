# Tally

Tally is an Android-first Flutter app for tracking personal finances in pounds sterling. It keeps a local ledger of accounts, transactions, and spending goals. A new installation starts with an empty ledger.

## Screenshots

<p>
  <img src="docs/screenshots/transactions.png" width="240" alt="Transactions tab showing monthly cash flow and recent activity">
  <img src="docs/screenshots/accounts.png" width="240" alt="Accounts tab showing the combined balance and individual accounts">
  <img src="docs/screenshots/analysis.png" width="240" alt="Analysis tab showing monthly budget usage and a spending breakdown">
</p>

Screenshots captured on Android with sample data.

## Install on Android

1. Download the APK from the [latest Tally release](https://github.com/Kesara-Technologies/tally/releases/latest).
2. Copy the APK to your phone if you downloaded it elsewhere, then open it and follow Android's installation prompts.
3. Open **Tally**. In **Accounts**, use **+** to create your first account and enter its opening balance.

The APK supports Android 7.0 (API 24) and later on ARM64, 32-bit ARM, and x86-64 devices. It is a release build signed with a development key for direct installation.

## Use Tally

- **Transactions** lets you add expenses, income, and transfers, or search and filter your history. For expenses, enter each item's unit price, quantity, and category. Tally adds up the items to calculate the expense total. Turn on **Start new pay period** when adding or editing a paycheck to start a period on its recorded date. Use **Include in net cash flow** to control whether income counts toward the cash-flow total and chart.
- **Accounts** shows balances, monthly activity, and account history. Open **Manage** and drag the handles to reorder accounts. Active accounts appear above archived ones. Use **Adjust account balance** to record a correction with a reason.
- **Categories** can be extended: choose **New category** at the bottom of any category picker, or open **Analysis → Categories** to rename, archive or delete your own.
- **Analysis** shows a date range and spending breakdown for each pay period. Use the arrows to move between periods. Pay-period spending limits reset on each marked payday. Weekly and yearly goals follow their calendar schedules. Earlier history uses calendar-month ranges up to the first marked payday. Scroll to **Backup & restore** to export or restore the ledger.

On Android 12 and later, Tally follows the system's wallpaper-based colours. Tally's mint palette is the fallback.

## Back up your data

Tally stores financial data on your device. Tap **Analysis → Backup & restore → Export backup** to save a JSON copy of your accounts, transactions, item details, budgets, and balance visibility setting. Keep the file somewhere you can access independently of the app. The JSON contains your financial records in readable form.

To move to a new device or recover a ledger, select **Restore backup** and choose the JSON file. Tally validates the file and shows a confirmation before replacing the current ledger.

Use the manual JSON export for Android backups. Tally excludes the private ledger from Android cloud backup and device transfer. Restore accepts JSON files up to 32 MiB. If the local ledger cannot open, **Restore backup** is also available on the startup error screen.

## AI disclosure

OpenAI Codex assisted with writing Tally's app code, tests, and documentation. The app calculates balances, budget progress, and spending insights on your device using your ledger.

## Build and test

The Android build has been verified with Flutter 3.47.9 and Dart 3.13.7. Set up the Android SDK and either start an Android emulator or connect a phone with USB debugging enabled.

```sh
flutter pub get
flutter devices
flutter run -d <android-device-id>
```

Run static analysis and the test suite from the project root.

```sh
flutter analyze
flutter test
```

Build the signed release APK with the project's current development signing configuration.

```sh
flutter build apk --release
```

The build writes the APK to `build/app/outputs/flutter-apk/app-release.apk`. Release builds verify that the signing certificate matches the published APKs. Keep a protected backup of `~/.android/debug.keystore` outside this repository. A different key cannot sign an update for existing installs.

Tally 0.3.3 is signed with a new key because the original was lost. Phones with 0.3.2 or earlier cannot update in place: export a backup in **Analysis → Backup & restore**, uninstall Tally, install 0.3.3, then restore the backup.

Before changing the signing key, test upgrades from the published APK at every supported Android version. If a signing change cannot update an existing install, provide an explicit export, reinstall, and restore path before publishing.

For browser development, use localhost or HTTPS with a browser that supports Web Locks. If two tabs are open, a stale tab asks you to reload before it can save.

## Source layout

- [`lib/data/`](lib/data/) contains the ledger, financial models, backup format, and storage.
- [`lib/ui/`](lib/ui/) contains the tabs, transaction and account forms, and charts.
- [`test/widget_test.dart`](test/widget_test.dart) covers the ledger and the main app flows.
- [`assets/fonts/Lato-LICENSE.txt`](assets/fonts/Lato-LICENSE.txt) contains the licence for the bundled Lato fonts.
