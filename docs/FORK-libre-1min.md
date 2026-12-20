# LoopFollow test branch `libre-1min-display` (DIAforMary/LoopFollow)

> Personal test version, written with Claude (AI) and marked as such in every commit.
> Not meant for a pull request to loopandlearn/LoopFollow.

## What it does

When the DIAforMary/Trio test branch uploads Libre 3 minute readings to Nightscout
(marked with `device: "Trio-LibreLoop-1min"`), the main BG display (top left of the
main screen) shows:

```
       118  ↗              ← newest (minute) reading, big, with its trend arrow
     #3 (+2) →             ← position in the 5-min cycle, change from the previous reading + arrow
    next in 23 s           ← seconds to the next minute reading
  ─────────────────        ← thin separation line
  5-min 112 (+6) ↗         ← last 5-minute reading (Trio's own entry), total change since it + arrow
  next 5-min in 2:13       ← countdown to the next 5-minute reading
```

Same style as the DIAforMary/Trio glucose bubble "Minute value with 5-min footnote".

- The arrow next to the big value is the reading's own trend arrow (Trio/LibreLoop:
  ↑ rising quickly, ↗ rising, → stable, ↘ falling, ↓ falling quickly). If the sensor
  could not determine a trend, no arrow is shown (instead of a "-" that could be read as
  a minus sign).
- The arrows after the brackets show how fast that change was, with Nightscout's trend
  thresholds per minute: > 3 mg/dL/min ↑↑, > 2 ↑, > 1 ↗, −1 … 1 →, < −1 ↘, < −2 ↓, < −3 ↓↓.
- All arrows use LoopFollow's glyphs; the diagonal arrows are forced to text style so iOS
  never draws them as coloured emoji.
- **#1 … #4** = minute readings after a 5-minute reading, **#5** = the 5-minute reading
  itself. The bracket shows the change from the previous reading, `(--)` if that one is
  not 30 s … 3 min older.
- **5-min 112 (+6)**: last 5-minute value and the total change from it to the newest
  reading.
- Countdowns: next minute reading = newest reading + 60 s; next 5-minute reading = last
  5-minute reading + 5 min. "next due" when the time has passed.
- While fresh minute readings arrive, LoopFollow fetches new data about every minute
  (instead of about every 5 minutes) so the display keeps up. With a live Nightscout
  connection (websocket) LoopFollow's own timing rules apply as before.
- Colours follow LoopFollow's "Color BG Text" setting and thresholds.

## When it is active, and when not

The new display appears only if **all** of these are true:

- a minute reading (`device == "Trio-LibreLoop-1min"`) is younger than 15 minutes,
- at least two 5-minute readings (entries without that marker) exist,
- the last 5-minute reading is younger than 15 minutes,
- the chart is not being scrubbed (retro view keeps the original display).

Otherwise LoopFollow shows its **original display, unchanged**. With original Trio,
Dexcom Share or any other uploader, no entry carries the marker, so nothing changes.

## What it does not change

Alarms, the app badge, Live Activity, the contact image, the graph, statistics,
staleness logic, Apple Watch and widgets work exactly as in LoopFollow `main`: they keep
using all readings as before. The only behavioural change outside the display is the
faster fetch interval (about every minute) while minute readings arrive.

## Changed files

| File | Change |
|---|---|
| `RemoteShared/ShareClientExtension.swift` | `ShareGlucoseData` reads the optional Nightscout `device` field; `isMinuteReading` |
| `LoopFollow/Controllers/Nightscout/BGData.swift` | Keeps `device` in the graph data; builds the display values (`makeMinuteReadingDisplay`); fetches about every minute while fresh minute readings arrive |
| `LoopFollow/Storage/Observable.swift` | `MinuteReadingDisplay` and `minuteReadingDisplay` observable |
| `LoopFollow/ViewControllers/BGDisplayView.swift` | Alternative header while minute readings arrive |
| `.github/workflows/build_LoopFollow.yml` | Branch builds sync from upstream `main` |

## Building

- `main` stays plain loopandlearn/LoopFollow and is synced and built by the scheduled
  workflow as before.
- Test build: **Actions → "4. Build LoopFollow" → Run workflow → Branch
  `libre-1min-display`**. The build first merges the newest loopandlearn/LoopFollow
  `main` into the branch, then builds and uploads to TestFlight.
