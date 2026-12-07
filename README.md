# Kaashu

<div align="center">
  <img alt="Kaashu icon" src="promotional/icons/icon.jpeg" width="150px">
</div>

**Kaashu** is a private, local-first money manager for Android and web. Track
expenses, plan budgets, set goals, and manage multiple accounts and currencies
— all on your own device. No accounts, no cloud, no paywalls.

It is a fork of the [Cashew](https://github.com/jameskokoska/Cashew) expense
tracker, rebuilt with a focus on privacy and UPI-centric features for Indian
users. Built with **Flutter** and [Drift](https://drift.simonbinder.dev/)
(SQLite).

## Why Kaashu?

* **Private by default** — everything is stored locally in SQLite on your
  device. There is no sign-up, no cloud sync, and no analytics.
* **UPI-first** — share a payment screenshot from PhonePe, Google Pay, Paytm,
  BHIM or any other UPI app and Kaashu fills in the amount, merchant, UPI ID,
  date and transaction type for you. OCR runs fully on-device in about 1–2
  seconds per screenshot.
* **Free and open source** — licensed under GPL-3.0, with no paywalls or
  feature locks.

## Features

### Transactions

* Track expenses, income, upcoming payments, subscriptions, repeating
  transactions, debts (borrowed) and credits (lent).
* Custom categories with custom icons and default types (expense / income).
* Auto-assign recurring merchants to categories and custom titles.
* Full-text search and filters by date, category, amount, or custom tags.
* Batch operations: long-press to select, swipe to edit or delete multiple
  entries at once.

### Budgets & Goals

* Flexible budgets with custom time periods — monthly, weekly, daily, or
  custom periods.
* Opt-in transactions per budget and per-category spending limits.
* Review past budget history to identify spending trends.
* Spending and saving goals with progress tracking.

### UPI Screenshot Extraction

* Scan UPI payment screenshots from PhonePe, Google Pay, Paytm, BHIM, and
  other UPI apps.
* Share screenshots directly to Kaashu from a UPI app to start the scan
  automatically.
* Pre-fills the transaction form with the detected amount, merchant, UPI ID,
  date, and transaction type.
* Fully on-device OCR using **PP-OCR v5 with ONNX Runtime**.
* Low-confidence results are flagged for review before saving.

### Multiple Currencies & Accounts

* Manage multiple accounts and currencies.
* Automatically convert between currencies using up-to-date exchange rates.
* Switch between accounts and currencies seamlessly.
* Option to hide currency labels when all accounts use the same currency.

### Privacy & Security

* **100% local storage** using SQLite via Drift.
* No accounts, cloud storage, Firebase, or external data collection.
* Optional biometric lock.
* Full database backup and restore using `.sql` / `.sqlite` files.
* CSV export for external use.

### Design & Automation

* Material You interface with custom accent colors and light/dark mode.
* Customizable home screen.
* Spending graphs and statistics.
* Notifications and reminders for budgets, goals, transactions, and upcoming
  payments.
* CSV and Google Sheets import.
* App links and home screen widgets.

## Install

### Android

Download the latest APK from the
[Releases](https://github.com/A0D1I2L3/Kaashu/releases) page and install it
(you may need to allow installs from unknown sources).

### Web

The web build is still in development and is not hosted anywhere yet. See
below to build it locally.

## Development

### Requirements

* [Flutter](https://docs.flutter.dev/get-started/install) 3.38 or newer
* Android SDK (API 24+)
* An Android device or emulator

### Run

```bash
cd budget
flutter pub get
flutter run
```

### Build

```bash
cd budget

# Debug APK
flutter build apk --debug

# Release APK
flutter build apk --release

# Release app bundle
flutter build appbundle --release
```

Release builds are signed with your own keystore: `budget/android/build.gradle`
reads `budget/android/key.properties` if present, with `keyAlias`,
`keyPassword`, `storeFile`, and `storePassword`. Without it, Gradle falls back
to debug signing.

### Platform support

| Platform | Status      |
| -------- | ----------- |
| Android  | Supported   |
| Web      | Development |
| iOS      | Removed     |

### Project structure

* `budget/` — Flutter application.
* `budget/lib/database/` — Drift schema, tables, and migrations.
* `budget/lib/pages/` — UI screens.
* `budget/lib/struct/` — core logic, including the UPI OCR pipeline
  (`upiOcr.dart`, `upiParser.dart`, `upiScreenshotScanner.dart`).
* `budget/packages/` — bundled, modified forks of discontinued packages.
* `promotional/` — marketing and store assets.

### Database migrations

1. Make schema or table changes.
2. Bump `schemaVersionGlobal` in `lib/database/tables.dart`.
3. From `budget/`, generate the code:

   ```bash
   dart run build_runner build
   ```

4. Export the new schema:

   ```bash
   dart run drift_dev schema dump lib/database/tables.dart drift_schemas/drift_schema_v[schemaVersion].json
   ```

5. Generate migration steps:

   ```bash
   dart run drift_dev schema steps drift_schemas/ lib/database/schema_versions.dart
   ```

6. Add the migration strategy for the new version in `stepByStep(...)` in
   `tables.dart`.

See the [Drift migration documentation](https://drift.simonbinder.eu/docs/advanced-features/migrations/#exporting-the-schema).

### Bundled packages

This repository includes modified versions of discontinued packages:

* [implicitly_animated_reorderable_list](https://pub.dev/packages/implicitly_animated_reorderable_list)
* [sliding_sheet](https://pub.dev/packages/sliding_sheet)
* [mobile_ocr](https://github.com/ente/mobile_ocr) (fork with OCR performance
  fixes, see `budget/packages/mobile_ocr-modified/README.md`)

### Code conventions

* **Platform detection:** use `getPlatform()` from `lib/functions.dart`.
  `Platform` is not available on web.
* **Navigation:** use `pushRoute(context, page)` from `lib/functions.dart`.
* **Naming:** "Wallets" are called "Accounts" in the UI, while the internal
  name `Wallet` is retained. Similarly, "Objectives" are called "Goals" in the
  UI while the internal name `Objectives` is retained.

### Wireless Android development

```bash
adb tcpip 5555
adb connect <IP>
```

Find the device IP under `About Phone` → `Status Information` → `IP Address`.

### Publishing a release

1. Bump the version in `budget/pubspec.yaml` (`version: <name>+<build>`).
2. Build the release APK:

   ```bash
   cd budget
   flutter build apk --release
   ```

3. Commit, tag, and push:

   ```bash
   git tag v<version>
   git push origin main
   git push origin v<version>
   ```

4. Create the GitHub release with the APK attached:

   ```bash
   gh release create v<version> \
     budget/build/app/outputs/flutter-apk/app-release.apk \
     --title v<version> --notes "<release notes>"
   ```

## Translations

App strings are maintained in `lib/struct/languageMap.dart`.

Translation utilities are available through the project's scripts. Windows
helpers are located in `scripts/`, including `update_translations.bat`.

## License

GNU GPL v3.0.

Kaashu is a fork of [Cashew](https://github.com/jameskokoska/Cashew) by James
Kokoska.
