// LoopFollow
// AutoSuspendLimitEditorTests.swift

import Foundation
@testable import LoopFollow
import Testing

/// Fork (libre-1min-display): the limit-by-time-of-day editor and the
/// "sent, waiting for Trio" state (Trio's profile is loaded only every
/// 10–30 min, so a sent change must not look unsaved).
struct AutoSuspendLimitEditorTests {
    typealias E = RemoteThresholdEntry
    typealias Editor = RemoteAutoSuspendLimit.Editor
    typealias Pending = RemoteAutoSuspendLimit.Pending
    typealias TrioState = RemoteAutoSuspendLimit.TrioState

    private let sentAt = Date(timeIntervalSince1970: 1_800_000_000)
    private let day = [E(minutes: 0, mgdl: 75), E(minutes: 360, mgdl: 110), E(minutes: 1320, mgdl: 70)]

    private func trio(_ threshold: Int = 80, _ schedule: [E]? = nil, enabled: Bool = true) -> TrioState {
        TrioState(enabled: enabled, thresholdMgdl: threshold, schedule: schedule)
    }

    // MARK: Editor

    @Test("Full user flow produces the schedule that is sent")
    func fullFlow() throws {
        var editor = Editor(state: trio(80))
        editor.add()
        editor.setMinutes(360, at: 1)
        editor.setLimit(110, at: 1)
        editor.add()
        editor.setMinutes(1320, at: 2)
        editor.setLimit(70, at: 2)
        editor.setLimit(75, at: 0)
        #expect(try editor.validated().get() == day)
        #expect(RemoteAutoSuspendLimit.commandProblem(threshold: nil, schedule: try editor.validated().get()) == nil)
    }

    @Test("Starts from Trio's schedule, its fixed limit, or 80 mg/dL")
    func start() {
        #expect(Editor(state: trio(80, day)).rows == day)
        #expect(Editor(state: trio(95)).rows == [E(minutes: 0, mgdl: 95)])
        #expect(Editor(state: nil).rows == [E(minutes: 0, mgdl: 80)])
        #expect(Editor(rows: []).rows == [E(minutes: 0, mgdl: 80)])
    }

    @Test("Rows set out of order are sent sorted")
    func sorted() throws {
        var editor = Editor(state: trio())
        editor.add()
        editor.add()
        editor.setMinutes(1200, at: 1)
        editor.setMinutes(600, at: 2)
        #expect(try editor.validated().get().map(\.minutes) == [0, 600, 1200])
    }

    @Test("Same start time twice is refused with the time named")
    func duplicate() {
        var editor = Editor(state: trio())
        editor.add()
        editor.add()
        editor.setMinutes(600, at: 1)
        editor.setMinutes(600, at: 2)
        guard case let .failure(error) = editor.validated() else {
            Issue.record("expected failure")
            return
        }
        #expect(error.message.contains("10:00"))
    }

    @Test("First row stays 00:00 and is never deleted")
    func firstRow() {
        var editor = Editor(state: trio())
        editor.setMinutes(300, at: 0)
        editor.delete(at: IndexSet(integer: 0))
        #expect(editor.rows == [E(minutes: 0, mgdl: 80)])
    }

    @Test("Deleting several rows, also out of range")
    func deleteSeveral() {
        var editor = Editor(rows: [E(minutes: 0, mgdl: 75), E(minutes: 60, mgdl: 80), E(minutes: 120, mgdl: 85), E(minutes: 180, mgdl: 90)])
        editor.delete(at: IndexSet([0, 1, 3, 7]))
        #expect(editor.rows == [E(minutes: 0, mgdl: 75), E(minutes: 120, mgdl: 85)])
    }

    @Test("Times snap to half hours within the day", arguments: [(75, 60), (89, 60), (90, 90), (5000, 1410), (-30, 0)])
    func snapping(input: Int, expected: Int) {
        var editor = Editor(rows: [E(minutes: 0, mgdl: 75), E(minutes: 60, mgdl: 80)])
        editor.setMinutes(input, at: 1)
        #expect(editor.minutes(at: 1) == expected)
    }

    @Test("Limits stay within 60–140 mg/dL", arguments: [(10, 60), (60, 60), (141, 140), (99, 99)])
    func limits(input: Int, expected: Int) {
        var editor = Editor(state: trio())
        editor.setLimit(input, at: 0)
        #expect(editor.limit(at: 0) == expected)
    }

    @Test("Out-of-range index is safe")
    func safeIndex() {
        var editor = Editor(state: trio())
        #expect(editor.minutes(at: 3) == 0)
        #expect(editor.limit(at: 3) == 80)
        editor.setLimit(100, at: 3)
        editor.setMinutes(600, at: 3)
        #expect(editor.rows == [E(minutes: 0, mgdl: 80)])
    }