- Same App ID as your normal LoopFollow; switch between builds in TestFlight
  (turn off Automatic Updates while testing).

## Insulin suspend (remote) and automatic insulin suspend

(Called "insulin pause" until 1 Dec 2026; command names unchanged.)
Needs the DIAforMary/Trio test branch (1 Dec 2026 or newer).

- **Remote → Insulin Suspend**: choose 15/30/45/60/90/120 min → "Insulin Suspend" →
  confirm, or "Resume Insulin Now".
- The **"Insulin Suspend" button** in the Remote menu gets the **green frame** (like
  Overrides / Temp Target) while an insulin suspend runs, manual or automatic (same
  detection as the red bar below).
- Sends `insulin_pause` (with `duration`) or `cancel_insulin_pause` through the existing
  encrypted Trio remote channel (same shared secret and APNs setup as bolus, meal,
  overrides). Trio confirms with a return notification ("Insulin suspended until 21:40").
- Trio suspends the pump and resumes it automatically when the time is up (max. 2 h).
  The suspend shows as basal 0 in LoopFollow's graph and as a Nightscout note.
- Original Trio rejects these commands, nothing happens there.
- **Automatic insulin suspend** (Trio test branch, off by default): Trio suspends insulin
  when two minute readings in a row are at or below 80 mg/dL (limit and an optional IOB minimum, default off, set in Trio),
  **until the first reading at or above the same limit (≥ 80 mg/dL)** (no fixed time; after 30 min without readings
  Trio resumes). On the Insulin Suspend screen: **"Turn Automatic Suspend Off" / "On"**
  sends `set_auto_insulin_pause` (`enabled` true/false); Trio confirms the new state. The
  screen shows what this phone last sent. A running suspend is ended with "Resume Insulin
  Now".

### Red insulin suspend bar

