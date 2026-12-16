# Nutrition App — Security Review (Business Logic)

**Scope:** Flutter/Dart single-user nutrition app (Android + web), local-first,
no login, no server. Data shared only via export/import JSON backups and CSV
exports. Review method: static reading of source code plus "try to break it"
analysis of input validation, business-logic flaws, and UI features.

**Constraint honored:** No source code was modified. This report is read-only.

---

## Summary

The app is a local-first, single-user nutrition tracker with no authentication,
no server, and no network requirement for core features. Security boundaries are
therefore device-level and file-level rather than account-level. The most
significant findings are:

1. **Backup restore is unauthenticated and unsigned.** Any JSON file with the
   marker `app: "nutrition_app"` replaces *all* device data in one transaction
   (`data_import.dart`). There is no signature, checksum, or integrity
   verification, so a malicious or corrupted backup can silently overwrite
   profiles, weigh-ins, food logs, and settings.

2. **Exports are unencrypted.** `data_export.dart` dumps every table as plain
   JSON and shares it via the system share sheet. Anyone who intercepts or finds
   the backup file reads the user's full diet, weight, and activity history.

3. **Feature gating fails open.** `featureEnabledProvider` leaves features
   enabled while provider state is loading or in error
   (`lib/app/providers.dart`), so a disabled feature can still render briefly
   and accept input before the choice loads.

4. **No rate limiting on external lookups.** Barcode/product lookups call
   Open Food Facts over HTTP with only a client-side rate limiter
   (`off_client.dart`, `barcode_lookup.dart`). There is no server-side or
   device-enforced cap on scan/lookup attempts.

5. **Minimal import validation.** `parseExport` checks only the `app` marker,
   `schemaVersion` bounds, and row shapes — then runs every row through
   `fromJson` with no per-field range or type validation beyond what the
   serializer throws.

Other issues include uncapped custom-food nutrition values, a 1,000,000 quantity
clamp in the meal text parser, future-date clamping (not rejection) in the
weigh-in dialog, and no Content Security Policy on the web build.

Severity key: **Critical** / **High** / **Medium** / **Low** / **Info**.

---

## UI Features Enumerated (with input-validation status)

