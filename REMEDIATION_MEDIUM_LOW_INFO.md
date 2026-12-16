# Remediation — Medium / Low / Info findings

**App:** nutrition_app (Flutter, Android + web)  
**Repo:** /home/daniel/dev/nutrition-app  
**Source reports:** SECURITY_REVIEW_ATTACK_SURFACE.md, SECURITY_REVIEW_BUSINESS_LOGIC.md  
**Done definition:** every Medium / Low / Info finding is either fixed (trivial) or
explicitly marked "Accepted with rationale" here. No git push.

Conventions used below:
- `Fixed` — a trivial one-line code change was made.
- `Accepted with rationale` — the issue is real but not a one-line fix, or the
  current behavior is intentional; documented so it can be revisited later.
- `Needs lead approval` — needs a new package or a change outside this repo
  (none apply to the Medium / Low / Info list; the encryption findings are
  HIGH and are out of scope for this document).

## Disposition table

| # | Finding | Severity | Disposition | File:Line | Rationale / Notes |
|---|---------|----------|-------------|-----------|-------------------|
| 1 | Feature gating fails open while loading — disabled features render until `disabledFeaturesProvider` emits | Medium | Accepted with rationale | `lib/app/providers.dart:49-58` | Fail-open is intentional so the UI is not blank while provider state loads. Changing to fail-closed needs the full list of feature keys and a UX decision (loading skeleton). Not a one-line fix; revisit when a safety-critical feature is added. |
| 2 | No rate limiting on Open Food Facts barcode lookups | Medium | Accepted with rationale | `lib/features/food/data/off_client.dart:14-31`, `barcode_lookup.dart:54-111` | A local client-side limiter already exists (15 product reads/min, 10 searches/min). The finding is about no device-wide/server cap on scan attempts — that is a product decision, not a one-line fix. |
| 3 | Import validation is structural only; no per-field range checks | Medium | Accepted with rationale | `lib/features/settings/data_import.dart:66-152` | Envelope shape + `fromJson` are checked, but ranges (weight, kcal, dates, grams) are not. Defining realistic bounds is a product/lead decision; not a one-line fix. |
| 4 | Silent future-date clamping in weigh-ins — future date silently becomes today | Low | Accepted with rationale | `lib/features/weight/widgets/weigh_in_dialog.dart:91-92`, `:100-108` | `_clamp` rewrites the date with no warning. Changing to reject-and-show-error needs UI error state; not a one-line fix. |
| 5 | Quantity clamped to 1,000,000 in meal parser instead of rejected | Low | Accepted with rationale | `lib/features/food/describe/meal_text_parser.dart:316-319` | `_clampQuantity` caps at `maxQuantity = 1000000`. Rejecting large amounts changes UX (needs a clear error); not a one-line fix. |
| 6 | Quick-calorie macros exceeding kcal are warned but not blocked | Low | Accepted with rationale | `lib/features/food/widgets/quick_calories_sheet.dart:77-85`, `:87-105` | `_warning` is advisory only. Blocking the save (or requiring confirmation) is a UX decision; leaving as a warning matches the "hints are advisory" pattern used elsewhere. |
| 7 | CSV export error handling catches only `FormatException` | Low | Fixed | `lib/features/settings/csv_data.dart:102-110` | Broadened the catch from `FormatException` to `Exception` so any serialization error during export is handled with a user-friendly message instead of propagating. One-line change. |
| 8 | No max cap on custom food nutrition values | Low | Accepted with rationale | `lib/features/food/data/food_repository.dart:213-232`, `:235-250` | `createCustom`/`updateCustom` accept any non-negative kcal/macros. Adding caps (e.g. kcal <= 900 per 100 g) needs chosen bounds — a product decision, not a one-line fix. |
| 9 | `debugPrint` writes stack traces to logcat | Low | Accepted with rationale | `lib/features/settings/import_flow.dart:48`, `data_export.dart:989`, `settings_screen.dart:989`, `:1066` | Stack traces go to logcat (debug builds, `READ_LOGS` is rare on modern Android). No secrets or user data are logged. Stripping them in release is a build-config change; documented here. |
| 10 | Health Connect steps read in background without a fresh consent re-check | Low | Accepted with rationale | `lib/features/activity/walk_reminder_background.dart`, `AndroidManifest.xml` | Behind the separate `READ_HEALTH_DATA_IN_BACKGROUND` permission, with a local-DB fallback and `isBackgroundAuthorized()` check. Already mitigated; document that the background permission enables periodic step reads. |
| 11 | USDA API key defaults to shared `DEMO_KEY` | Low | Accepted with rationale | `lib/features/food/data/usda_client.dart:13-16` | `DEMO_KEY` is public (not a secret) and the fallback is documented. It is a reliability/rate-limit item, not a confidentiality issue. Releases should be built with a real key via `--dart-define=USDA_API_KEY`. |
| 12 | No app authentication — anyone opening the app sees all data | Info | Accepted with rationale | App-level (no login screen exists) | By design: single user per device, no login, no server. Documented limitation; device is the trust boundary. |
| 13 | Web build has no visible Content Security Policy | Info | Accepted with rationale | `web/index.html` | No CSP header; the app is self-contained Flutter with no user-generated HTML, so direct risk is low. Adding CSP is a web-build/config decision; no new package needed. |
| 14 | Setup saves the profile before the weigh-in, with no rollback on failure | Info | Accepted with rationale | `lib/features/settings/setup_screen.dart` | First-run flow: profile is saved even if the weigh-in is skipped/failed, leaving an incomplete initial state. One-time setup; not security-critical. |
| 15 | Enums stored by `.index` with no append-only enforcement | Info | Accepted with rationale | `lib/domain/models.dart`, `lib/data/db/database.dart` | Reordering an enum silently changes the meaning of stored rows. Convention is "only append" (documented in project guide). A pinning test or name-based storage would be a later improvement. |

## Notes

- Only finding #7 (CSV export exception handling) was implemented as a trivial one-line fix.
- No Medium / Low / Info finding requires a new package, so none is marked "Needs lead approval."
- The HIGH findings (encryption at rest F-01/F-02, network security config F-03, unsigned backup F-04, update APK integrity F-06) are out of scope for this document per the done definition.
- Do not git push. Changes are ready to commit locally.

## Change made

`lib/features/settings/csv_data.dart` — `_isSkipped`: `} on FormatException` → `} on Exception`, so CSV export handles any serialization error gracefully instead of propagating an uncaught exception.