While a **manual** insulin suspend runs (started in Trio or from LoopFollow, or the pump
suspended in its own menu), LoopFollow shows a **red bar "Manual insulin suspend · since
14:05 · until 14:35"** at the top of the main screen. Source: Trio's notes `Insulin suspend
started (…): 30 min, until …` and `Insulin suspend changed (…): 45 min, until …` (end =
note time + minutes), ended by `Insulin suspend ended …`, a `PumpResume` note, or 2 min after
the end time; and the pump's `PumpSuspend` note without a later resume (then without "until").
See `ManualInsulinSuspend.swift`.

Since 4 Dec 2026 a manual suspend also gets a **red band "Manual insulin suspend"** in the
chart (same strip as the automatic one; tapping it shows e.g. "30 min, until 14:35 (in
Trio)"), also for past suspends and for suspends in the pump menu ("suspended on the pump").
The pump's own suspend entries of Trio's suspends are not drawn a second time. Trio's old
"Automatic insulin suspend paused: manual bolus …" notes (Trio build 75 only) are no longer
shown as grey dots. Tests: `Tests/ManualInsulinSuspendTests.swift`, run by the workflow
"zz Check insulin suspend (compile + tests)".

**Basal changes (6 Dec 2026).** Changing the basal rate settings or setting a temp basal makes
the pump suspend and resume within seconds (`PumpSuspend` + `PumpResume`). Such a brief pump
suspend (under 3 min, `PumpSuspension.briefLimit`) without a Trio insulin suspend note shows
no grey dots, no red bar and no red band. A real suspend in the pump menu shows the bar once it
has lasted 3 min; Trio's own manual and automatic suspends are unchanged. Tests:
`Tests/BriefPumpSuspendTests.swift`.

While Trio's automatic insulin suspend runs, LoopFollow shows instead

- a **red bar "Automatic insulin suspend · since 14:05"** at the top of the main screen
  (above the glucose value; hidden while scrubbing the chart), and
- a **red band labelled "Automatic insulin suspend"** in the chart, just below the
  override strip (shown regardless of the "other treatments" setting); tapping it shows
  the reason (e.g. "76 mg/dL, IOB 1.4 U").

Source: Trio's Nightscout notes `Automatic insulin suspend started: …` and
`Automatic insulin suspend ended: …`. If the end note is missing, the suspend also counts
as ended at Trio's next `PumpResume` note, the next temp basal (Trio sets none while the
pump is suspended) or after 12 h. The bar appears or disappears with the next treatments
download (usually within a few minutes).

**Lock screen (25 Dec 2026).** Trio enacts nothing while the pump is suspended, so after
15 minutes the Live Activity shows its red Not Looping card, also during an automatic
insulin suspend. The card then reads **"Automatic Insulin Suspend below 74 - Not Looping"**
(74 = current glucose, in the display unit). In every other case it stays "Not Looping".
The Dynamic Island and the Apple Watch are unchanged. An activity that LF Hub updates keeps
"Not Looping", because the hub does not send the suspend state. Tests:
`Tests/NotLoopingTitleTests.swift`.

Files: `LoopFollow/Remote/TRC/InsulinPauseView.swift` (new),
`LoopFollow/Remote/TRC/PushNotificationManager.swift` (3 send functions),
`LoopFollow/Remote/TRC/TrioRemoteControlView.swift` (1 button),
`RemoteShared/TRCCommandType.swift` (3 command types),
`LoopFollow/Controllers/Nightscout/Treatments/AutoInsulinSuspend.swift` and
`ManualInsulinSuspend.swift` (new: read the notes), `LoopFollow/Controllers/Nightscout/Treatments.swift` (1 call),
`LoopFollow/Storage/Observable.swift` (2 observables),
`LoopFollow/ViewControllers/BGDisplayView.swift` (red bar),
`LoopFollow/Charts/BGChartModel.swift`, `BGChartView.swift` (red band, own band color),
`Shared/GlucoseSnapshot.swift` (`isAutoInsulinSuspended`, `notLoopingTitle`), `LoopFollow/LiveActivity/APNSClient.swift`,
`GlucoseSnapshotBuilder.swift`, `StorageCurrentGlucoseStateProvider.swift` (1 value each) and
`LoopFollowLAExtension/LoopFollowLiveActivity.swift` (title of the lock screen card).

## Change history

| Date | Commit | Change |
|---|---|---|
| 12 Nov 2026 | `aa6961d` | First version: 5-minute value big, minute reading below; branch builds sync from upstream `main` |
| 12 Nov 2026 | `b80650e` | Minute reading big, deviations with arrows, countdowns, fetch about every minute |
| 12 Nov 2026 | `addcc3c` | "Xth reading" and "next in X s" on two separate lines |
| 12 Nov 2026 | `4be6c07` | Display in Trio bubble style (`#3 (+2) →`, `5-min 112 (+6) ↗`), split below the thin line kept, arrows kept |
| 1 Dec 2026 | `cc7845a` | Renamed to "insulin suspend"; red "Automatic insulin suspend" bar on the main screen and red band in the chart (TestFlight 8.0.0 (38)) |
| 2 Dec 2026 | – | Texts: automatic suspend starts at ≤ 80 mg/dL and ends at the first reading ≥ 80 mg/dL (Trio rule change); Trio's settings moved to Settings → Algorithm → Insulin Suspend; green frame on the "Insulin Suspend" remote button while a suspend runs; red bar also for a manual suspend ("Manual insulin suspend · since … · until …"); texts: IOB minimum is optional (default off in Trio) |
| 9 Dec 2026 | – | Remote → Therapy Settings → Basic Therapy: Basal Rates + Insulin Sensitivities, Carb Ratios, Glucose Targets; tests |
| 8 Dec 2026 | – | Remote → Therapy Settings: separate menu with Basal Rates and Trio's Settings → Algorithm (39 settings); tests |
| 8 Dec 2026 | – | Remote → Basal Rates: edit Trio's basal rates and send them (`set_basal_schedule`); tests |
| 6 Dec 2026 | – | No grey dot / red bar / red band for the pump's brief suspend while changing basal settings or temp basal (no insulin suspend running); tests |
| 4 Dec 2026 | – | Red chart band also for manual suspends (incl. history and pump-menu suspends); Trio's "…paused: manual bolus" notes hidden; tests + check workflow |
| 25 Dec 2026 | – | Lock screen: the red Not Looping card names a running automatic insulin suspend with the current glucose; tests |
| 29 Dec 2026 | – | Rebased onto LoopFollow 9.1.0 (see "Update to LoopFollow 9.1.0") |
| 25 Dec 2026 | – | Fork code formatted with LoopFollow's SwiftFormat settings (25 places, no change in behavior); Lint must be green before integrating |
| 30 Nov 2026 | `fc34d04` | Switch Trio's automatic insulin pause on/off |
| 30 Nov 2026 | `0174f5e` | Remote insulin pause (Insulin Pause screen, 2 command types) |
| 12 Nov 2026 | `3fc7e5c` | Consistent arrows: all trend directions incl. TripleUp/TripleDown, diagonals forced to text style, no "-" when the trend is unknown |

