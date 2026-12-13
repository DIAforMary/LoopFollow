// LoopFollow
// BasalRateChangeTests.swift

import Foundation
@testable import LoopFollow
import Testing

/// Fork (libre-1min-display): a basal rate change suspends the pump for a few
/// seconds. That must never show a red "Manual insulin suspend" bar, and its
/// grey dot says "Basal rate change". Grey-dot and BG pop-ups show the BG.
struct BasalRateChangeTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }
    private func note(_ text: String, _ minutes: Double) -> (date: Date, note: String) { (at(minutes), text) }
    private let suspend = "PumpSuspend"
    private let resume = "PumpResume"
    private let trioNote = "Basal rate change (Trio): 00:00 0.80 · 06:00 1.00 U/h · 22.80 U/day"

    private func manualActive(_ notes: [(date: Date, note: String)], tempBasals: [Date] = [], now: Date) -> Bool {
        let suspensions = PumpSuspension.intervals(notes: notes, tempBasalStarts: tempBasals)
        let manual = BasalRateChange.withoutBasalChanges(suspensions, notes: notes, now: now)
        return ManualInsulinSuspend.active(notes: notes, pumpSuspensions: manual, now: now) != nil
    }

    private func manualBands(_ notes: [(date: Date, note: String)], tempBasals: [Date] = [], now: Date) -> Int {
        let suspensions = PumpSuspension.intervals(notes: notes, tempBasalStarts: tempBasals)
        let manual = BasalRateChange.withoutBasalChanges(suspensions, notes: notes, now: now)
        return ManualInsulinSuspend.bands(notes: notes, pumpSuspensions: manual, autoIntervals: [], now: now).count
    }

    // MARK: No red bar for a basal rate change

    @Test("The reported case: suspend uploaded, resume arrives minutes later – never a red bar")
    func lateResumeNoRedBar() {
        // Minute by minute: only the suspend is in Nightscout until minute 7.
        for minute in stride(from: 0.5, through: 9.5, by: 0.5) {
            var notes = [note(suspend, 0)]
            if minute >= 7 { notes.append(note(resume, 0.1)) }
            #expect(!manualActive(notes, now: at(minute)), "minute \(minute)")
            #expect(manualBands(notes, now: at(minute)) == 0, "minute \(minute)")
        }
    }

    @Test("Suspend without resume but with a later temp basal (Trio looping again): no red bar")
    func endedByTempBasal() {
        let notes = [note(suspend, 0)]
        #expect(!manualActive(notes, tempBasals: [at(4)], now: at(6)))
        #expect(manualBands(notes, tempBasals: [at(4)], now: at(6)) == 0)
    }

    @Test("With Trio's basal note, even a resume 8 min later is no red bar")
    func trioNoteCoversLongerGap() {
        let notes = [note(suspend, 0), note(trioNote, 0.2), note(resume, 8)]
        #expect(!manualActive(notes, now: at(9)))
        #expect(manualBands(notes, now: at(30)) == 0)
    }

    @Test("Trio's note just after the suspend (upload order) still covers it")
    func trioNoteAfterSuspend() {
        let dates = BasalRateChange.pumpNoteDates(notes: [note(suspend, 0), note(trioNote, 1.5)], now: at(20))
        #expect(dates.contains(at(0)))
    }

    @Test("Duplicate pump notes (uploaded twice) are all part of the change")
    func duplicates() {
        let notes = [note(suspend, 0), note(suspend, 0.05), note(resume, 0.2), note(resume, 0.25)]
        let dates = BasalRateChange.pumpNoteDates(notes: notes, now: at(30))
        #expect(dates.count == 4)
        #expect(!manualActive(notes, now: at(1)))
        #expect(manualBands(notes, now: at(30)) == 0)
    }

    @Test("Two basal changes a minute apart: one dot each group, no red bar")
    func twoChanges() {
        let notes = [note(suspend, 0), note(resume, 0.1), note(suspend, 10), note(resume, 10.1)]
        let changes = BasalRateChange.changes(notes: notes, now: at(20))
        #expect(changes.map(\.date) == [at(0), at(10)])
        #expect(changes.allSatisfy { $0.text == "Basal rate change" && !$0.fromTrio })
        #expect(manualBands(notes, now: at(20)) == 0)
    }

    // MARK: Real suspends still show

    @Test("A real pump-menu suspend (resume 20 min later) still shows the red bar")
    func realSuspendWithResume() {
        let notes = [note(suspend, 0), note(resume, 20)]
        #expect(BasalRateChange.pumpNoteDates(notes: notes, now: at(25)).isEmpty)
        #expect(manualBands(notes, now: at(25)) == 1)
    }

    @Test("A real suspend still running shows red after 10 min (not before)")
    func realSuspendRunning() {
        let notes = [note(suspend, 0)]
        #expect(!manualActive(notes, now: at(9)))
        #expect(manualActive(notes, now: at(11)))
    }

    @Test("Trio's own insulin suspend notes are not affected")
    func trioSuspendUnaffected() {
        let notes = [note("Insulin suspend started (in Trio): 30 min, until 14:30", 0), note(suspend, 0.05)]
        #expect(manualActive(notes, now: at(2)))
    }

    @Test("A Trio basal note far away does not hide a real suspend")
    func trioNoteFarAway() {
        let notes = [note(trioNote, 0), note(suspend, 30), note(resume, 60)]
        #expect(BasalRateChange.pumpNoteDates(notes: notes, now: at(61)).isEmpty)
        #expect(manualBands(notes, now: at(61)) == 1)
    }

    @Test("Window limits around Trio's note: 2 min before, 10 min after")
    func windowLimits() {
        #expect(BasalRateChange.noteWindowBefore == 120)
        #expect(BasalRateChange.noteWindowAfter == 600)
        #expect(BasalRateChange.pumpNoteDates(notes: [note(trioNote, 10), note(suspend, 8), note(resume, 40)], now: at(50)).contains(at(8)))
        #expect(!BasalRateChange.pumpNoteDates(notes: [note(trioNote, 10), note(suspend, 7.9), note(resume, 40)], now: at(50)).contains(at(7.9)))
        #expect(BasalRateChange.pumpNoteDates(notes: [note(trioNote, 0), note(suspend, 10), note(resume, 40)], now: at(50)).contains(at(10)))
        #expect(!BasalRateChange.pumpNoteDates(notes: [note(trioNote, 0), note(suspend, 10.1), note(resume, 40)], now: at(50)).contains(at(10.1)))
    }

    // MARK: Grey dots

    @Test("Trio's note is the dot; its pump notes get no own dot")
    func trioNoteDot() {
        let notes = [note(suspend, 0), note(resume, 0.1), note(trioNote, 0.2)]
        let changes = BasalRateChange.changes(notes: notes, now: at(5))
        #expect(changes == [BasalRateChange.Change(date: at(0.2), text: trioNote, fromTrio: true)])
    }

    @Test("Without Trio's note (older Trio): one 'Basal rate change' dot at the suspend")
    func foundDot() {
        let changes = BasalRateChange.changes(notes: [note(suspend, 0), note(resume, 0.1)], now: at(5))
        #expect(changes == [BasalRateChange.Change(date: at(0), text: "Basal rate change", fromTrio: false)])
    }

    @Test("A suspend still waiting for its resume gets no dot yet")
    func pendingNoDot() {
        #expect(BasalRateChange.changes(notes: [note(suspend, 0)], now: at(2)).isEmpty)
        #expect(BasalRateChange.pumpNoteDates(notes: [note(suspend, 0)], now: at(2)) == [at(0)])
    }

    @Test("Trio note recognised by its prefix only")
    func trioPrefix() {
        #expect(BasalRateChange.isTrioNote(trioNote))
        #expect(BasalRateChange.isTrioNote("Basal rate change (LoopFollow): 00:00 1.00 U/h · 24.00 U/day"))
        #expect(!BasalRateChange.isTrioNote("PumpSuspend"))
        #expect(!BasalRateChange.isTrioNote("basal rate change"))
    }

    @Test("Readable titles for pump notes; other notes unchanged")
    func titles() {
        #expect(GreyDot.title(forNote: "PumpSuspend") == "Pump suspended")
        #expect(GreyDot.title(forNote: "PumpResume") == "Pump resumed")
        #expect(GreyDot.title(forNote: trioNote) == trioNote)
        #expect(GreyDot.title(forNote: "Insulin suspend started (in Trio): 30 min") == "Insulin suspend started (in Trio): 30 min")
    }

    @Test("Grey dot pop-up shows the BG between title and time")
    func greyPill() {
        #expect(GreyDot.pillText(title: "Basal rate change", bgText: "112", time: "12:00") == "Basal rate change\nBG 112\n12:00")
        #expect(GreyDot.pillText(title: "Pump suspended", bgText: nil, time: "12:00") == "Pump suspended\n12:00")
        #expect(GreyDot.pillText(title: "Pump suspended", bgText: "", time: "12:00") == "Pump suspended\n12:00")
    }

    @Test("Grey dot BG text: none without a reading")
    func greyBG() {
        #expect(BGChartModel.greyDotBGText(0) == nil)
        #expect(BGChartModel.greyDotBGText(-1) == nil)
        #expect(BGChartModel.greyDotBGText(112) != nil)
    }

    // MARK: Basal rates changed during a running insulin suspend

    /// The pump notes when Trio changes the basal rates 10 min into a suspend: it
    /// takes the rates (resume) and is suspended again a few seconds later.
    private var changeDuringSuspend: [(date: Date, note: String)] {
        [note(suspend, 0), note(resume, 10), note(suspend, 10.1), note(trioNote, 10.3)]
    }

    @Test("Automatic suspend: the red bar and band go on after the basal rate change")
    func changeDuringAutomaticSuspend() {
        let notes = changeDuringSuspend + [
            note("Automatic insulin suspend started: 76 mg/dL – until glucose ≥ 80 mg/dL", 0.1),
            note("Automatic insulin suspend started: 76 mg/dL – until glucose ≥ 80 mg/dL (again after a basal rate change)", 10.2),
        ]
        let running = AutoInsulinSuspend.intervals(notes: notes, tempBasalStarts: [], now: at(25))
        #expect(running.map(\.start) == [at(0.1), at(10.2)])
        #expect(running.map(\.end) == [at(10), nil])
        #expect(AutoInsulinSuspend.active(in: running, now: at(25)) != nil)

        let ended = notes + [note("Automatic insulin suspend ended: glucose 81 mg/dL – insulin delivery resumed", 30)]
        #expect(AutoInsulinSuspend.active(in: AutoInsulinSuspend.intervals(notes: ended, tempBasalStarts: [], now: at(31)), now: at(31)) == nil)
    }

    @Test("Manual suspend: the red bar goes on until the same end time")
    func changeDuringManualSuspend() {
        let notes = changeDuringSuspend + [
            note("Insulin suspend started (in Trio): 30 min, until 14:35", 0.1),
            note("Insulin suspend changed (in Trio): 20 min, until 14:35", 10.2),
        ]
        #expect(manualActive(notes, now: at(25)))
        #expect(ManualInsulinSuspend.active(notes: notes, pumpSuspensions: [], now: at(25))?.end == at(30.2))
        #expect(manualBands(notes, now: at(25)) == 2)
        #expect(!manualActive(notes + [note(resume, 30), note("Insulin suspend ended (time is up): insulin delivery resumed", 30.1)], now: at(31)))
    }

    @Test("Suspend in the pump menu: the red bar goes on until the pump is resumed")
    func changeDuringPumpMenuSuspend() {
        let notes = changeDuringSuspend + [note("Insulin suspend changed (pump): until resumed on the pump", 10.2)]
        #expect(manualActive(notes, now: at(25)))
        #expect(manualActive(notes, now: at(60)))
        #expect(!manualActive(notes + [note(resume, 61)], now: at(62)))
    }

    // MARK: BG pop-up, also for minute readings

    @Test("BG pop-up: 5-minute and minute readings show the same lines, minute marked")
    func readingPill() {
        #expect(BGChartModel.readingPillText(valueText: "112", deltaText: "+2 in 5 min", isMinuteReading: false, time: "12:00")
            == "BG\n112\n+2 in 5 min\n12:00")
        #expect(BGChartModel.readingPillText(valueText: "114", deltaText: "+2 in 1 min", isMinuteReading: true, time: "12:01")
            == "BG · 1-min\n114\n+2 in 1 min\n12:01")
        #expect(BGChartModel.readingPillText(valueText: "114", deltaText: nil, isMinuteReading: true, time: "12:01")
            == "BG · 1-min\n114\n12:01")
    }

    @Test("Change since the previous reading", arguments: [
        (112, 110, 1.0, "+2 in 1 min"),
        (105, 112, 5.0, "-7 in 5 min"),
        (100, 100, 1.0, "±0 in 1 min"),
        (100, 98, 4.6, "+2 in 5 min"),
    ])
    func delta(current: Int, previous: Int, minutes: Double, expected: String) {
        #expect(BGChartModel.readingDeltaText(current: current, previous: previous, minutes: minutes, format: { String($0) }) == expected)
    }

    @Test("No change line without a close previous reading")
    func noDelta() {
        #expect(BGChartModel.readingDeltaText(current: 100, previous: nil, minutes: nil, format: { String($0) }) == nil)
        #expect(BGChartModel.readingDeltaText(current: 100, previous: 90, minutes: 0.2, format: { String($0) }) == nil)
        #expect(BGChartModel.readingDeltaText(current: 100, previous: 90, minutes: 6.5, format: { String($0) }) == nil)
    }

    @Test("Minute readings are recognised by Trio's device marker")
    func minuteMarker() {
        let json = #"[{"sgv":112,"date":1800000000000,"device":"Trio-LibreLoop-1min"},{"sgv":110,"date":1799999940000}]"#
        let readings = try? JSONDecoder().decode([ShareGlucoseData].self, from: Data(json.utf8))
        #expect(readings?.first?.isMinuteReading == true)
        #expect(readings?.last?.isMinuteReading == false)
    }
}
