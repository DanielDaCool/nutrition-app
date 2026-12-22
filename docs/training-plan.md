# Plan v2: training inside the nutrition app (approved 2026-12-21)

Replaces plan v1 (the separate web app). The work happens in `DanielDaCool/nutrition-app`, on feature branches, following that repo's `CLAUDE.md`.

## 1. Goal

One Android app, renamed **Health**, that covers food, weight, steps, lifting and running. Training goal: better general fitness in the 15 weeks before the army (until 2027-04-10), injury-free. It shows today's workout, reminds you, puts the plan in your calendar, and tracks progress. Free, no server.

## 2. Done definition

1. The removed features are gone, and the app still builds, analyzes clean and passes all tests.
2. The bottom bar has 4 tabs: **Today · Training · Progress · Settings**. The name under the icon is "Health".
3. Settings → Connect Strava logs you in. Runs (Garmin) and lifts (Hevy) appear on their own: when the app opens, and in the background about every hour.
4. Today shows a card with today's session that is marked done once a matching activity arrives.
5. Training shows the week: planned vs. done, km vs. target, phase and week number.
6. Progress has weight plus the existing nutrition charts, and 5 new ones: weekly running km, easy-run pace vs. heart rate, time in heart-rate zones, estimated 1-rep max per main lift, and weekly lifting volume. Plus a 3 km time trial chart once there's a trial.
7. There's a notification at 07:00 with today's session, and the next 8 weeks of sessions are in a phone calendar you pick (e.g. your Google calendar).
8. Training is hidden in the web build (`androidOnly`).
9. You can change the week in a few taps: the regular week (permanently) or one session (this week only). The calendar and notifications update on their own. Plan style (Easy only / Easy + one faster) and end date are settings.

## 3. Removals (your choices)

| Remove | Code deleted | What stays (because of repo rules) |
|---|---|---|
| Recipes tab | `lib/features/recipes/**`, bundled catalog, tests | `AppFeature.recipes` enum value (the rules say never remove one), retired: never shown |
| Saved meals | Save / Saved tab / log a recipe serving | `SavedMeals` / `SavedMealItems` tables kept, so there's no schema change and old backups still import. Enum value retired |
| Yesterday check | The prompt on Today | Enum value retired. "Close the day" stays |
| Walk reminder | Setting, background check, notification | Enum value retired. Already-registered background jobs are cancelled on upgrade |
| CSV export | The Settings row + `csv_export.dart` | Enum value retired. JSON backup stays |

**Kept:** quick add calories, steps + step goal, manual workout entry, barcode scan, close the day, the calorie engine (unchanged; no per-day targets).

## 4. Navigation

| Tab | Content |
|---|---|
| **Today** | Existing food day + a new **workout card** (session, target, done ✓) |
| **Training** (new) | Week view, phase/week, next sessions, last activities |
| **Progress** | Replaces Weight + Dashboard: weigh-in entry and trend at the top, then the existing charts, then the training charts |
| **Settings** | Existing + a Training section: Strava, calendar, notification time |

## 4a. Changing the plan

Two ways, both on the Training tab:

**1. Edit the regular week** (Training → ✎ Edit week): one row per day, tap to change.

```
Sun  [ Legs            ▾ ]
Mon  [ Shoulders + arms▾ ]
Tue  [ Chest + back    ▾ ]
Wed  [ Long run ▾ ] 18:30
Thu  [ Shoulders + arms▾ ]
Fri  [ Run 2    ▾ ] 17:30
Sat  [ Chest + back    ▾ ]
                 [ Save ]
```

- The options for each day are **Rest**, **Long run**, **Run 2**, or one of your lift names. A day can have a lift + a run. You can rename, add or delete lift names (e.g. "Legs", "Push").
- Run days get a time. Lift days get one too if you want a calendar slot (optional).
- Saving applies from today on. Past weeks and their done ✓ stay as they were.
- Warnings that don't block saving: hard run the day before legs; long run and run 2 on consecutive days; no rest day.

**2. Move one session** (tap a session in the week view): **Move to another day**, **Skip**, or **Swap with another day**. It affects this week only; the regular week stays.

After either change, the next 8 weeks of calendar events and the notifications are rewritten automatically.

Stored as: the regular week in KeyValues (`training.week`), one-week changes in a small `TrainingOverrides` table (part of PR 3's schema change, so there's only one migration).

## 5. Data and sync

```
Garmin ─┐                    (OAuth in browser, token stored securely on phone)
        ├─► Strava ──API──► app: on open + background job about every hour (workmanager)
Hevy ───┘                     │
                              ├─► Drift DB: TrainingActivities, LiftSets (new tables)
                              ├─► phone calendar (writes events)
                              └─► local notification 07:00
```

- **Runs:** Strava activity + heart-rate stream → time in zone, pace vs. heart rate.
- **Lifts:** the Hevy text in the Strava description → exercises, sets, kg × reps → estimated 1-rep max (Epley) and volume.
- Strava gives about 10 requests per sync, far under its limits.
- **New tables** follow the repo's 3-step rule: migration + backup upgrade step + migration tests.
- **New area F (training)** owns `lib/features/training/**` and its tables and KeyValues keys prefixed `training.`.
- **Strava tokens are not in the database**, so they never end up in a backup file.