    @Test("Add copies the last limit; full day stops adding")
    func add() {
        var editor = Editor(rows: [E(minutes: 0, mgdl: 120)])
        editor.add()
        #expect(editor.rows.last == E(minutes: 60, mgdl: 120))
        var full = Editor(rows: (0 ..< 48).map { E(minutes: $0 * 30, mgdl: 80) })
        #expect(!full.canAdd)
        full.add()
        #expect(full.rows.count == 48)
    }

    // MARK: Sent, waiting for Trio

    @Test("No pending change: Trio's state as is")
    func noPending() {
        let result = RemoteAutoSuspendLimit.displayState(trio: trio(80), pending: nil, now: sentAt)
        #expect(result.state == trio(80))
        #expect(result.note == nil)
    }

    @Test("Sent schedule is shown right away while Trio's profile is old")
    func pendingSchedule() {
        let pending = Pending(sentAt: sentAt, threshold: nil, schedule: day)
        let result = RemoteAutoSuspendLimit.displayState(trio: trio(80), pending: pending, now: sentAt.addingTimeInterval(60))
        #expect(result.state?.schedule == day)
        #expect(result.state?.enabled == true)
        #expect(result.note?.contains("waiting for Trio to confirm") == true)
        // The editor opened again starts from what was sent, not the old values.
        #expect(Editor(state: result.state).rows == day)
    }

    @Test("Sent fixed limit is shown right away")
    func pendingThreshold() {
        let pending = Pending(sentAt: sentAt, threshold: 120, schedule: nil)
        let result = RemoteAutoSuspendLimit.displayState(trio: trio(80), pending: pending, now: sentAt.addingTimeInterval(30))
        #expect(result.state?.thresholdMgdl == 120)
        #expect(result.note != nil)
    }

    @Test("Removed schedule is shown as removed right away")
    func pendingRemove() {
        let pending = Pending(sentAt: sentAt, threshold: nil, schedule: [])
        let result = RemoteAutoSuspendLimit.displayState(trio: trio(80, day), pending: pending, now: sentAt.addingTimeInterval(30))
        #expect(result.state?.schedule == nil)
        #expect(result.state?.thresholdMgdl == 80)
    }

    @Test("Once Trio's profile shows the change, no note")
    func confirmed() {
        let pending = Pending(sentAt: sentAt, threshold: nil, schedule: day)
        let result = RemoteAutoSuspendLimit.displayState(trio: trio(80, day), pending: pending, now: sentAt.addingTimeInterval(120))
        #expect(result.state == trio(80, day))
        #expect(result.note == nil)
        #expect(RemoteAutoSuspendLimit.isConfirmed(pending, by: trio(80, day)))
        #expect(RemoteAutoSuspendLimit.isConfirmed(Pending(sentAt: sentAt, threshold: nil, schedule: []), by: trio(80)))
        #expect(RemoteAutoSuspendLimit.isConfirmed(Pending(sentAt: sentAt, threshold: 90, schedule: nil), by: trio(90)))
        #expect(!RemoteAutoSuspendLimit.isConfirmed(Pending(sentAt: sentAt, threshold: 90, schedule: nil), by: trio(80)))
        #expect(!RemoteAutoSuspendLimit.isConfirmed(pending, by: nil))
    }

    @Test("After 15 min without confirmation: Trio's real state and a warning")
    func timeout() {
        #expect(RemoteAutoSuspendLimit.pendingTimeout == 15 * 60)
        let pending = Pending(sentAt: sentAt, threshold: nil, schedule: day)
        let result = RemoteAutoSuspendLimit.displayState(trio: trio(80), pending: pending, now: sentAt.addingTimeInterval(15 * 60 + 1))
        #expect(result.state == trio(80))
        #expect(result.note?.contains("has not confirmed") == true)
    }

    @Test("Trio's state unknown (older Trio) but a change was sent: sent values shown")
    func unknownTrio() {
        let pending = Pending(sentAt: sentAt, threshold: 100, schedule: nil)
        let result = RemoteAutoSuspendLimit.displayState(trio: nil, pending: pending, now: sentAt.addingTimeInterval(10))
        #expect(result.state?.thresholdMgdl == 100)
        #expect(result.state?.enabled == false)
    }

    @Test("TrioState memberwise init treats an empty schedule as none")
    func memberwise() {
        #expect(TrioState(enabled: true, thresholdMgdl: 80, schedule: []).schedule == nil)
        #expect(TrioState(enabled: true, thresholdMgdl: 80, schedule: day).schedule == day)
    }

    @Test("Time of day text")
    func timeOfDay() {
        let text = RemoteAutoSuspendLimit.timeOfDay(sentAt)
        #expect(text.count == 5)
        #expect(text.contains(":"))
    }
}