All commits are authored by Claude (AI) on behalf of DIAforMary.


## Basal rates to Trio (8 Dec 2026)

Remote → **Therapy Settings → Basal Rates** edits Trio's basal rates and sends them with `set_basal_schedule`
(needs the DIAforMary/Trio test build and "Allow basal rate changes from LoopFollow" switched on
in Trio). The editor starts from the rates in the Nightscout profile Trio uploaded; rows in
half-hour steps, 0.05 U/h steps, add/delete rows, total per day, confirmation listing the
changes. LoopFollow sends a fingerprint of the rates it started from; Trio refuses the change
if its rates changed meanwhile, checks the rates (incl. Max Basal), sends them to the pump and
confirms.

Code: `Remote/TRC/BasalRatesView.swift`, `Remote/TRC/RemoteBasalSchedule.swift`; command type and
payload fields in `RemoteShared/TRCCommandType.swift` / `RemoteShared/PushMessage.swift`.
Tests: `Tests/RemoteBasalScheduleTests.swift` (shared fingerprint test vectors with Trio).


## Therapy Settings menu: algorithm settings to Trio (8 Dec 2026)

Remote → **Therapy Settings** is a separate menu with Basal Rates (above) and the five sections
of Trio's Settings → Algorithm: Autosens, Super Micro Bolus (SMB), Dynamic Settings, Target
Behavior, Additionals (39 settings incl. DIA). Current values and their fingerprint come from
the Nightscout profile the DIAforMary/Trio test build uploads (`trioAlgorithmSettings`,
`trioAlgorithmFingerprint`). Switches and steppers within Trio's ranges and steps; changed
values in orange; confirmation lists old → new; only changed values are sent
(`set_algorithm_settings`). Trio needs "Allow algorithm setting changes from LoopFollow".

Code: `Remote/TRC/TherapySettingsRemoteView.swift`, `Remote/TRC/RemoteAlgorithmSettings.swift`;
profile fields in `Controllers/Nightscout/NSProfile.swift` / `ProfileManager.swift`.
Tests: `Tests/RemoteAlgorithmSettingsTests.swift`.


## Basic Therapy: ISF, carb ratios, glucose targets (9 Dec 2026)

Remote → Therapy Settings → **Basic Therapy** groups Trio's Settings → Therapy (without Units and
Limits): Basal Rates, **Insulin Sensitivities**, **Carb Ratios**, **Glucose Targets**. The three
new editors work like the basal editor (half-hour rows, steps of Trio's editors, add/delete,
orange = changed, confirmation old → new) and send `set_therapy_schedule`. Values and
fingerprints come from the Nightscout profile Trio uploads (`trioTherapySchedules`, always mg/dL);
glucose values are shown in mmol/L when LoopFollow is set to mmol/L.

Code: `Remote/TRC/BasicTherapyView.swift`, `Remote/TRC/RemoteTherapySchedule.swift`.
Tests: `Tests/RemoteTherapyScheduleTests.swift`.

## Pump site change (11 Dec 2026)

- `PumpSiteChange` (`Controllers/Nightscout/Treatments/PumpSiteChange.swift`) reads Trio's notes `Pump site change started` / `Pump site change ended: …`. A "Site Change" treatment also ends a running change. Without an end note, the change ends after 12 h.
- While a change runs: yellow "Pump site change · since …" bar on the main screen (before the red suspend bars), and a yellow band in the chart's suspend strip. The start/end notes are not drawn as note dots.
- Pump suspends that start from 10 min before the change until its end belong to the pod change. They no longer produce the red "Manual insulin suspend" bar or band.
- Tests: `PumpSiteChangeTests`.

## Meal name (11 Dec 2026)

