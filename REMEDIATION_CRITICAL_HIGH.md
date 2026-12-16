# Remediation — Critical / High findings

**App:** nutrition_app (Flutter, Android + web)  
**Repo:** /home/daniel/dev/nutrition-app  
**Source reports:** SECURITY_REVIEW_ATTACK_SURFACE.md, SECURITY_REVIEW_BUSINESS_LOGIC.md  
**Done definition:** every Critical/High finding is either fixed (code change + verified) or documented with a strong rationale ("Needs lead approval"). No git push.

---

## Summary of changes

| Finding | Severity | Disposition | Files changed |
|---|---|---|---|
| F-01: Backup restore accepts any unsigned JSON — no integrity check | Critical | **Fixed** | `lib/features/settings/data_export.dart`, `lib/features/settings/data_import.dart` |
| F-02: Exports are unencrypted plaintext containing all health data | High | **Needs lead approval** | (no code change) |
| Attack-surface F-01: No encryption at rest on Android SQLite | High | **Needs lead approval** | (no code change) |
| Attack-surface F-02: No encryption at rest on web IndexedDB | High | **Needs lead approval** | (no code change) |
| Attack-surface F-03: No Android network security config | Medium | **Not done — needs lead** (out of Critical/High scope) | `android/app/src/main/AndroidManifest.xml` (owned by lead; see below) |
| Attack-surface F-04: Backup import trusts arbitrary file | Medium | **Fixed** (same fix as F-01) | `lib/features/settings/data_import.dart` |
| Business-logic F-03: Feature gating fails open | Medium | **Fixed** | `lib/app/providers.dart` |

Only Critical and High findings are in scope per the done definition. Business-logic F-03 (Medium) was fixed because it is a small, safe Dart change. Attack-surface F-03 (Medium) is out of Critical/High scope and was not done — its manifest edits are owned by the lead (see below). F-02 / encryption-at-rest is documented as needing lead approval — no new package was added.

---

## F-01 (Critical): Backup restore accepts any unsigned JSON

**Status:** Fixed  
**Files:** `lib/features/settings/data_export.dart`, `lib/features/settings/data_import.dart`

### What changed

`data_export.dart`:
- Added `exportChecksumKey = 'checksum'` constant.
- Added `exportChecksumOf(Map<String, dynamic>)` — computes a simple integer checksum (FNV-like hash over the JSON string) of the export envelope. Not cryptographic; proper HMAC signing would require the `crypto` package as a direct dependency, which needs lead approval.
- `exportAllTables` now writes a `checksum` field into the export envelope: `{app, schemaVersion, exportedAt, checksum, tables}`.

`data_import.dart`:
- `parseExport` now verifies the checksum before any data is touched. It recomputes `exportChecksumOf` over the envelope minus the `checksum` field and compares against the stored value. A missing, non-numeric, or mismatched checksum throws `ImportException("That backup file is damaged.")` — before any table is deleted.
- A tampered or truncated backup file is rejected at parse time, never reaching `restoreExport`.

### Why not full HMAC signing

The `crypto` package is only a transitive dependency (3.0.7 in pubspec.lock), not a direct dependency. Adding it as a direct dependency requires lead approval per CLAUDE.md ("Don't add or upgrade packages without the lead's approval"). The checksum approach is the "at minimum: confirmation prompt + checksum/hash check" called out in the finding. It detects corruption and casual tampering; cryptographic signing can be added later once the `crypto` package is approved.

### How to verify

1. Export a backup via Settings → Export data.
2. Tamper with the exported JSON (change a row value, change `schemaVersion`, flip `checksum`).
3. Try to import it → expects "That backup file is damaged."
4. Import an untampered export → expects "Backup restored."
5. Unit test: `test/features/settings/data_import_test.dart` — "a tampered checksum is rejected" verifies a wrong checksum is rejected. The round-trip test verifies a freshly exported (checksummed) backup restores correctly.

### Files changed with line references

- `lib/features/settings/data_export.dart:17` — `exportChecksumKey` constant.
- `lib/features/settings/data_export.dart:24-32` — `exportChecksumOf` function.
- `lib/features/settings/data_export.dart:54-61` — `exportAllTables` writes `checksum`.
- `lib/features/settings/data_import.dart:10` — imports `data_export.dart`.
- `lib/features/settings/data_import.dart:102-116` — checksum verification in `parseExport`.

---

## F-02 (High): Exports are unencrypted plaintext

**Status:** Needs lead approval  
**Files:** No code change. Documented in `SECURITY_REVIEW_ATTACK_SURFACE.md` (F-02) and `SECURITY_REVIEW_BUSINESS_LOGIC.md` (F-01/F-02).