### Strava: you only

- **Nothing Strava-related ships in the APK or the repo.** The public build has no Client ID and no secret.
- You enter your Strava Client ID + secret **once**, in Settings → Training → Strava. They're stored in Android Keystore (`flutter_secure_storage`), never in the database or backups.
- Without them, the Strava row shows only "Not set up", so friends have nothing to connect to.
- On Strava's side, your API app stays limited to your own account. Only you have its secret, and Strava caps new API apps at a small number of athletes (check the exact current rule in Strava's docs).
- After a phone reset or a new phone, you enter the Client ID + secret again (about 1 minute). Training data comes back with the JSON backup.

## 6. Plan logic

| Sun | Mon | Tue | Wed | Thu | Fri | Sat |
|---|---|---|---|---|---|---|
| Legs | Shoulders + arms | Chest + back | **Long run** 18:30 | Shoulders + arms | **Run 2** 17:30 | Chest + back |

Goal: **better general fitness** before the army, injury-free. No specific test.

- **Dates:** week 1 starts **Sun 2026-12-27**. **Plan end date: Sat 2027-04-10** (editable in Settings) → 15 weeks; week 15 = Sun 2027-04-04 to Sat 2027-04-10.
- **2 runs a week:** Wednesday long run, Friday run 2.

### Plan style (setting, switchable any time)

| Style | Wed: long run | Fri: run 2 |
|---|---|---|
| **Easy only (default)** | Easy (zone 2), distance grows weekly | Easy (zone 2) + 4–6 strides (20 s fast, full recovery) from week 2 |
| Easy + one faster | Same | Same as easy only until week 6. From week 7: intervals (6×400 m → 5×800 m → 4×1 km) alternating weekly with tempo (15–20 min comfortably hard), with a 10–15 min warm-up and cool-down. Lighter weeks and the last week stay easy |

### Volume rules (both styles)
- **Start km** = your actual running km in the last full week before week 1 (from Strava; 10 km if there's no data).
- Weekly km grows **+10% a week**, up to a ceiling of **25 km**.
- **Lighter weeks: 4, 8, 12** → 75% of the previous week. The next week continues from the pre-lighter value.
- **Last week (15)** → 60%, all easy.
- Split: long run ≈ 60% of the week's km, run 2 ≈ 40%. Distances rounded to 0.5 km.
- **Optional 3 km time trial** in place of Friday's run in weeks 3, 8 and 13 (a setting, on by default). It gets its own chart in Progress.
- If the end date changes: week numbers still count from the start date, and the last week is always the lighter all-easy week.
- Heart-rate zones come from Strava (`/athlete/zones`), or from a max heart rate you enter. Easy = zone 2.
- Lifting stays 5 days as it is (Hevy routines). The app only plans and tracks the day, not sets or weights.
- Rules only (pure Dart, unit-tested). No AI.

## 7. New packages (approved 2026-12-21)

| Package | Why | Alternative without it |
|---|---|---|
| `flutter_web_auth_2` | Strava login in the browser, returning to the app | Hand-built redirect handling in the Android manifest plus a platform channel |
| `flutter_secure_storage` | Strava Client ID, secret and tokens in Android Keystore, out of backups | Keys in KeyValues, excluded from export by hand |
| `device_calendar` | Write sessions to a phone calendar | Skip calendar (notification only), or a hand-written platform channel |

Pick the newest versions compatible with Flutter 3.47.5 / Dart 3.13.4, checked on each package's pub.dev page.

## 8. Pull requests (one at a time, each must pass CI)

| # | PR | Label |
|---|---|---|
| 1 | Remove recipes, saved meals, yesterday check, walk reminder, CSV export | design |
| 2 | Rename to "Health" + 4 tabs (Weight + Dashboard → Progress) | design |
| 3 | Strava connect + sync + Hevy text parser + new tables | feature |
| 4 | Plan logic + Training tab + Edit week + move/skip/swap + Today card + notification + calendar | feature |
| 5 | Training charts in Progress | feature |

Commits on feature branches only. Push and PRs only after your OK each time.

## 9. What you'll do

1. Create a Strava API app (strava.com/settings/api). Type the Client ID and secret into the app's Settings yourself. Never into chat, the repo or GitHub secrets.
2. ~~Paste a Hevy description~~ Done: two real samples are in the prompt.
3. After PR 3: install the build, connect Strava, check that your last runs and lifts appear.

## 10. Decisions (bold defaults approved 2026-12-21)

| # | Question | Default |
|---|---|---|
| 1 | Your README says friends run their own copy. The removals also remove these features for them. OK? | **Yes** |
| 2 | First-time setup for friends: start with an empty week, or prefill with your week? | **Prefill with your week** (they change it in Edit week) |
| 3 | Friends (no Strava): should they get the Training tab at all? | **Yes, a simpler version:** plan, Edit week, reminder, calendar. Done ✓ comes from Health Connect workouts they already sync (Hevy and others). No zone or lift-set charts. The alternative is hiding Training entirely unless Strava is set up |
| 4 | Approve the 3 packages in section 7? | **Yes** |

## 11. Not in this plan

Sleep / HRV / resting heart rate, AI coach, Training in the web build, per-day calorie targets, automatic plan adjustment after missed sessions.
