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

## Remote insulin pause

Needs the DIAforMary/Trio test branch (30 Nov 2026 or newer).

- **Remote → Insulin Pause**: choose 15/30/45/60/90/120 min → "Pause Insulin" → confirm,
  or "Resume Insulin Now".
- Sends `insulin_pause` (with `duration`) or `cancel_insulin_pause` through the existing
  encrypted Trio remote channel (same shared secret and APNs setup as bolus, meal,
  overrides). Trio confirms with a return notification ("Insulin paused until 21:40").
- Trio suspends the pump and resumes it automatically when the time is up (max. 2 h).
  The suspend shows as basal 0 in LoopFollow's graph and as a Nightscout note.
- Original Trio rejects these commands, nothing happens there.
- **Automatic insulin pause** (Trio test branch, off by default): Trio pauses insulin for
  30 min when two minute readings in a row are below 80 mg/dL and IOB ≥ 1 U (limits set in
  Trio). On the Insulin Pause screen: **"Turn Automatic Pause Off" / "On"** sends
  `set_auto_insulin_pause` (`enabled` true/false); Trio confirms the new state. The screen
  shows what this phone last sent. A running pause is ended with "Resume Insulin Now".

Files: `LoopFollow/Remote/TRC/InsulinPauseView.swift` (new),
`LoopFollow/Remote/TRC/PushNotificationManager.swift` (2 send functions),
`LoopFollow/Remote/TRC/TrioRemoteControlView.swift` (1 button),
`RemoteShared/TRCCommandType.swift` (2 command types).

## Change history

| Date | Commit | Change |
|---|---|---|
| 12 Nov 2026 | `aa6961d` | First version: 5-minute value big, minute reading below; branch builds sync from upstream `main` |
| 12 Nov 2026 | `b80650e` | Minute reading big, deviations with arrows, countdowns, fetch about every minute |
| 12 Nov 2026 | `addcc3c` | "Xth reading" and "next in X s" on two separate lines |
| 12 Nov 2026 | `4be6c07` | Display in Trio bubble style (`#3 (+2) →`, `5-min 112 (+6) ↗`), split below the thin line kept, arrows kept |
| 30 Nov 2026 | `fc34d04` | Switch Trio's automatic insulin pause on/off |
| 30 Nov 2026 | `0174f5e` | Remote insulin pause (Insulin Pause screen, 2 command types) |
| 12 Nov 2026 | `3fc7e5c` | Consistent arrows: all trend directions incl. TripleUp/TripleDown, diagonals forced to text style, no "-" when the trend is unknown |

All commits are authored by Claude (AI) on behalf of DIAforMary.