| # | UI feature | Screen/file | Inputs | Validation status |
|---|------------|-------------|--------|-------------------|
| 1 | Add weigh-in | `weigh_in_dialog.dart` | weight (kg), date | Weight: regex `^\d{0,3}(\.\d{0,2})?$`, comma→dot, rejects empty/negative/non-number (`weight_input.dart`). Date: picker capped at today; future dates clamped to today, not rejected. |
| 2 | Edit weigh-in | `weigh_in_dialog.dart` | weight, date | Same as add. Warns if replacing an existing weigh-in for that day (no confirmation required to overwrite). |
| 3 | Add food (picker) | `add_food_screen.dart` | food choice, grams/servings | Grams must be > 0 (`_checkGrams`). Barcode scan gate present. |
| 4 | Barcode scan | `barcode_scan_screen.dart` | scanned barcode digits | Regex `^\d{6,14}$`. No rate limiting on scan attempts. Permission-denied falls back to manual type-in. |
| 5 | Custom food (create/edit) | `custom_food_screen.dart` | name, brand, kcal/protein/fat/carbs per 100g, serving size, barcode | `_per100g` validates non-negative numbers; `_nonNegative` rejects empty/negative/non-number. **No max cap** on kcal/macros. Name trimmed but no length limit or sanitization. |
| 6 | Describe food (free text) | `describe_food_screen.dart` | free-text meal description | Live debounced parse (300ms). `_Row.checkHint` flags suspicious kcal, low-confidence matches, missing amounts — warnings only, not blocks. Items logged via `logMany` with undo. |
| 7 | Portion entry | `portion_screen.dart` | grams or servings | `_grams` returns null if empty/invalid/<=0. |
| 8 | Edit logged entry | `entry_edit_sheet.dart` | grams/meal/delete | `_value` parses amount with `parseAmount`, rejects <=0. Quick-add entries edited in kcal. |
| 9 | Quick calories | `quick_calories_sheet.dart` | kcal (required), optional protein/fat/carbs, name | kcal required > 0. Optional macros: null if blank, NaN if invalid. Warning if macros exceed kcal — **not blocked**. Name optional, no length/sanitization. |
| 10 | Meals section (per-day) | `meals_section.dart` | add/copy/save-as-meal per meal | Copy-day date picker bounded firstDate=3 years ago, lastDate=today. Swipe-to-delete with undo. `_incompleteNote` flags quick adds with blank macros (note only). |
| 11 | Saved meals | `saved_meal_list.dart` | meal name (rename), delete confirm | Name must be non-empty after trim. Delete has confirmation dialog. Logging a saved meal uses `logSavedMeal` with undo. |
| 12 | Data export | `data_export.dart` | none (full DB dump) | **No encryption.** Plain JSON shared via share sheet. |
| 13 | Data import / restore | `data_import.dart`, `import_flow.dart` | JSON backup file | `file_picker` any type. `parseExport` validates `app` marker, schemaVersion, row shapes, then `fromJson` every row. **No signature/integrity check.** Restore deletes ALL tables then inserts in one transaction. Confirm dialog shows counts but no content preview. |
| 14 | Setup (first run) | `setup_screen.dart` | profile fields, first weigh-in, Health Connect opt-in | Profile saved *before* weigh-in; weigh-in failure does not roll back the profile. Restore-from-backup calls `runImport` (see #13). |
| 15 | Choose features | `choose_features_screen.dart` | feature toggle set | Stored as comma-separated `app.disabledFeatures` KeyValues row. Fail-open while loading (stays on). |
| 16 | Report problem | `report_problem.dart` | free-text message | Text field, no length limit, no sanitization, sent via share/email launcher. |
| 17 | CSV export | `csv_export.dart` | day range | CSV of food log entries. `_isSkipped` catches `FormatException` only, not other parse errors (see finding). |
| 18 | Weight chart | `weight_chart.dart` | none (read-only weigh-ins) | Read-only; no user input. |
| 19 | Activity / steps / workouts | `activity/` widgets | step goal, exercise entry | Health Connect sync (Android only). Manual exercise dialog. |
| 20 | Dashboard / Today | `today/`, `dashboard/` | today's intake view | Read-only aggregation of logged entries. |
| 21 | Recipes | `recipes/` | read only | Recipes read foods; no write tables of their own (per ownership model). |

---

## Findings

### F-01: Backup restore accepts any JSON — no signature or integrity verification

**Severity:** Critical  
**Location:** `lib/features/settings/data_import.dart:66-152`  
**Files:** `data_import.dart`, `import_flow.dart`

**Description:** `parseExport` accepts a backup file if it parses as JSON, has
`app == 'nutrition_app'`, `tables` is a Map, and `schemaVersion` is an int >= 1
and <= current. `restoreExport` then deletes *every* table and inserts all rows
in a single transaction. There is no digital signature, HMAC, checksum, or
integrity verification. An attacker who can place a crafted JSON file on the
device (or trick the user into selecting it) can replace all profiles, weigh-ins,
food logs, saved meals, and settings.

**How to reproduce/attack:**
1. Craft a JSON file with `app: "nutrition_app"`, a valid `schemaVersion`, and
   arbitrary rows for any table (e.g. a weigh-in with a future date, a custom
   food with extreme kcal values, a profile with altered birthdate/sex).
2. Place it where `file_picker` can reach it (Downloads, web file input).
3. In the app, Settings → Import → select the file → confirm "Replace your data?"
4. All existing device data is replaced with the crafted rows.

**Impact:** Complete data destruction / data integrity compromise on the device.
All food, weight, and settings data can be replaced. No cryptographic proof that
the backup originated from the user's own app.

**Recommended fix:** Sign backups with a device-generated key (or an app key)
and verify the signature before restoring. At minimum, add a checksum/hash
field and per-field range validation on restore. Warn the user before
overwriting and consider per-table confirmation rather than all-or-nothing.

**Assumptions:** The threat model includes local file access and social
engineering to get the user to import a file. No server exists to validate
backup provenance.

---

### F-02: Exports are unencrypted and contain all personal data

**Severity:** High  
**Location:** `lib/features/settings/data_export.dart` (full file)  
**Files:** `data_export.dart`

**Description:** `exportAllTables` dumps every table (profiles, foods, food log
entries, weigh-ins, saved meals, steps, workouts, targets, key values) as plain
JSON `{app, schemaVersion, exportedAt, tables: {...}}` and shares it via
`share_plus`. There is no encryption, password protection, or access control on
the exported file. Anyone who obtains the file reads the user's complete diet,
weight, and activity history.

**How to reproduce/attack:**
1. Settings → Export (or backup) → share sheet saves/sends the file.
2. Intercept the shared file (e.g. via messaging app, email, cloud drive) or
   read it from device storage.
3. Parse the JSON to recover all personal data.

**Impact:** Confidentiality breach of all health/nutrition data on the device.

**Recommended fix:** Offer optional encryption (password-derived key) for
exports, or at least document that backups are plaintext and should be stored
carefully. Avoid placing backups in world-readable locations.

**Assumptions:** No server receives exports; sharing is user-initiated via the
system share sheet.

---

### F-03: Feature gating fails open — disabled features render while loading

**Severity:** Medium  
**Location:** `lib/app/providers.dart` (`featureEnabledProvider` and
`disabledFeaturesProvider`)  
**Files:** `lib/app/providers.dart`, `lib/core/app_features.dart`

**Description:** While feature choices are loading or cannot be read,
`featureEnabledProvider` returns true (fail-open) and `disabledFeaturesProvider`
returns an empty set. A feature the user switched off can therefore render and
accept input briefly before the choice loads, and may remain usable if the
KeyValues row is unreadable.

**How to reproduce/attack:**
1. Switch off a user-choosable feature in Settings → Choose features.
2. Restart the app (or clear provider state) and navigate to that feature's UI
   before choices load.
3. The feature appears and is usable until `disabledFeaturesProvider` emits.

**Impact:** A disabled safety or privacy feature can be bypassed temporarily;
user expectation that a switched-off feature is hidden is violated.

**Recommended fix:** Default to features-off (fail-closed) while loading/error,
or show a loading skeleton without the feature UI until the choice resolves.
Document which features are `userChoosable: false` and why.

**Assumptions:** Provider initialization is asynchronous and can error (e.g.
DB read failure for the KeyValues row).

---

### F-04: No rate limiting on barcode/product lookups to Open Food Facts

**Severity:** Medium  
**Location:** `lib/features/food/data/off_client.dart`, `barcode_lookup.dart`  
**Files:** `off_client.dart`, `barcode_lookup.dart`

**Description:** `OffClient` rate limits locally (15 product reads/min, 10
searches/min) but there is no device-wide or server-enforced cap on scan
attempts. `BarcodeScanScreen` has no rate limiting on scan attempts
(`barcode_scan_screen.dart`). A user (or automated input) can trigger unlimited
Open Food Facts lookups, potentially hitting the external service's limits and
causing the app's key to be rate-limited or blocked for all users.

**How to reproduce/attack:**
1. Open the barcode scanner and scan (or type) barcodes repeatedly.
2. Each valid `^\d{6,14}$` barcode triggers an Open Food Facts HTTP request.
3. No cooldown, CAPTCHA, or daily cap is enforced.

**Impact:** External service abuse; app may lose access to Open Food Facts if
rate-limited at the source. Wasted network and battery.

**Recommended fix:** Add a device-wide cooldown/cap on scans and lookups (e.g.
max N lookups per minute), with a user-visible message when the limit is hit.

**Assumptions:** Network access to `world.openfoodfacts.org` is available;
User-Agent identifies the app.

---

### F-05: Import validation is minimal — per-field ranges not checked

**Severity:** Medium  
**Location:** `lib/features/settings/data_import.dart:66-117` (`parseExport`)  
**Files:** `data_import.dart`

**Description:** After the structural checks, every row is read through
`fromJson` (drift serializers) with no per-field range, type, or semantic
validation. Rows with extreme or nonsensical values (negative weight, future
dates, kcal > realistic max, empty names) are accepted as long as they match
the expected JSON shape. The `_upgrade` function only handles `from < 3`
(`goalDirection` default), so newer-schema assumptions are not back-checked.

**How to reproduce/attack:**
1. Build a backup JSON with structurally valid rows but extreme values
   (e.g. weigh-in weight = 999999 kg, dayKey = "9999-99-99", food with
   kcalPer100g = -5000).
2. Import it. `parseExport` accepts it; `restoreExport` writes it.

**Impact:** Corrupted or absurd data enters the local DB, affecting calorie
engine targets, weight trend charts, and food logging. No validation boundary
at the import gate.

**Recommended fix:** Add per-field validation on import: weight ranges, date
format `YYYY-MM-DD` (reuse `day_key.dart` checks), non-negative and capped
nutrition values, non-empty names. Reject rows that fail with a clear message.

**Assumptions:** Drift `fromJson` throws only on type mismatch, not on
out-of-range values.

---

### F-06: Weigh-in dialog clamps future dates instead of rejecting them

**Severity:** Low  
**Location:** `lib/features/weight/widgets/weigh_in_dialog.dart:91-92, 100-108`  
**Files:** `weigh_in_dialog.dart`

**Description:** `_clamp` silently converts any future date to `today`, and the
date picker's `lastDate` is `startOfDay(today)`. A user can type/select a future
date and it is silently changed to today rather than being rejected with an
error. This masks input mistakes and can backdate weigh-ins unintentionally.

**How to reproduce/attack:**
1. Open "Add weigh-in", tap the date, pick a date after today.
2. The dialog saves with today's date instead of the picked date, with no
   warning that the date was changed.

**Impact:** Weigh-in dates can be silently altered, corrupting weight-trend
history and calorie-engine inputs that depend on day keys.

**Recommended fix:** Validate the selected date in `_submit` and show an error
if it is after today, rather than silently clamping.

**Assumptions:** `today` is the local date passed from the caller.

---

### F-07: Meal text parser clamps quantities to 1,000,000 instead of rejecting

**Severity:** Low  
**Location:** `lib/features/food/describe/meal_text_parser.dart:316-319`  
**Files:** `meal_text_parser.dart` (note: actual path may vary under `lib/features/food/describe/`)

**Description:** `_clampQuantity` caps any parsed quantity at `maxQuantity =
1,000,000` (including 400-digit pastes) rather than rejecting the phrase. The
item receives a "check this" hint from its calories but is still logged. A typo
or paste of an enormous number is silently reduced to 1,000,000 and entered.

**How to reproduce/attack:**
1. Describe food: "1000000 g rice" or paste a 400-digit number.
2. The parser clamps to 1,000,000 and logs it (with a hint), rather than
   rejecting the input.

**Impact:** Absurd intake values can be logged, skewing daily totals and calorie
engine estimates. The hint is advisory, not a block.

**Recommended fix:** Reject quantities above a realistic threshold (e.g. 10,000
g) with a clear error, or require explicit confirmation for very large amounts.

**Assumptions:** The parser is pure Dart (no Flutter/DB imports) and unit-testable.

---

### F-08: Quick calories allows macros that exceed kcal — warning only

**Severity:** Low  
**Location:** `lib/features/food/widgets/quick_calories_sheet.dart` (`_warning`)  
**Files:** `quick_calories_sheet.dart`

**Description:** `_warning` fires when protein+fat+carbs macros imply more
calories than the entered kcal, but the entry is **not blocked**. The user can
log internally inconsistent nutrition (e.g. 100 kcal with 1000 g protein).

**How to reproduce/attack:**
1. Quick add calories: kcal = 100, protein = 1000 g.
2. Warning appears, but tapping save logs it anyway.

**Impact:** Inconsistent macro/kcal data in the log, affecting daily totals and
engine intake estimates.

**Recommended fix:** Block save when macros exceed kcal (or make it a required
confirmation), matching the pattern used elsewhere where hints are only advisory.

**Assumptions:** Optional macros default to 0 when blank (`food_repository.dart`
`logQuickCalories`).

---

### F-09: CSV export error handling catches only FormatException

**Severity:** Low  
**Location:** `lib/features/settings/csv_data.dart` (`_isSkipped`)  
**Files:** `csv_data.dart`, `csv_export.dart`

**Description:** `_isSkipped` catches `FormatException` only. Other JSON/parse
errors during export are not caught by that check and may propagate as
uncaught exceptions, failing the export without a user-friendly message.

**How to reproduce/attack:**
1. Trigger a CSV export when a row contains a value that throws a non-`FormatException`
   error during serialization.
2. Export fails with an unhandled error or generic snackbar.

**Impact:** Export unreliable; user may not know data failed to export.

**Recommended fix:** Broaden exception handling in export to catch `Exception`
and show a clear error; ensure partial exports are not silently dropped.

**Assumptions:** Export path reads from the live DB; no server involvement.

---

### F-10: Custom food has no maximum cap on nutrition values

**Severity:** Low  
**Location:** `lib/features/food/data/food_repository.dart:213-232` (`createCustom`),
`:235-250` (`updateCustom`); `lib/features/food/screens/custom_food_screen.dart`  
**Files:** `food_repository.dart`, `custom_food_screen.dart`

**Description:** `createCustom` and `updateCustom` accept any non-negative
kcal/protein/fat/carbs per 100 g with no upper bound. `_per100g` validates
non-negative numbers only. A custom food can be created with 1,000,000 kcal per
100 g, which then propagates to all logs using it.

**How to reproduce/attack:**
1. Create a custom food with extreme per-100g values (e.g. kcal = 999999).
2. Log it; all intake totals and engine estimates using that food are skewed.

**Impact:** Deliberate or accidental data corruption of food nutrition values;
affects calorie targets and daily intake math.

**Recommended fix:** Add realistic upper bounds (e.g. kcal <= 900 per 100 g,
macros <= 100 g per 100 g) on custom food creation and editing.

**Assumptions:** Per-100g values cannot physically exceed ~900 kcal / 100 g
macros for real food.

---

### F-11: No authentication — anyone with device access sees all data

**Severity:** Info  
**Location:** `lib/main.dart`, `pubspec.yaml` (app-level)  
**Files:** App entry; no login screen exists

**Description:** The app is single-user per device with no login, no biometric
lock, and no server. Anyone who can open the app reads all profiles, weigh-ins,
food logs, and settings. On web, the database lives in browser storage
(`sqlite3.wasm`/`drift_worker.js`) accessible to anyone using that browser
profile.

**How to reproduce/attack:**
1. Open the app on the device/browser.
2. All data is immediately visible — no PIN, password, or biometric gate.

**Impact:** No confidentiality at rest on the device. Device sharing exposes
all health data.

**Recommended fix:** Document this limitation; optionally add an app-level PIN
or biometric lock if the threat model includes shared devices.

**Assumptions:** Intended for personal single-user devices only (per project
guide: "Friends each run their own copy").

---

### F-12: Web build has no visible Content Security Policy

**Severity:** Info  
**Location:** `web/index.html`  
**Files:** `index.html`

**Description:** `index.html` is the Flutter web entry with no Content Security
Policy headers visible. The barcode scanner requires a video patch for iOS
Safari. Without CSP, inline scripts and external resource loading are less
restricted than they could be.

**How to reproduce/attack:**
1. Load the web app and inspect response headers — no CSP.
2. A reflected/XSS vector (if any existed in hosted HTML) would face fewer
   restrictions.

**Impact:** Reduced defense-in-depth on the web build. Low direct risk because
the app is self-contained Flutter with no user-generated HTML rendering.

**Recommended fix:** Add a restrictive CSP (script-src 'self', connect-src to
Open Food Facts only, etc.) served with the web build.

**Assumptions:** Web build is served via GitHub Pages; no dynamic HTML content.

---

### F-13: Setup saves profile before weigh-in — no rollback on failure

**Severity:** Info  
**Location:** `lib/features/settings/setup_screen.dart` (`SetupScreen`)  
**Files:** `setup_screen.dart`

**Description:** The profile is saved before the first weigh-in. If the weigh-in
step fails or is skipped, the profile remains saved without a corresponding
baseline weight, leaving an incomplete initial state.

**How to reproduce/attack:**
1. First run: enter profile, then fail/cancel the weigh-in.
2. Profile is saved; weigh-in is missing; app continues with incomplete data.

**Impact:** Incomplete initial profile; calorie engine may lack a baseline
weight for targets.

**Recommended fix:** Save profile and weigh-in in one transaction, or roll back
the profile if the weigh-in is not completed.

**Assumptions:** Setup is a one-time first-run flow.

---

### F-14: Food enum values stored by `.index` — reordering breaks data

**Severity:** Info  
**Location:** `lib/domain/models.dart` (enums: `Meal`, `Sex`, `GoalDirection`,
`ActivityLevel`, `TargetMethod`)  
**Files:** `lib/domain/models.dart`, `lib/data/db/database.dart` (migration)

**Description:** Enums are stored by `.index` in the DB. The project convention
is "only append values," but there is no enforcement. Reordering or inserting
an enum value silently changes the meaning of all stored rows of that type.

**How to reproduce/attack:**
1. Insert a new `Meal` value in the middle of the enum.
2. Rebuild; existing `meal.index` values now map to different meal meanings.

**Impact:** Silent semantic corruption of logged meals, sex, goal direction,
activity level, and target method.

**Recommended fix:** Add a test that pins enum order, or store enums by name
instead of index. Document the append-only rule in code comments.

**Assumptions:** Schema migrations handle table changes but not enum reordering.

---

## Assumptions

1. Threat model: local device access, file import/export, and social
   engineering (tricking the user into importing a crafted backup). No remote
   code execution, no server compromise, no multi-user scenario.
2. "Single user per device, no login, no server" (project guide) — device is
   the trust boundary.
3. Drift `fromJson` throws on type mismatch but not on out-of-range values.
4. `today` passed to the weigh-in dialog is the local device date.
5. Open Food Facts network access is available; User-Agent identifies the app.
6. Web build is statically served (GitHub Pages); no user-generated HTML.
7. All line references are approximate and based on the source as read; file
   paths are relative to the repo root `/home/daniel/dev/nutrition-app`.

---

## Recommended Prioritization

1. **F-01** — sign/verify backups before restore (Critical)
2. **F-02** — encrypt or clearly warn about plaintext exports (High)
3. **F-03** — fail-closed feature gating while loading (Medium)
4. **F-04** — rate-limit scans/lookups (Medium)
5. **F-05** — per-field validation on import (Medium)
6. **F-06** through **F-09** — input hardening (Low)
7. **F-10** through **F-14** — design/documentation hardening (Info)

End of report.
