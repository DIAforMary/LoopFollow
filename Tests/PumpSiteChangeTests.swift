// LoopFollow
// PumpSiteChangeTests.swift

import Foundation
@testable import LoopFollow
import Testing

/// Fork (libre-1min-display): yellow "Pump site change" bar instead of a red
/// "Manual insulin suspend" during an Omnipod pod change.
struct PumpSiteChangeTests {
    private let t0 = Date(timeIntervalSince1970: 1_790_000_000)

    private func at(_ minutes: Double) -> Date {
        t0.addingTimeInterval(minutes * 60)
    }

    private func note(_ text: String, _ minutes: Double) -> (date: Date, note: String) {
        (at(minutes), text)
    }

    private let start = PumpSiteChange.startNote
    private let end = "Pump site change ended: new pod active"

    // MARK: Notes

    @Test("Same note texts as the Trio test branch")
    func noteTexts() {
        #expect(PumpSiteChange.startNote == "Pump site change started")
        #expect(PumpSiteChange.endNotePrefix == "Pump site change ended")
    }

    @Test("Start and end notes are markers, other notes are not")
    func markers() {
        #expect(PumpSiteChange.isMarker("Pump site change started"))
        #expect(PumpSiteChange.isMarker("Pump site change ended: new pod active"))
        #expect(PumpSiteChange.isMarker("Pump site change ended: other pump in use"))
        #expect(!PumpSiteChange.isMarker("PumpSuspend"))
        #expect(!PumpSiteChange.isMarker("Insulin suspend ended: pump site change"))
        #expect(!PumpSiteChange.isMarker("Pump site change started later")) // exact start text only
        #expect(!PumpSiteChange.isMarker(""))
    }

    // MARK: Intervals

    @Test("No notes: no pod change")
    func empty() {
        #expect(PumpSiteChange.intervals(notes: [], siteChanges: [], now: at(0)).isEmpty)
        #expect(PumpSiteChange.active([]) == nil)
    }

    @Test("Running pod change: start note without end")
    func running() {
        let result = PumpSiteChange.intervals(notes: [note(start, 0)], siteChanges: [], now: at(20))
        #expect(result == [PumpSiteChange.Interval(start: at(0), end: nil)])
        #expect(PumpSiteChange.active(result) == PumpSiteChange.Interval(start: at(0), end: nil))
    }

    @Test("End note ends the pod change")
    func endedByNote() {
        let result = PumpSiteChange.intervals(notes: [note(start, 0), note(end, 25)], siteChanges: [], now: at(30))
        #expect(result == [PumpSiteChange.Interval(start: at(0), end: at(25))])
        #expect(PumpSiteChange.active(result) == nil)
    }

    @Test("Trio's \"Site Change\" treatment of the new pod ends it too")
    func endedBySiteChangeTreatment() {
        let result = PumpSiteChange.intervals(notes: [note(start, 0)], siteChanges: [at(18)], now: at(30))
        #expect(result == [PumpSiteChange.Interval(start: at(0), end: at(18))])
        // The end note a moment later changes nothing.
        let both = PumpSiteChange.intervals(notes: [note(start, 0), note(end, 18.1)], siteChanges: [at(18)], now: at(30))
        #expect(both == [PumpSiteChange.Interval(start: at(0), end: at(18))])
    }

    @Test("A site change before the start (previous pod) does not end it")
    func earlierSiteChangeIgnored() {
        let result = PumpSiteChange.intervals(notes: [note(start, 0)], siteChanges: [at(-3 * 24 * 60)], now: at(10))
        #expect(result == [PumpSiteChange.Interval(start: at(0), end: nil)])
    }

    @Test("An end without start is ignored")
    func endWithoutStart() {
        #expect(PumpSiteChange.intervals(notes: [note(end, 5)], siteChanges: [at(6)], now: at(10)).isEmpty)
    }

    @Test("A repeated start note keeps the first start")
    func repeatedStart() {
        let result = PumpSiteChange.intervals(notes: [note(start, 0), note(start, 2)], siteChanges: [], now: at(10))
        #expect(result == [PumpSiteChange.Interval(start: at(0), end: nil)])
    }

