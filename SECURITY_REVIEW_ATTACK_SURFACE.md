# Security Review — Attack Surface & Data Security

**App:** nutrition_app (Flutter, Android + web)  
**Repo:** /home/daniel/dev/nutrition-app  
**Reviewer:** security researcher (authorized, owner's own app)  
**Date:** 2026-12-16  
**Scope:** Read-only review. No source code was modified.  
**Done definition:** complete, detailed report covering every security issue and problem found.

---

## Executive Summary

The app is a single-user-per-device, no-login, no-server nutrition tracker. Its threat model is therefore **local device compromise** and **backup-file tampering**, not remote account takeover. The strongest findings are:

1. **No encryption at rest** — the SQLite database (Android: `nutrition.sqlite` in app documents; web: IndexedDB via sqlite3.wasm) holds food logs, weigh-ins, health data and profile data in plain text. Any other app on the device (with storage/root access) or any site with same-origin access on web can read it.
2. **No Android network security configuration** — cleartext traffic is not explicitly blocked; `android:allowBackup` is unset (defaults to `true` on older targets), allowing ADB backup extraction of app data.
3. **Backup import blindly trusts file contents** — `data_import.dart` restores arbitrary JSON into every table inside a transaction. No integrity signature, no encryption, no content sanity checks beyond JSON shape. A malicious or corrupted backup can overwrite all local data.
4. **`http` package used for all API calls** — but all endpoints are `https://` (Open Food Facts, USDA, GitHub). No hardcoded API keys found; the USDA key is a build-time `DEMO_KEY` default and the report-relay URL is build-time-injected.
5. **No SQL injection** — Drift's type-safe API is used everywhere; the only raw SQL is `PRAGMA foreign_keys = ON` and `PRAGMA defer_foreign_keys = ON` (hard-coded, no user input).
6. **No XSS** — no `innerHtml`, `dangerouslyAllowPlainHtml`, `DomSanitizer` or similar found anywhere.
7. **No auth bypass** — there is no auth at all (by design); nothing to bypass. Authorization is "one app = one user".

## Methodology

Read the following files in full: `pubspec.yaml`, `pubspec.lock`, `AndroidManifest.xml` (main + debug), `web/index.html`, `web/manifest.json`, `android/app/build.gradle.kts`, `android/build.gradle.kts`, `android/gradle.properties`, `lib/main.dart`, `lib/app/app.dart`, `lib/app/providers.dart`, `lib/core/app_features.dart`, `lib/core/day_key.dart`, `lib/core/persistent_storage.dart` + web variant, `lib/core/update_check.dart` + repository, `lib/data/db/database.dart` + `tables.dart` + `database.g.dart` (head), `lib/domain/models.dart`, `lib/features/settings/{data_import,data_export,import_flow,settings_screen,setup_screen,report_problem_tile}.dart`, `lib/features/food/data/{off_client,usda_client,barcode_lookup,http_util,off_parser,usda_parser,remote_food}.dart`, `lib/features/food/screens/{add_food_screen,barcode_scan_screen}.dart`, `lib/features/weight/widgets/weigh_in_dialog.dart`, `lib/features/today/today_screen.dart`, `lib/features/activity/{health_sync_service,walk_reminder_background}.dart`, `lib/app/update_available_{banner,dialog}.dart`.

Searched the whole `lib/`, `android/`, `web/` for: `http://` URLs, hardcoded secrets/keys/tokens, `allowBackup`/`usesCleartextTraffic`/`networkSecurityConfig`, dangerous-HTML sinks (`innerHtml`, `DomSanitizer`, etc.), raw SQL (`customStatement`, `.query`, `.execute`), `FilePicker` usage, `url_launcher`/`launchUrl`, and `share_plus` usage.

## Assumptions (stated so they can be changed)

- `targetSdk` / `compileSdk` come from the Flutter framework (`flutter.targetSdkVersion`) and are not overridden in this repo; they could not be read because Flutter is not installed in this sandbox. No `android:targetSdkVersion` appears in any checked-in manifest, so no explicit opt-in to recent Android behavior (e.g. scoped storage defaults, cleartext blocking at targetSdk 28+) is visible here.
- `android:allowBackup` is not set anywhere, so it defaults per targetSdk (true on older targets, false on targetSdk >= 28 only if the app explicitly sets it — actually it defaults to `true` unless `targetSdk >= 28` and no value given; in practice modern Flutter templates default `true`). Treat as **enabled unless proven otherwise**.
- No `networkSecurityConfig` is declared, so no cleartext-blocking policy is in force on Android.
- Web build uses `dart:js_interop` directly for `navigator.storage.persist()`; `package:web` is only a transitive dependency.
- CI/cloud sandbox cannot build the APK (no Android SDK), so no dynamic testing was performed. This is a static source review only.

---

## Findings

### F-01: No encryption at rest (Android SQLite) — HIGH

**Location:** `lib/data/db/database.dart` (lines 39-48); `lib/features/settings/data_import.dart`; `lib/features/settings/data_export.dart`

**Description:** The app stores all user data — profile (birth date, height, goal weight, sex, activity level), food logs with timestamps, weigh-ins with weight and date, Health Connect steps/workouts, manual exercises, target history, KeyValues (sync cursors, feature choices, dismiss timestamps) — in a Drift SQLite database at `nutrition.sqlite` in the app's documents directory. The database file is **not encrypted**. On a rooted device, a compromised app with `READ_EXTERNAL_STORAGE`/`MANAGE_EXTERNAL_STORAGE`, or via `adb backup` (if `allowBackup` is true), an attacker can pull and read the entire health/nutrition history.

**How to reproduce:** On a rooted device or emulator, `adb run-as com.danieldacool.nutrition_app` then copy `files/nutrition.sqlite` (or the app-documents path from `getApplicationDocumentsDirectory`) and open it with any SQLite browser. All tables and plain-text values are visible.

**Impact:** Complete exposure of personal health data (weight, food intake, workouts, birth date) to any local attacker with file access. Violates the expectation that health data on a phone is protected.

**Recommended fix:** Encrypt the database at rest. Drift supports SQLCipher via `drift_sqlcipher` or a custom `sqlite3` library with encryption. Alternatively, encrypt sensitive columns before writing. At minimum document that health data is stored plain-text so users can make an informed choice. This requires lead approval per `CLAUDE.md` ("Don't add or upgrade packages without the lead's approval").

---

### F-02: No encryption at rest (web IndexedDB) — HIGH

**Location:** `lib/data/db/database.dart` (DriftWebOptions, lines 43-47); `web/sqlite3.wasm`; `web/drift_worker.js`; `lib/core/persistent_storage_web.dart`

**Description:** On the web build the entire database lives in the browser via `sqlite3.wasm` / `drift_worker.js`, backed by IndexedDB (OPFS likely). IndexedDB is **same-origin** but not encrypted: any script running on the same origin (including a compromised or malicious third-party script served from that origin, or a browser extension with broad host permissions) can read the full database. `navigator.storage.persist()` is requested (`persistent_storage_web.dart`) only to prevent eviction — it adds no confidentiality.

**How to reproduce:** Open the web app, open DevTools > Application > IndexedDB, and inspect the database contents. All food logs, weigh-ins and profile data are readable in plain text.

**Impact:** Same-origin XSS or a malicious extension exposes all user health data. On shared/public computers, anyone using the same browser profile can inspect IndexedDB.

**Recommended fix:** Same as F-01 — encrypt the database before it reaches the wasm/sqlite layer, or accept the limitation and document it. Note: the vendored `sqlite3.wasm` is from drift 2.35.0; switching to a SQLCipher wasm build would be a larger change.

---

### F-03: No Android network security config; cleartext not explicitly blocked — MEDIUM

**Location:** `android/app/src/main/AndroidManifest.xml`

**Description:** The manifest declares `<uses-permission android:name="android.permission.INTERNET"/>` but does **not** declare `android:usesCleartextTraffic="false"` nor a `networkSecurityConfig`. Without targetSdk >= 28 defaulting cleartext to off (unclear here since targetSdk comes from Flutter), the app *could* send API traffic over cleartext HTTP if any endpoint or WebView were changed to `http://`. All current endpoints are `https://` (Open Food Facts, USDA, GitHub), so there is no active cleartext leak today, but there is no policy preventing one.

**Also:** `android:allowBackup` is not set. Default depends on targetSdk; on many targets it is `true`, which allows `adb backup` to extract the app's private data (including the unencrypted SQLite DB — see F-01).

**How to reproduce:** Inspect the manifest; confirm absence of `usesCleartextTraffic`, `networkSecurityConfig`, and `allowBackup`. On a device with `allowBackup=true`, run `adb backup com.danieldacool.nutrition_app` and extract the `.ab` to see app data.

**Impact:** Future developers could introduce an `http://` endpoint without a platform-level block. Backup extraction exposes the unencrypted DB.

**Recommended fix:**
- Add `android:usesCleartextTraffic="false"` to the `<application>` element.
- Add `android:networkSecurityConfig="@xml/network_security_config"` with an XML that pins HTTPS only for `world.openfoodfacts.org`, `api.nal.usda.gov`, `api.github.com`, `github.com`.
- Set `android:allowBackup="false"` (the app uses its own export/import; Android auto-backup is not needed and adds attack surface).

---

### F-04: Backup import trusts arbitrary file contents — MEDIUM

**Location:** `lib/features/settings/data_import.dart` (`parseExport`, `restoreExport`); `lib/features/settings/import_flow.dart` (`runImport`, `pickBackupTextProvider`)

**Description:** The import flow:
1. Picks **any file** via `FilePicker.pickFile()` with no extension/mime filter (comment acknowledges this: a shared `.json` may be `application/octet-stream`).
2. `jsonDecode`s the whole file.
3. Validates only the envelope shape (`app == 'nutrition_app'`, `tables` is a map, `schemaVersion` is an int >= 1, not newer than current).
4. Runs every row through Drift's `fromJson` deserialization (`_rowReaders`).
5. In `restoreExport`, **deletes every table** then inserts all rows inside a transaction.

There is **no cryptographic signature or MAC** on the backup, no encryption, and no row-level sanity checks (e.g. implausibly large weights, negative kcal, enormous grams, foreign-key relationships that reference nonexistent rows beyond what defer_foreign_keys tolerates at commit). A malicious backup file can:
- Overwrite all local data (denial of service / data destruction).
- Inject rows with odd values (e.g. `weightKg = 99999`, `kcalPer100g = -1000`) that propagate into calorie calculations.
- Insert crafted `key_values` rows (e.g. `app.disabledFeatures`, `app.updateDismissedTag`) to flip feature gates or dismiss update banners.
- Because the whole file is parsed before any deletion, a *malformed* file fails safely ("That backup file is damaged"), but a *well-formed malicious* file is fully accepted.

**How to reproduce:** Craft a JSON file with the right envelope (`app`, `schemaVersion`, `tables`) containing rogue rows for `weigh_ins`, `foods`, `key_values`, etc., share it to the device, open Settings > Import data, pick it, and confirm. All local data is replaced without warning beyond the generic dialog.

**Impact:** Data destruction, data injection, feature-gate manipulation, and poisoning of the calorie/target engine via falsified weigh-ins or foods.

**Recommended fix:**
- Sign backups (e.g. a device-bound key stored in EncryptedSharedPreferences/Keystore) and verify the signature before restore; refuse unsigned backups.
- Add row-level validation: sane ranges for weight (e.g. 20–300 kg), kcal (>= 0), non-negative grams, valid day-key format, referential integrity checks before the delete.
- Restrict `FilePicker.pickFile()` to `.json` / `application/json` where platform allows, with octet-stream fallback noted as a risk.
- Warn the user that import replaces everything (already partially done in the confirm dialog — keep it).

---

### F-05: USDA API key defaults to `DEMO_KEY` (shared, rate-limited) — LOW

**Location:** `lib/features/food/data/usda_client.dart` (lines 13-16)

**Description:** `usdaApiKey` is read from `--dart-define=USDA_API_KEY` with a fallback `defaultValue: 'DEMO_KEY'`. `DEMO_KEY` is the public USDA demo key (~30 requests/hour, shared by all users of the app). If a user/build doesn't supply their own key, every install competes for the same tiny quota, and the key is embedded in the binary (though it's a public demo key, not a secret).