- Remote → Meal has an optional "Meal name" field. It is sent as `meal_name` (trimmed, one line, max. 48 characters), and Trio stores it as `📡 <name>`.
- The Treatments list shows the name after the subtitle (`Carbs • Pizza`); the chart's carb pill shows it as an extra line. Trio's `📡` marker is hidden. A Loop carb entry's food type is shown the same way.
- Tests: `MealNameTests`.

### Meal name on the main chart (11 Dec 2026, evening)

The meal name is shown on a second line under the carb label above the dot ("40 3h" / "Pizza"). It is cut at 14 characters with "…"; the full name is in the tap pill. It can be switched off in Settings → Graph → Treatments → "Show Meal Name" (on by default; needs "Show Carb/Bolus Values"). Tests are in `MealNameTests`.

## Automatic insulin suspend limit (12 Dec 2026)

Remote → Insulin Suspend → Automatic Insulin Suspend:
- shows Trio's state from its Nightscout profile ("On · ≤ 80 mg/dL", or "… now (by time of day)");
- "Limit" (60–140 mg/dL) + "Send Limit" (hidden while a schedule is set);
- "Limit by Time of Day" editor (half-hour rows, Send to Trio, "Use One Limit All Day").

Sent as `set_auto_insulin_pause` with `auto_threshold` / `auto_threshold_schedule` (`RemoteAutoSuspendLimit.swift`). Tests: `AutoSuspendLimitTests`.

### Fix: sent limit schedule looked unsaved (12 Dec 2026)

LoopFollow loads Trio's profile only every 10–30 min, so after "Send to Trio" the screen showed the old limits. Now:
- the sent values are shown at once ("Sent at 08:10 – waiting for Trio to confirm", max. 15 min, then a warning);
- the profile is reloaded 20 s, 75 s and 3 min after sending;
- the editor is a sheet with one alert instead of two.

Logic: `RemoteAutoSuspendLimit.Editor`, `Pending`, `displayState` (tests: `AutoSuspendLimitEditorTests`).

## Update to LoopFollow 9.0.0 (12 Dec 2026)

`main` (= loopandlearn/LoopFollow 9.0.0, 83 commits) merged into the test branch via fork PR #4. Conflicts were resolved by keeping both sides:

| File | Upstream 9.0.0 | Fork, kept |
|---|---|---|
| `TRCCommandType.swift` | profile commands (switch/save/delete profile, scheduled switches) | insulin suspend, auto suspend, basal/algorithm/therapy commands |
| `PushMessage.swift` | `knownThroughID`, profile fields | fork payload fields (incl. `meal_name`, auto suspend limit) |
| `PushNotificationManager.swift` | `mealPayload` / `bolusPayload` with command id + `knownThroughID` | `mealName` added to `mealPayload`; all fork send functions |
| `MealView.swift` | `origin:` parameter | meal name field |
| `TrioRemoteControlView.swift` | "Profiles" button (when Trio supports it) | "Insulin Suspend", "Therapy Settings" buttons |
| `NSProfile.swift` | custom lenient `init(from:)`, new fields | fork profile fields, now decoded in that init |
| `ProfileManager.swift` | `therapyProfiles` (was `loopProfiles`) | reset of fork fields |

## Update to LoopFollow 9.1.0 (29 Dec 2026)

All fork commits rebased onto `main` = loopandlearn/LoopFollow 9.1.0 (`d17ae39`). One conflict,
resolved in "Feature: Libre 3 minute readings on the main display" by keeping both sides:

| File | Upstream 9.1.0 | Fork, kept |
|---|---|---|
| `RemoteShared/ShareClientExtension.swift` | `source` (where an LF Hub reading was fetched) | `device`, `isMinuteReading` |

The check workflow also runs the original's `HubBGSourceTests`, which cover that file.

## Basal rate change: no red bar, "Basal rate change" dot, BG in pop-ups (13 Dec 2026)

`BasalRateChange` (`Controllers/Nightscout/Treatments/BasalRateChange.swift`) treats `PumpSuspend`/`PumpResume` notes as a basal rate change when:
- they lie from 2 min before to 10 min after Trio's "Basal rate change" note;
- a suspend and a resume are within 3 min of each other (also when notes arrive twice);
- a suspend still has no resume and is younger than 10 min.

