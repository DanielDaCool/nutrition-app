<div align="center">
  <img src="assets/icon/full-icon.png" alt="Nutrition App icon: bowl and sprout" width="112" height="112">

  # Nutrition App

  Log food, weigh in regularly (every 2-3 days is enough), and get calorie and macro targets that adjust weekly
  based on how your weight is actually moving. Flutter app for Android and the web.

  [![CI](https://github.com/DanielDaCool/nutrition-app/actions/workflows/ci.yml/badge.svg)](https://github.com/DanielDaCool/nutrition-app/actions/workflows/ci.yml)
  [![Web](https://github.com/DanielDaCool/nutrition-app/actions/workflows/web.yml/badge.svg)](https://github.com/DanielDaCool/nutrition-app/actions/workflows/web.yml)
  [![Release](https://img.shields.io/github/v/release/DanielDaCool/nutrition-app?label=release)](https://github.com/DanielDaCool/nutrition-app/releases/latest)
</div>

A personal app for losing (or gaining) weight. On Android, steps and gym workouts come in
automatically from Health Connect (Hevy writes workouts there), or you can log a workout by hand.
The web build has no Health Connect, so it has no steps or workouts.

Everything is stored on the phone (or in the browser, for the web build). There is no account, no
server and no login. Settings → Export data saves a backup; Import data (or *Restore from a backup*
on first run) brings it back on a new phone. The app has a dark theme only ("Midnight Indigo":
periwinkle with a coral accent), regardless of the device setting.

**Try it:** [Android APK](https://github.com/DanielDaCool/nutrition-app/releases/latest/download/nutrition.apk) ·
[Web app (iPhone-friendly)](https://danieldacool.github.io/nutrition-app/) ·
[User manual](https://danieldacool.github.io/nutrition-app/manual/) ·
[Release notes](https://github.com/DanielDaCool/nutrition-app/releases)

Both downloads serve the latest release. On iPhone, open the web app in Safari and use
Share → Add to Home Screen. The installed version is shown at the bottom of Settings.

## Screenshots

<img src="docs/screenshots/dashboard-after.png" alt="Dashboard screen: setup checklist, 4 weeks / 12 weeks / All range switch, and average weekly intake against target" width="280">

<!-- TODO: add screenshots of the Today, Add food, Weight and Check-in screens, e.g. as docs/screenshots/today.png -->

The dashboard image above is a full-length capture from the dashboard redesign pull request
(`docs/screenshots/dashboard-after.png`).

## Features

- **Food logging:** search Open Food Facts and USDA FoodData Central, scan barcodes, create custom
  foods, quick-add a calorie number with optional macros, and save meals.
  `lib/features/food/`
- **Describe a meal in text, English or Hebrew:** type `2 ביצים וקפה עם חלב` or
  `200 g chicken breast` and it is parsed offline into foods and amounts.
  `lib/features/food/describe/`, `lib/features/food/screens/describe_food_screen.dart`
- **Weigh-ins and weight trend:** raw weigh-ins plus a smoothed trend line.
  `lib/features/weight/`, `lib/domain/trend.dart`
- **Adaptive calorie and macro targets:** a calorie engine that learns your real maintenance from
  logged intake and weight trend, with a weekly check-in and check-in history
  ([how it works](#how-the-calorie-recommendation-works)).
  `lib/features/targets/`, spec in [`docs/engine.md`](docs/engine.md)
- **Steps and workouts (Android):** Health Connect sync, manual exercise entry, step goal and walk
  reminder. `lib/features/activity/`
- **Recipes:** a bundled recipe catalog with search, filters and recommendations, and logging a
  serving. `lib/features/recipes/`
- **Dashboard:** charts over time, e.g. average weekly intake against target.
  `lib/features/dashboard/`
- **Backups and export:** JSON backup and restore, plus CSV export of the food log, weigh-ins or
  targets. `lib/features/settings/` (`data_export.dart`, `data_import.dart`, `csv_export.dart`)
- **Choose features:** optional parts of the app can be switched off in Settings.
  `lib/core/app_features.dart`, `lib/features/settings/choose_features_screen.dart`
- **Close the day:** an evening prompt to mark the day "fully logged", since only fully logged days
  feed the calorie engine. `lib/features/today/`

## Tech stack

| | |
|---|---|
| Framework | Flutter **3.47.5**, Dart SDK `^3.13.4` (see `pubspec.yaml`) |
| State management | `flutter_riverpod` 3 (plain providers, no codegen) |
| Local database | `drift` + `drift_flutter` on SQLite; on web via `sqlite3.wasm` |
| Health data | `health` (Health Connect, Android only) |
| Other | `mobile_scanner` (barcodes), `fl_chart` (charts), `http`, `intl`, `file_picker`, `share_plus`, `flutter_local_notifications`, `workmanager`, `url_launcher` |
| Data sources | [Open Food Facts](https://world.openfoodfacts.org) (ODbL; crowd-sourced, so values can be wrong), [USDA FoodData Central](https://fdc.nal.usda.gov) (CC0) |
| CI/CD | GitHub Actions: analysis, tests and APK build (`ci.yml`); web build and GitHub Pages deploy (`web.yml`) |

Targets: Android (minSdk 26) and web.

## Architecture

The code is split by feature, with a thin shared core.

```
lib/
  main.dart               app entry, opens the database
  app/                    MaterialApp, bottom navigation, shared providers
  core/                   day keys ('YYYY-MM-DD' strings, local time), feature gates, update check
  domain/                 types shared between features, weight trend math
  data/db/                Drift (SQLite) tables and generated code
  features/
    food/                 Open Food Facts + USDA clients, food log, add-food screens, meal text parser
    targets/              calorie engine, current targets, weekly check-in
    settings/             profile and goals, backups (export and import)
    activity/             Health Connect sync (steps, workouts), manual exercise, step goal, walk reminder
    weight/               weigh-ins, trend chart
    today/                Today screen
    dashboard/            charts over time
    recipes/              bundled recipe catalog, search/filters, recommendations
test/                     unit, provider and widget tests (in-memory database)
docs/                     plan, calorie engine spec, product research, and the user manual's source
```

- **State:** Riverpod providers. The database comes from `databaseProvider` and the clock from
  `clockProvider`, so tests can pin time.
- **Persistence:** Drift on SQLite, local to the device. Enum columns store `.index`; schema
  changes need a migration step, a matching backup-upgrade step and migration tests.
- **Pure logic** (math, parsing) lives in plain Dart files with no Flutter or database imports, so
  it is unit-testable.
- **One writer per table:** each feature owns the tables it writes. Conventions are in
  [`CLAUDE.md`](CLAUDE.md) and [`CONTRIBUTING.md`](CONTRIBUTING.md).

## Getting started

Requirements: Flutter **3.47.5** (Dart 3.13.4), and Android Studio or the Android SDK to build an APK.

```bash
flutter pub get
dart run build_runner build   # only after changing lib/data/db/tables.dart
flutter analyze
flutter run                   # with a phone connected (USB debugging on), or add -d chrome
```

Release build (the USDA key is optional; without it the app uses the shared demo key, which is
rate-limited):

```bash
flutter build apk --release --dart-define=USDA_API_KEY=your_key --dart-define=APP_VERSION=0.0.0+2
```

## Tests

```bash
flutter test
```

The suite covers the calorie engine, meal text parsing (English and Hebrew), the food API clients
(mocked HTTP, no real network), database migrations, backup import, and widget tests for the main
screens. It uses an in-memory database (`test/helpers/test_db.dart`). CI runs analyze and tests on
every push to `main` and every pull request.

## How the calorie recommendation works

1. **Start:** before there is enough data, maintenance = Mifflin-St Jeor BMR × your activity level.
2. **Learn:** once the last 28 days (ending yesterday) hold at least 7 fully logged days and 6
   weigh-ins spanning at least 14 days, the app measures maintenance:
   `average intake − (trend weight change × kcal per kg) ÷ days`. The kcal per kg comes from an
   estimated body-fat percentage, not a flat 7700. The first 14 days after a change of diet phase
   are left out, because early water and glycogen loss would read as fat loss. Each weekly
   measurement is smoothed against the previous ones with a Kalman filter, then blended with the
   formula as more logged days and weigh-ins come in.
3. **Target:** maintenance minus the deficit (losing) or plus the surplus (gaining) for your weekly
   rate, which you pick with a slider from 0.25 % of body weight a week up to a cap the app sets
   from your BMI and body fat. Losing: cap is 0.5–1.0 %, deficit capped at 25 % of maintenance or
   750 kcal, target never below your BMR (or 1500 kcal for men, 1200 kcal for women). Gaining: cap
   is 0.25–0.5 %, surplus capped at 25 % of maintenance or 500 kcal.
4. **Macros:** protein 1.6–2.2 g per kg, fat is the larger of 0.8 g per kg and 25 % of calories,
   and carbs fill the rest (at least 50 g).
5. **Stability:** maintenance moves at most 150 kcal per week, and the target only changes when you
   accept the weekly check-in.

Only days marked **"Day fully logged"** count, so a day where dinner was forgotten does not make it
look like you eat less than you do. Full spec: [`docs/engine.md`](docs/engine.md).

## Describing a meal in Hebrew

The "Type it" box on the add-food screen understands Hebrew as well as English, offline, and shows
the Hebrew food name and units back when you type Hebrew.

- **Understands:** foods and amounts (`200 גרם חזה עוף`, `חצי אבוקדו`, `כוס וחצי אורז`,
  `ביצים x2`), Hebrew number words and fractions, units (גרם, כף, כפית, כוס, פרוסה, יחידה, מנה and
  more, with abbreviations), separators (`ו`, `עם`, `פלוס`, commas, `+`), and it ignores meal names
  and nikud.
- **Typos:** a word one edit away from a known food is matched as a best guess and labelled as
  such; tap the food name to pick another.
- **Limits:** only built-in foods (and ones you saved) are matched; anything else shows as "Didn't
  catch" so you can search online by hand. `או` ("or") is not split, `של` is dropped, and
  Arabic-Indic digits are not read.

<details>
<summary>Contributors: adding Hebrew names for a new built-in food</summary>

In `lib/features/food/describe/hebrew_foods.dart`:

- `hebrewAliases[key]`: every spelling, singular and plural, without geresh (`קוטג`, `ציפס`).
- `hebrewNames[key]`: the one name shown on the card.
- `hebrewKnownWords`: real Hebrew words that are not foods, so they are never "corrected" into one.
- `hebrewModifierWords`: words that start with ו but are not "and" + a word (`ורוד`, `וופל`).
- `hebrewWeakWords`: words (`לבן`, `ביצי`) that never match confidently on their own.

Add a case to `test/features/food/hebrew_robust_test.dart`; `flutter test` checks that every
built-in food has a Hebrew name.

</details>

## CI and releases

- **`ci.yml`:** on every push to `main` and every pull request: checks that the generated database
  code is up to date, runs analyze and the tests, and builds the release APK as a downloadable
  artifact. On a version tag it also attaches the APK to that version's GitHub release.
- **`web.yml`:** builds the web app on every push and pull request. On a version tag it deploys it
  (together with the user manual) to GitHub Pages.

Merging to `main` does not change what users have; only a release does.

<details>
<summary>Releasing a new version, signing and secrets</summary>

1. In `pubspec.yaml`, raise `version:`, both the name and the build number after `+`
   (e.g. `0.0.0+2` → `0.1.0+3`). Android only installs an update with a higher build number.
2. Merge that to `main` and wait for CI to pass.
3. Tag the merge commit and push the tag. The tag may drop trailing zeros (`v0.1` is version
   `0.1.0`), but it must match `pubspec.yaml`, or CI stops the release:

   ```bash
   git tag v0.1 origin/main
   git push origin v0.1
   ```

   Or create the release on GitHub (Releases → Draft a new release, new tag on `main`) to write the
   notes yourself.

The tag's CI run builds the APK and attaches it to the release (creating it, with notes listing the
merged pull requests, if it does not exist) and marks it as the latest. The tag's Web run deploys
the web app.

**Signing.** New versions only install over the old one if every build is signed with the same key.
For local release signing, create `android/key.properties` (git-ignored) with `storeFile`,
`storePassword`, `keyAlias`, `keyPassword`. For CI, set these repository secrets (Settings →
Secrets and variables → Actions):

| Secret | Value |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | your release `.jks` file, base64-encoded |
| `ANDROID_KEYSTORE_PASSWORD` | keystore password |
| `ANDROID_KEY_ALIAS` | key alias |
| `ANDROID_KEY_PASSWORD` | key password |
| `USDA_API_KEY` | free key from [api.data.gov](https://api.data.gov/signup/), used by the APK and web builds (without it they fall back to the shared demo key, ~30 searches an hour). It is readable in the web app's JavaScript; rotate it if it is abused |

Without the signing secrets, CI signs with a throwaway debug key and you would have to uninstall
(losing your data) to install a newer build. Keep the `.jks` file and passwords backed up outside
the repo.

To try a pull request's build before release, open its run on the
[Actions tab](https://github.com/DanielDaCool/nutrition-app/actions) and download the
`nutrition-app-apk` artifact (needs a GitHub login).

</details>

## Contributors

- **Daniel Skvirski** ([@DanielDaCool](https://github.com/DanielDaCool)): author and maintainer.
  Product, calorie engine, food logging, Hebrew meal parsing, activity, weight and dashboard
  features, releases (the large majority of commits).
- **dori mochary**: contributed the web build and its GitHub Pages deployment (hiding and skipping
  Android-only features on web, a usable barcode scanner on web, persistent browser storage), the
  feature-gate scaffolding behind *Choose features*, and target recalculation when the profile
  changes (12 commits, 3-5 October 2026).

Contributions are welcome; see [CONTRIBUTING.md](CONTRIBUTING.md). Please open an issue before
starting anything large.

## Built with AI assistance (Claude)

This project was vibe-coded: almost all of the code was written by Claude (Anthropic), through
Claude Code, from my prompts. The repository includes the project guide it works from
([`CLAUDE.md`](CLAUDE.md)) and a worker-agent definition (`.claude/agents/flutter-worker.md`). In
that setup, scoped feature work is done by agents and the lead reviews and merges it. The
repository's CI (analysis and tests) runs on every change.

## License

No license file is present in the repository, so all rights are reserved by default.
<!-- TODO: add a LICENSE file if you want others to be able to reuse the code. -->