    @Test("Several pod changes in the downloaded days, in order, from unsorted notes")
    func several() {
        let notes = [
            note(end, 4340), note(start, 4320), note(end, 20), note("PumpSuspend", 0), note(start, 1),
        ]
        let result = PumpSiteChange.intervals(notes: notes, siteChanges: [], now: at(5000))
        #expect(result == [
            PumpSiteChange.Interval(start: at(1), end: at(20)),
            PumpSiteChange.Interval(start: at(4320), end: at(4340)),
        ])
    }

    @Test("End and new start at the same time: a new pod change")
    func endThenStartSameTime() {
        let result = PumpSiteChange.intervals(notes: [note(start, 0), note(start, 10), note(end, 10)], siteChanges: [], now: at(20))
        #expect(result == [
            PumpSiteChange.Interval(start: at(0), end: at(10)),
            PumpSiteChange.Interval(start: at(10), end: nil),
        ])
    }

    @Test("Without end note the bar goes after 12 h")
    func maximumDuration() {
        let notes = [note(start, 0)]
        let within = PumpSiteChange.intervals(notes: notes, siteChanges: [], now: at(12 * 60))
        #expect(PumpSiteChange.active(within) != nil)
        let after = PumpSiteChange.intervals(notes: notes, siteChanges: [], now: at(12 * 60 + 1))
        #expect(after == [PumpSiteChange.Interval(start: at(0), end: at(12 * 60))])
        #expect(PumpSiteChange.active(after) == nil)
    }

    // MARK: Pump suspend of the deactivation

    @Test("The deactivation's pump suspend belongs to the pod change")
    func coversDeactivationSuspend() {
        let changes = [PumpSiteChange.Interval(start: at(0), end: nil)]
        // Pod suspended by the deactivation a moment before Trio noticed no pod.
        let suspend = DateInterval(start: at(-0.5), end: at(30))
        #expect(PumpSiteChange.covers(suspend, intervals: changes, now: at(30)))
        #expect(PumpSiteChange.withoutSiteChanges([suspend], intervals: changes, now: at(30)).isEmpty)
    }

    @Test("Suspends long before or after the pod change stay")
    func keepsOtherSuspends() {
        let changes = [PumpSiteChange.Interval(start: at(60), end: at(80))]
        let before = DateInterval(start: at(0), end: at(30))
        let justBefore = DateInterval(start: at(50.5), end: at(60))
        let after = DateInterval(start: at(81), end: at(100))
        let kept = PumpSiteChange.withoutSiteChanges([before, justBefore, after], intervals: changes, now: at(120))
        #expect(kept == [before, after])
        #expect(!PumpSiteChange.covers(DateInterval(start: at(49.9), end: at(55)), intervals: changes, now: at(120)))
        #expect(PumpSiteChange.covers(DateInterval(start: at(50), end: at(55)), intervals: changes, now: at(120)))
        #expect(PumpSiteChange.covers(DateInterval(start: at(80), end: at(85)), intervals: changes, now: at(120)))
    }

    @Test("Without pod changes all suspends stay")
    func noChanges() {
        let suspends = [DateInterval(start: at(0), end: at(30))]
        #expect(PumpSiteChange.withoutSiteChanges(suspends, intervals: [], now: at(40)) == suspends)
    }

    // MARK: Together with the manual insulin suspend

    @Test("No red manual bar during a pod change, yellow bar instead")
    func noManualBarDuringPodChange() {
        let notes = [note("PumpSuspend", 0), note(start, 0.2)]
        let suspensions = PumpSuspension.intervals(notes: notes, tempBasalStarts: [])
        let changes = PumpSiteChange.intervals(notes: notes, siteChanges: [], now: at(15))
        let filtered = PumpSiteChange.withoutSiteChanges(suspensions, intervals: changes, now: at(15))

        // Before the fix: a red "Manual insulin suspend" from the pump suspend.
        #expect(ManualInsulinSuspend.active(notes: notes, pumpSuspensions: suspensions, now: at(15)) != nil)
        // Now: none, and the pod change is running.
        #expect(ManualInsulinSuspend.active(notes: notes, pumpSuspensions: filtered, now: at(15)) == nil)
        #expect(ManualInsulinSuspend.bands(notes: notes, pumpSuspensions: filtered, autoIntervals: [], now: at(15)).isEmpty)
        #expect(PumpSiteChange.active(changes)?.start == at(0.2))
    }

    @Test("A manual suspend from Trio is still shown before the pod change")
    func manualSuspendBeforePodChange() {
        let notes = [
            note("Insulin suspend started (in Trio): 30 min, until 14:30", 0),
            note("PumpSuspend", 0),
            note("Insulin suspend ended: pump site change", 10),
            note(start, 10),
        ]
        let suspensions = PumpSuspension.intervals(notes: notes, tempBasalStarts: [])
        let changes = PumpSiteChange.intervals(notes: notes, siteChanges: [], now: at(15))
        let filtered = PumpSiteChange.withoutSiteChanges(suspensions, intervals: changes, now: at(15))
        let bands = ManualInsulinSuspend.bands(notes: notes, pumpSuspensions: filtered, autoIntervals: [], now: at(15))
        #expect(bands.count == 1)
        #expect(bands.first?.start == at(0))
        #expect(bands.first?.end == at(10))
        #expect(ManualInsulinSuspend.active(notes: notes, pumpSuspensions: filtered, now: at(15)) == nil)
    }

    @Test("After the new pod a pump-menu suspend shows the red bar again")
    func suspendAfterPodChange() {
        let notes = [note("PumpSuspend", 0), note(start, 0.2), note(end, 20), note("PumpSuspend", 60)]
        let suspensions = PumpSuspension.intervals(notes: notes, tempBasalStarts: [at(21)])
        let changes = PumpSiteChange.intervals(notes: notes, siteChanges: [], now: at(70))
        let filtered = PumpSiteChange.withoutSiteChanges(suspensions, intervals: changes, now: at(70))
        #expect(PumpSiteChange.active(changes) == nil)
        #expect(ManualInsulinSuspend.active(notes: notes, pumpSuspensions: filtered, now: at(70))?.start == at(60))
    }

    // MARK: Deeper edge cases

    @Test("\"Other pump in use\" end note ends the pod change too")
    func endedByOtherPump() {
        let notes = [note(start, 0), note("Pump site change ended: other pump in use", 5)]
        let result = PumpSiteChange.intervals(notes: notes, siteChanges: [], now: at(10))
        #expect(result == [PumpSiteChange.Interval(start: at(0), end: at(5))])
    }

    @Test("Unrelated notes do not start or end a pod change")
    func unrelatedNotes() {
        let notes = [
            note("PumpSuspend", 0), note("PumpResume", 1), note("Insulin suspend started (in Trio): 30 min, until 14:30", 2),
            note("Automatic insulin suspend started: 70 mg/dL", 3), note("pump site change started", 4), note("Pump site change", 5),
        ]
        #expect(PumpSiteChange.intervals(notes: notes, siteChanges: [], now: at(10)).isEmpty)
    }

    @Test("Site change treatments alone (Loop / careportal) never show the bar")
    func siteChangeTreatmentsOnly() {
        #expect(PumpSiteChange.intervals(notes: [], siteChanges: [at(0), at(4320)], now: at(5000)).isEmpty)
    }

    @Test("Start, end and new start a few minutes later: second one is running")
    func secondChangeRunning() {
        let notes = [note(start, 0), note(end, 10), note(start, 30)]
        let result = PumpSiteChange.intervals(notes: notes, siteChanges: [], now: at(40))
        #expect(result.count == 2)
        #expect(PumpSiteChange.active(result) == PumpSiteChange.Interval(start: at(30), end: nil))
    }

    @Test("A pod change capped after 12 h does not block a later one")
    func cappedThenNew() {
        // Start without end, then much later a new start that is ended.
        let notes = [note(start, 0), note(start, 20 * 60), note(end, 20 * 60 + 15)]
        let result = PumpSiteChange.intervals(notes: notes, siteChanges: [], now: at(21 * 60))
        // The first start stays open until the end note (repeated start keeps the first);
        // the end closes it, so no bar is shown afterwards.
        #expect(PumpSiteChange.active(result) == nil)
        #expect(result.last?.end == at(20 * 60 + 15))
    }

    @Test("Covers: running change uses now as its end")
    func coversRunning() {
        let changes = [PumpSiteChange.Interval(start: at(0), end: nil)]
        #expect(PumpSiteChange.covers(DateInterval(start: at(5), end: at(6)), intervals: changes, now: at(10)))
        #expect(!PumpSiteChange.covers(DateInterval(start: at(11), end: at(12)), intervals: changes, now: at(10)))
    }

    @Test("Covers: lead time boundary is exactly 10 min before the start")
    func coversLeadBoundary() {
        #expect(PumpSiteChange.suspendLeadTime == 600)
        let changes = [PumpSiteChange.Interval(start: at(20), end: at(40))]
        #expect(PumpSiteChange.covers(DateInterval(start: at(10), end: at(15)), intervals: changes, now: at(60)))
        #expect(!PumpSiteChange.covers(DateInterval(start: at(9.99), end: at(15)), intervals: changes, now: at(60)))
        #expect(PumpSiteChange.covers(DateInterval(start: at(40), end: at(41)), intervals: changes, now: at(60)))
        #expect(!PumpSiteChange.covers(DateInterval(start: at(40.01), end: at(41)), intervals: changes, now: at(60)))
    }

    @Test("Covers: checks every pod change in the list")
    func coversAnyInterval() {
        let changes = [
            PumpSiteChange.Interval(start: at(0), end: at(20)),
            PumpSiteChange.Interval(start: at(4320), end: at(4340)),
        ]
        #expect(PumpSiteChange.covers(DateInterval(start: at(4319), end: at(4330)), intervals: changes, now: at(5000)))
        #expect(!PumpSiteChange.covers(DateInterval(start: at(2000), end: at(2030)), intervals: changes, now: at(5000)))
    }

    @Test("Filtering keeps the order of the remaining suspends")
    func filterKeepsOrder() {
        let changes = [PumpSiteChange.Interval(start: at(100), end: at(120))]
        let a = DateInterval(start: at(0), end: at(10))
        let b = DateInterval(start: at(99), end: at(130))
        let c = DateInterval(start: at(200), end: at(210))
        let d = DateInterval(start: at(300), end: at(310))
        #expect(PumpSiteChange.withoutSiteChanges([a, b, c, d], intervals: changes, now: at(400)) == [a, c, d])
    }

    @Test("Maximum duration is 12 h")
    func maximumDurationValue() {
        #expect(PumpSiteChange.maximumDuration == 12 * 3600)
    }

    @Test("Automatic suspend ended by a pod change ends the red automatic bar")
    func automaticEndedBySiteChange() {
        let notes = [
            note("Automatic insulin suspend started: 70 mg/dL", 0),
            note("Automatic insulin suspend ended: pump site change", 10),
            note(start, 10),
        ]
        let auto = AutoInsulinSuspend.intervals(notes: notes, tempBasalStarts: [], now: at(15))
        #expect(auto.count == 1)
        #expect(auto.first?.end == at(10))
        #expect(AutoInsulinSuspend.active(in: auto, now: at(15)) == nil)
        #expect(PumpSiteChange.active(PumpSiteChange.intervals(notes: notes, siteChanges: [], now: at(15))) != nil)
    }

    @Test("Full pod change seen from Nightscout: no red bar at any time, yellow bar only in between")
    func fullTimeline() {
        let notes = [
            note("PumpSuspend", 0), // deactivation suspends the pod
            note(start, 0.3), // Trio: no pod in use
            note(end, 22), // Trio: new pod active
        ]
        let siteChanges = [at(21.9)] // Trio's "Site Change" treatment of the new pod
        for minute in stride(from: 0.5, through: 40, by: 0.5) {
            let now = at(minute)
            let visible = notes.filter { $0.date <= now }
            let suspensions = PumpSuspension.intervals(notes: visible, tempBasalStarts: [])
            let changes = PumpSiteChange.intervals(
                notes: visible, siteChanges: siteChanges.filter { $0 <= now }, now: now
            )
            let filtered = PumpSiteChange.withoutSiteChanges(suspensions, intervals: changes, now: now)
            #expect(ManualInsulinSuspend.active(notes: visible, pumpSuspensions: filtered, now: now) == nil, "minute \(minute)")
            #expect(ManualInsulinSuspend.bands(notes: visible, pumpSuspensions: filtered, autoIntervals: [], now: now).isEmpty)
            let running = PumpSiteChange.active(changes) != nil
            #expect(running == (minute >= 0.3 && minute < 21.9), "minute \(minute)")
        }
    }
}
