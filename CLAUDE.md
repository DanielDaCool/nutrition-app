# Nutrition App — project guide

Android app and web app (single user per device, no login, no server) for
food logging, daily weigh-ins, adaptive calorie/macro targets, and steps +
workouts from Health Connect. Friends each run their own copy with their own
local data; nothing is shared between devices except by export/import.
Plan of record: `docs/plan.md`. Calorie engine spec: `docs/engine.md`.

## Stack (pinned)
- Flutter 3.47.5 / Dart 3.13.4. Android (minSdk 26) and web; Android-only
  features (Health Connect, notifications) are gated by `AppFeature.androidOnly`.
- State: flutter_riverpod 3.x, plain providers (no codegen).
- DB: Drift 2.35 on SQLite (`lib/data/db/`), generated code is committed. On
  web it runs via `sqlite3.wasm`/`drift_worker.js` (vendored in `web/`),
  storing the database in the browser.
- Health: `health` 13.x (Health Connect, Android only). Barcode: `mobile_scanner`.
  Charts: `fl_chart`. File picking (backup restore, incl. on web): `file_picker`.
- Training: `flutter_web_auth_2` (Strava OAuth sign-in) and `flutter_secure_storage` (Strava Client ID/secret/tokens). Those secrets live only in `flutter_secure_storage`, never in the DB or backups.
- Don't add or upgrade packages without the lead's approval.

## Commands
```
flutter pub get
dart run build_runner build      # after changing lib/data/db/tables.dart
flutter analyze                  # must be clean
flutter test                     # must pass
flutter build apk --release      # CI only (Android SDK isn't available in the cloud sandbox)
```
CI (`.github/workflows/ci.yml`, `.github/workflows/web.yml`) runs the codegen
check, analyze and test on every push/PR to `main`, and builds the Android APK
there too — but neither workflow releases anything from a plain push. Only a
`v*` tag (matching pubspec's `version:`, checked by
`.github/scripts/app-version.sh`) attaches `nutrition.apk` to that tag's
GitHub release and deploys the web build to GitHub Pages. To ship: bump
`version:` in `pubspec.yaml` (name and build number), merge, then push a
matching `vX.Y` tag on that commit. Don't do this unless asked.

## Conventions
- Days are `dayKey` strings `YYYY-MM-DD` in local time (`lib/core/day_key.dart`). Never store a day as DateTime.
- Units: kg, grams, kcal. Food nutrition is per 100 g. Name variables with units (`weightKg`, `kcalPer100g`).
- Enum columns store `.index`; only append to enums in `lib/domain/models.dart`.
- Features talk through the contract types in `lib/domain/models.dart` and the providers/widgets named below. Any feature may read any table; each table has one writer (below).
- Get the DB via `ref.watch(databaseProvider)`; "now" via `ref.read(clockProvider)()` so tests can pin time.
- Tests: in-memory DB via `test/helpers/test_db.dart`. HTTP via `package:http/testing.dart` `MockClient`. No real network in tests.
- Pure logic (math, parsing) lives in plain Dart files with no Flutter/DB imports, so it's unit-testable.
- UI: Material 3, English. Keep screens simple; show loading and error states from `AsyncValue`.
- KeyValues keys are prefixed by owner: `describe.` (food agent), `hc.` (Health Connect agent), `training.` (training agent), `app.` (lead, app-shell state like the install hint and update-check timestamps — see Ownership below).
- `lib/features/settings/data_import.dart` is the one file that writes every table, by design: restoring a backup replaces everything on the device, so it has to bypass the per-feature table owners below. No other file should write a table it doesn't own.
- Schema changes. A change to `lib/data/db/tables.dart` needs all three:
  1. A migration step in `AppDatabase.migration` (`lib/data/db/database.dart`), bumping `schemaVersion`.
  2. A matching step in `_upgrade` (`lib/features/settings/data_import.dart`) applying the same transform to an older backup file — a restore never runs through the migrator, so a backup made before the change has to be upgraded by hand on the way in.
  3. A test upgrading from every earlier schema version (`test/data/migration_test.dart` for the on-device file, `test/features/settings/data_import_test.dart` for a backup). `test/data/migration_test.dart` also pins the current `schemaVersion` with a comment pointing back at these three steps — bump that test alongside the version.