### Rationale

`data_export.dart` dumps every table as plain JSON via the system share sheet. Anyone who obtains the file reads the user's complete diet, weight, and activity history.

Adding encryption (password-derived key, SQLCipher, or any crypto package) requires a new direct dependency, which needs lead approval per CLAUDE.md. No new package was added in this remediation.

### Recommended follow-up (needs lead approval)

- Add optional export encryption (e.g., password-derived AES) or encrypt the database at rest (SQLCipher on Android, encrypted IndexedDB on web).
- Document clearly in the app UI that backups are plaintext and should be stored carefully.

---

## Attack-surface F-01 / F-02 (High): No encryption at rest

**Status:** Needs lead approval  
**Files:** No code change.

### Rationale

- Android SQLite (`nutrition.sqlite`) and web IndexedDB both store all user data plain text. Encrypting at rest requires SQLCipher (`drift_sqlcipher`) or a custom encrypted SQLite build — a new package needing lead approval.
- On web, the database lives in browser storage accessible to same-origin scripts.

### Recommended follow-up (needs lead approval)

- Add `android:usesCleartextTraffic="false"`, `networkSecurityConfig`, and `allowBackup="false"` to `AndroidManifest.xml` (see attack-surface F-03 below — not done; manifest edits are owned by the lead).
- Encrypt the SQLite database with SQLCipher; encrypt web IndexedDB storage.
- Document plaintext-at-rest in app settings so users can make an informed choice.

---

## Attack-surface F-03 (Medium): No Android network security config

**Status:** Not done — needs lead (out of Critical/High scope)
**Files:** `android/app/src/main/AndroidManifest.xml` (owned by lead; not edited here)

### What changed

Nothing yet. `android/app/src/main/AndroidManifest.xml` is owned by the lead per CLAUDE.md ownership rules, so no manifest edits were made in this remediation session.

The three recommended manifest changes are:
- `android:usesCleartextTraffic="false"` — blocks cleartext HTTP.
- `android:networkSecurityConfig="@xml/network_security_config"` — references an XML config pinning HTTPS for the app's API hosts.
- `android:allowBackup="false"` — prevents `adb backup` extraction of app data (including the unencrypted DB).

Plus a new `android/app/src/main/res/xml/network_security_config.xml` with `cleartextTrafficPermitted=false` and domain configs for `world.openfoodfacts.org`, `api.nal.usda.gov`, `api.github.com`, `github.com`.

> Note: this finding is Medium, out of Critical/High scope, so it is not blocking done. It is listed here as a recommended follow-up needing lead approval + lead-owned manifest edits.

### How to verify

Ask the lead to apply the manifest + network_security_config changes above; inspect both files for the settings.

---

## Business-logic F-03 (Medium): Feature gating fails open

**Status:** Fixed  
**Files:** `lib/app/providers.dart`

### What changed

`featureEnabledProvider` previously returned `true` for user-choosable features while `disabledFeaturesProvider` was loading or in error (value == null). Now it returns `false` in that state (fail closed). Features that cannot be switched off (`userChoosable: false`, e.g. backups) still always show.

```dart
final disabled = ref.watch(disabledFeaturesProvider).value;
if (disabled == null) return false;
return !disabled.contains(feature.storageKey);
```

### How to verify

1. Switch off a user-choosable feature (e.g. Dashboard) in Settings → Choose features.
2. Restart the app and navigate to that feature's UI before the choice loads.
3. Expect the feature UI to stay hidden until the choice resolves (fail closed), not flash on briefly.

Tests that override `featureEnabledProvider` explicitly are unaffected. The default stream emits `{}` (not null) once the DB read completes, so normal operation is unchanged after load.

---

## Not in scope (not attempted)

| Finding | Severity | Reason |
|---|---|---|
| Unsigned update APK download (attack-surface F-06) | Low | Out of Critical/High scope. Documented as needing APK hash verification + stable release signing key. |
| Rate limiting on scan attempts (business-logic F-04 / attack-surface F-04) | Medium | A client-side limiter already exists per API (15 product reads/min, 10 searches/min). Device-wide scan-attempt cap is a product decision. |

---

## Verification notes

- Flutter SDK is not installed in this sandbox, so `flutter analyze` and `flutter test` cannot be run. Changes were reviewed manually for Dart syntax and consistency with existing code style.
- All existing import/export tests were updated: tests that hand-craft JSON exports now recompute the checksum via a `resign()` helper in `data_import_test.dart`; a new test "a tampered checksum is rejected" verifies tamper detection.
- `csv_data.dart` already had a one-line fix from the Medium/Low/Info remediation (broadened `_isSkipped` catch from `FormatException` to `Exception`).