Such notes:
- give no red "Manual insulin suspend" bar or band;
- give one grey dot "Basal rate change" (Trio's note text, or found from the pump notes for older Trio builds).

A real pump-menu suspend without a resume now shows red after 10 min instead of 3.

Grey dots:
- remaining pump notes read "Pump suspended" / "Pump resumed";
- every grey-dot pop-up (notes, suspend/resume, sensor start, CGM state) shows "BG …" for that moment.

BG pop-up:
- shows the change since the previous reading ("+2 in 1 min");
- minute readings are marked "BG · 1-min", otherwise the same lines as 5-minute readings.

Tests: `BasalRateChangeTests`.

## Rebase workflow and branch structure: one commit per feature (since 20 Dec 2026)

**Working instruction for all changes on `libre-1min-display` (Trio and LoopFollow).**

### Structure

```
original main (nightscout/Trio or loopandlearn/LoopFollow, unchanged)
 └─ Fork CI: check workflow and build settings for the test branch   (.github only)
 └─ Fork docs: docs/FORK-libre-1min.md                               (docs only)
 └─ Feature: <feature 1>                                             (code + tests)
 └─ Feature: <feature 2>
 └─ …                                                                (oldest feature first)
```

- **Exactly one commit per feature**, title `Feature: <name>`. It contains the feature's code and
  its tests. Its message has a short summary and a "Squashed from" list of the development commits.
- Workflow changes go **only** into "Fork CI", documentation **only** into "Fork docs".
- **No merge commits, no separate fix or adaptation commits** on the test branch.
- `main` is never changed (it stays identical to the original). Old states are kept as branches
  `backup/libre-1min-display-<date>`.

### Working steps

1. **Develop:** branch `feature/<name>` or `fix/<name>` from `libre-1min-display`. Any number of
   commits while trying things out.
2. **PR** into `libre-1min-display`; both checks must be green before anything is integrated:
   the check workflow (compile + all fork tests) and, in LoopFollow, **Lint** (SwiftFormat with
   LoopFollow's settings). Run SwiftFormat 0.56.1 before pushing.
3. **Integrate** (instead of a normal merge):
   - **new feature:** all its commits are squashed into one new commit `Feature: <name>` at the end;
   - **change to an existing feature** (fix, extension, limit, text): squashed **into that
     feature's commit** (fixup + autosquash);
   - parts in `.github/` go into "Fork CI", parts in `docs/` into "Fork docs".
   The rewritten branch is pushed as `rebase/libre-1min-display`. The check workflow runs there.
   The code must be identical to the tested PR state.
4. **Switch:** backup branch of the old state, then the test branch is moved to the rewritten
   state (forced update of **this branch only**). The PR is closed with a link to the feature
   commit.
5. **Build** "4. Build …" on `libre-1min-display` → TestFlight.

### New original release

1. "Sync fork" on `main`.
2. Rebase the CI, docs and feature commits onto the new original `main`, commit by commit.
   Changes needed for the new version (renamed APIs, new parameters, new runner) go **into the
   feature commit they belong to** (no separate adaptation commit).
3. Steps 3–5 above: check, backup, switch, build.

A build of the test branch never merges the original `main` in. Its summary shows how many
original commits are waiting for a rebase.

### Features on the test branch

| # | Feature commit | What |
|---|---|---|
| 1 | Feature: Libre 3 minute readings on the main display | Minute value big, #n with change, countdowns |
| 2 | Feature: Insulin suspend: remote control, red bars and chart bands | Remote > Insulin Suspend, red bars/bands, no red bar for brief basal suspends, suspend named on the lock screen |
| 3 | Feature: Remote therapy settings | Basic Therapy + Trio's algorithm settings |
| 4 | Feature: Yellow pump site change bar and band | Pod change shown in yellow, not as manual suspend |
| 5 | Feature: Meal name for remote meals, Treatments list and chart | Meal name field, list, chart label |
| 6 | Feature: Automatic insulin suspend limit (fixed or by time of day) from LoopFollow | Send Limit, Limit by Time of Day |
| 7 | Feature: Basal rate change dot, BG in grey-dot pop-ups, BG pop-up with change | Grey 'Basal rate change' dot, BG in pop-ups |

Keep this list current: a new feature adds a row, a removed feature removes its row.