## Ownership (parallel work)
| Area | Owner | Files | Writes tables |
|---|---|---|---|
| Shared core | lead | `pubspec.yaml`, `lib/main.dart`, `lib/app/**`, `lib/core/**`, `lib/domain/**`, `lib/data/**`, `android/**`, `.github/**`, `test/helpers/**` | KeyValues (keys prefixed `app.`) |
| A. Calorie engine, check-in, settings | engine agent | `lib/features/targets/**`, `lib/features/settings/**`, `test/features/targets/**`, `test/features/settings/**` | Profiles, TargetHistory |
| B. Food logging | food agent | `lib/features/food/**`, `test/features/food/**` | Foods, FoodLogEntries, SavedMeals, SavedMealItems, DayStatuses, KeyValues (keys prefixed `describe.`) |
| C. Health Connect | health agent | `lib/features/activity/**`, `test/features/activity/**` | DailySteps, Workouts, KeyValues (keys prefixed `hc.`) |
| D. Weight, Today, Dashboard | charts agent | `lib/features/weight/**`, `lib/features/today/**`, `lib/features/dashboard/**`, `test/features/{weight,today,dashboard}/**` | WeighIns |
| F. Training | training agent | `lib/features/training/**`, `test/features/training/**` | TrainingActivities, LiftSets, TrainingOverrides, KeyValues (keys prefixed `training.`) |

Note on D: Weight, Today and Dashboard content is composed into the Progress tab by `lib/features/dashboard/progress_screen.dart`. The app's display name is "Health" (repo and APK stay `nutrition`). The bottom bar is Today · Training · Progress · Settings; the Training tab is Android-only. The DB `schemaVersion` is now 4.

Contract names (keep them; replace stub bodies):
- A: `currentTargetsProvider`, `checkInDueProvider`, `CheckInScreen`, `SettingsScreen`, `ChooseFeaturesScreen`
- B: `dayIntakeProvider(dayKey)`, `intakeRangeProvider((from, to))`, `MealsSection(dayKey:)`
- C: `dayActivityProvider(dayKey)`, `activityRangeProvider((from, to))`, `healthSyncProvider` (`syncNow()`), `ActivityCard(dayKey:)`, `HealthConnectSettingsTile()`
- D: `weighInsProvider`, `weightTrendProvider`, `TodayScreen`, `WeightScreen`, `DashboardScreen`

Need a change in a file you don't own (schema, pubspec, manifest, contracts)? Don't edit it: report what and why to the lead.

* Feature gates. Users can switch features off in Settings -> Choose features (`ChooseFeaturesScreen`). The choice is one KeyValues row, `app.disabledFeatures`: the sorted, comma-separated storage keys of the switched-off features (no row = everything on). `lib/core/feature_choices_repository.dart` reads and writes it. It travels with backups like any other KeyValues row, so it needs no schema change or `_upgrade` step. `featureEnabledProvider` (`lib/app/providers.dart`) is on when the feature exists on this platform (`androidOnly` features are off on web) and, unless the feature is `userChoosable: false`, it is not switched off. While the choices are loading or can't be read, choosable features stay off (fail closed), so widget tests must resolve `disabledFeaturesProvider` (or override `featureEnabledProvider`) before checking gated UI. Every PR labeled `feature` must register the feature and gate its UI, so that switching it off hides it. Switching off only hides: no data is deleted and saved settings are kept.
   1. Append a value to the `AppFeature` enum in `lib/core/app_features.dart` with a `storageKey` (stable, never renamed), a short `label`, and a one-sentence `description` of what the feature shows. Set `androidOnly: true` if it can't work in the web build. Set `userChoosable: false` if hiding it could strand data or hide a safety notice, or if it is always on (backups are one). Only append values; never rename or remove one.
   2. Wrap every entry point of the feature's UI (tabs, screens, cards, buttons, settings rows) in `if (ref.watch(featureEnabledProvider(AppFeature.yourFeature)))`. With the gate off, the app must look and behave exactly as it did before the feature existed: no dead buttons, no empty gaps, and existing data still works.
   3. Gate only UI and user-triggered behavior. Never gate database schema changes, migrations, or changes to models and enums: those must always run.
   4. Add a widget test that overrides `featureEnabledProvider` to return false for the feature, and checks that its UI is gone and the screen still renders without errors.
   Values can be `retired: true` (the feature's code was removed): hidden from Choose features, always off, and kept in the enum so old backups naming its key still work.
* PR labels. Label every PR with exactly one of `feature`, `bug fix`, `design`, `docs`, `ci`. Only `feature` PRs follow the steps above.