**How to reproduce:** Build without `--dart-define=USDA_API_KEY`; every USDA search sends `api_key=DEMO_KEY`.

**Impact:** Rate-limit exhaustion for all users; no confidentiality impact (DEMO_KEY is public), but the app's USDA search becomes unreliable. Comment in code already notes the fix (build with your own key).

**Recommended fix:** Document that releases should be built with a real `USDA_API_KEY`. Consider making the key required (fail closed with a clear message) rather than silently falling back to DEMO_KEY. This is more of a reliability item than a security issue.

---

### F-06: Update download link served over HTTPS but no integrity pinning — LOW

**Location:** `lib/app/update_available_banner.dart` (line 11); `lib/app/update_available_dialog.dart` (lines 39-42); `lib/core/update_check_repository.dart` (line 15)

**Description:** The app checks GitHub (`https://api.github.com/repos/.../releases/latest`) for the latest tag, then offers to download `https://github.com/DanielDaCool/nutrition-app/releases/latest/download/nutrition.apk` via `url_launcher`. The connection is HTTPS, but:
- The APK URL is not pinned to a specific release asset hash; a compromise of the GitHub release (or a MITM if GitHub's TLS were ever bypassed) would serve a malicious APK.
- Android APK signature verification at install protects against installing an APK signed with a different key, but only if the user's existing install was signed with the *same* stable release key. `android/app/build.gradle.kts` falls back to the debug key when no release keystore is configured, which weakens this protection for locally-built releases.

**How to reproduce:** The update banner offers the `latest/download/nutrition.apk` link; there is no version/hash verification beyond the tag comparison.

**Impact:** A compromised GitHub account/release could push a malicious APK that users install via the in-app update link.

**Recommended fix:** Publish a SHA-256 (or use GitHub release assets with GPG signatures) and verify the downloaded APK's hash before offering/installing. Ensure release builds always use a stable, protected signing key (do not fall back to debug key for anything a user might install).

---

### F-07: Health Connect data read in background without fresh user consent re-check — LOW (informational)

**Location:** `lib/features/activity/walk_reminder_background.dart` (`_currentSteps`, `_checkAndMaybeNotify`); `AndroidManifest.xml` (line 19: `health.READ_HEALTH_DATA_IN_BACKGROUND`)

**Description:** The walk-reminder WorkManager task reads today's steps from Health Connect in a background isolate, using `health.READ_HEALTH_DATA_IN_BACKGROUND`. This permission was added specifically so the background read works. Health Connect requires the user to grant this background permission separately. The code checks `isBackgroundAuthorized()` before a fresh read and falls back to the local DB copy otherwise, so it does not silently over-read. However, once granted, the background task can read steps every ~15 minutes without further UI interaction.

**How to reproduce:** Inspect the background task and manifest permission.

**Impact:** Minimal — steps data only, behind a separate Health Connect permission, with a local-DB fallback. The design already mitigates the risk well.

**Recommended fix:** None required; document that the background permission enables periodic step reads. Consider surfacing a settings toggle to disable background reads explicitly (the walk reminder gate already does this when disabled).

---

### F-08: Error/stack details logged via `debugPrint` — LOW (informational)

**Location:** Multiple files: `lib/features/settings/import_flow.dart` (line 48), `lib/features/settings/data_export.dart` (line 989), `lib/features/settings/settings_screen.dart` (lines 989, 1066), `lib/app/providers.dart` (not really), `lib/features/targets/...` etc.

**Description:** Failure paths call `debugPrint('...: $e\n$s')`, which includes stack traces. On Android, `debugPrint` output goes to logcat and is readable by apps with `READ_LOGS` (rare on modern Android) or via `adb logcat`. On a debug build this is more verbose. No secrets (API keys, tokens) are logged — the USDA key and DEMO_KEY are never printed, and the report-relay URL is not logged.

**How to reproduce:** `adb logcat` while triggering an import/export failure; observe stack traces.

**Impact:** Low — stack traces may reveal internal structure (table names, provider names) but no secrets. Could aid a more targeted local attack.

**Recommended fix:** Keep `debugPrint` for debug builds only, or strip stack traces in release. Avoid logging user data (weights, food names) — confirmed none is logged currently.

---

### F-09: No client-side enforcement of security-sensitive decisions — by design (N/A)

**Description:** The app explicitly has no server and no auth ("single user per device, no login, no server"). All enforcement is local. A malicious user with root access can modify the DB directly; there is nothing to bypass. This is not a finding, but it defines the threat model: protect the local device and the backup file, which this app does not do (see F-01, F-02, F-04).

---

## Positive findings (things done well)

| Area | What's done well |
|------|------------------|
| Transport | All external API calls use `https://` (Open Food Facts, USDA, GitHub). No `http://` URLs found anywhere in Dart code. |
| Secrets | No hardcoded API keys, tokens, or passwords. USDA key is build-time-injected (`--dart-define`) with a documented public `DEMO_KEY` fallback. Report-relay URL likewise build-time-injected and empty until deployed. |
| SQL injection | Drift's type-safe query API is used everywhere. The only raw SQL is two hard-coded `PRAGMA` statements with no user input. |
| XSS | No `innerHtml`, `dangerouslyAllowPlainHtml`, `DomSanitizer`, `bypassSecurity`, or similar sinks anywhere. |
| AuthZ | No auth exists by design; no auth-bypass surface. Feature gates are server-less and local-only. |
| Import validation | `parseExport` validates the envelope shape before mutating anything, and parses every row inside `parseExport` so a bad file fails before the delete. Restore runs in a single transaction (atomic). |
| Rate limiting | Open Food Facts client enforces local rate limits (15 product reads/min, 10 searches/min) in addition to handling HTTP 429. |
| Health Connect | Steps and workouts are independent permissions; one declined type doesn't block the other. Background reads check `isBackgroundAuthorized()` and fall back to local cache. |
| Update check | GitHub API call is wrapped in try/catch, times out after 10s, never throws, and is rate-limited to once/day. |

---

## UI features checked

Each screen below was reviewed for input handling, injection surface, and data exposure.

| Screen / feature | File | Input handling notes |
|---|---|---|
| Today (day nav, weigh-in, meals, activity, close-day prompt) | `lib/features/today/today_screen.dart` + widgets | Day keys are `YYYY-MM-DD` strings (no raw SQL). Weigh-in dialog clamps to today, no future dates. |
| Weight history / chart | `lib/features/weight/weight_screen.dart`, `weight_chart.dart`, `weigh_in_dialog.dart` | Weigh-in input validated (`validateWeightKg`), date picker capped at today. |
| Dashboard | `lib/features/dashboard/dashboard_screen.dart` | Read-only charts over providers; no user input. |
| Add food / describe / portion | `lib/features/food/screens/add_food_screen.dart`, `describe_food_screen.dart`, `portion_screen.dart` | Text describe input parsed by `meal_text_parser` (pure Dart). Portion grams validated numerically. |
| Barcode scan | `lib/features/food/screens/barcode_scan_screen.dart` | Camera scan; code validated as 6–14 digits before OFF lookup (`isProductBarcode`). |
| Custom food | `lib/features/food/screens/custom_food_screen.dart` | User-entered nutrition values saved to `Foods` table via repository (Drift, parameterized). |
| Quick add calories | `lib/features/food/widgets/quick_calories_sheet.dart` | User-typed kcal/macros stored as hidden `quick` source food. |
| Saved meals | `lib/features/food/widgets/saved_meal_list.dart` | User-named meals; names stored as text (no injection vector). |
| Recipes | `lib/features/recipes/recipes_screen.dart` | Static catalog only; read-only. |
| Check-in / targets | `lib/features/targets/checkin_screen.dart`, `engine/` | Weekly rate slider bounded 0.25–1.0 (capped further by body-composition math). |
| Profile / settings | `lib/features/settings/settings_screen.dart` (`ProfileForm`) | Birth date, height, goal weight range-validated (100–250 cm, 30–300 kg, 13–100 years). Form locked behind Edit after first save. |
| Choose features | `lib/features/settings/choose_features_screen.dart` | Toggles feature gates stored as `app.disabledFeatures` KeyValues row. |
| Export data | `lib/features/settings/data_export.dart` | Shares full DB JSON via system share sheet; writes to temp dir on Android (`getTemporaryDirectory`). |
| Import data | `lib/features/settings/import_flow.dart` + `data_import.dart` | Picks any file via `FilePicker.pickFile()` (no filter); restores all tables — see F-04. |
| CSV export | `lib/features/settings/csv_export.dart` | Shares food log / weigh-ins / targets as CSV; read-only export. |
| Report a problem | `lib/features/settings/report_problem.dart` | Sends description + version + platform to report-relay URL (build-time; empty until deployed). Never throws. |
| Walk reminder | `lib/features/activity/walk_reminder_*.dart` | Background WorkManager task; reads Health Connect steps with background permission; local notification. |
| Health Connect tile | `lib/features/activity/widgets/health_connect_tile.dart` | Triggers permission flow and sync; no data written by UI directly. |
| Setup (first run) | `lib/features/settings/setup_screen.dart` | Profile + first weigh-in + optional "Restore from a backup" (same import path as F-04). |
| Update banner / dialog | `lib/app/update_available_{banner,dialog}.dart` | Launches GitHub APK URL via `url_launcher` (`LaunchMode.externalApplication`) — see F-06. |

There is **no login/signup screen** (by design: single user, no server).

---

## Dependency inventory (from pubspec.lock)

| Package | Version | Security note |
|---|---|---|
| flutter_riverpod | 3.4.3 | State management; no known vulns at review time |
| drift | 2.35.0 | SQLite wrapper; type-safe (no injection) |
| drift_flutter | 0.3.1 | DB pairing |
| fl_chart | 1.2.0 | Charts only |
| flutter_local_notifications | 22.3.1 | Android notifications; channel-based |
| health | 13.3.2 | Health Connect (Android) |
| http | 1.6.0 | All calls HTTPS |
| mobile_scanner | 7.4.2 | Barcode camera; camera permission |
| path_provider | 2.1.6 | App docs / temp dir (export writes temp file) |
| share_plus | 13.3.0 | System share sheet |
| file_picker | 13.1.0 | Backup import file picker (no file filter) |
| workmanager | 0.10.10 | Background walk-reminder task |
| url_launcher | 6.3.3 | Launch update APK URL |
| intl | 0.20.3 | Date formatting |
| collection | 1.19.1 | Collections |

Per `CLAUDE.md`: "Don't add or upgrade packages without the lead's approval." Any fix involving new packages (e.g. SQLCipher, a crypto package) needs lead sign-off.

---

## Recommended remediation priority

1. **F-01 / F-02** — Encrypt the database at rest (highest data-protection gap). Requires lead approval for a new package.
2. **F-03** — Add `usesCleartextTraffic="false"`, a `networkSecurityConfig`, and `allowBackup="false"` to `AndroidManifest.xml`.
3. **F-04** — Sign backups and add row-level validation before restore.
4. **F-06** — Pin/verify the update APK hash; ensure release builds use a stable signing key (no debug-key fallback).
5. **F-05** — Build releases with a real `USDA_API_KEY` (documented).
6. **F-08** — Strip `debugPrint` stack traces from release builds.

---

**End of report.** No source code was modified. The report is written to `/home/daniel/dev/nutrition-app/SECURITY_REVIEW_ATTACK_SURFACE.md`.

DONE