// LoopFollow
// AutoSuspendLimitTests.swift

import Foundation
@testable import LoopFollow
import Testing

/// Fork (libre-1min-display): glucose limit of Trio's automatic insulin
/// suspend, fixed or by time of day, sent from Remote → Insulin Suspend.
struct AutoSuspendLimitTests {
    typealias E = RemoteThresholdEntry
    private let day = [E(minutes: 0, mgdl: 75), E(minutes: 360, mgdl: 85), E(minutes: 1320, mgdl: 70)]

    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        utc.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: hour, minute: minute))!
    }

    // MARK: Same rules as Trio

    @Test("Range and steps match the Trio test branch")
    func constants() {
        #expect(RemoteAutoSuspendLimit.range == 60 ... 140)
        #expect(RemoteAutoSuspendLimit.stepMinutes == 30)
        #expect(RemoteAutoSuspendLimit.maximumEntries == 48)
        #expect(RemoteAutoSuspendLimit.defaultMgdl == 80)
    }

    @Test("Fixed limit: 60 to 140 allowed, 59 and 141 not", arguments: [(60, true), (80, true), (100, true), (101, true), (120, true), (140, true), (59, false), (141, false), (0, false)])
    func fixedLimit(value: Int, ok: Bool) {
        #expect((RemoteAutoSuspendLimit.problem(threshold: value) == nil) == ok)
    }

    @Test("Valid schedules")
    func validSchedules() {
        #expect(RemoteAutoSuspendLimit.problem([E(minutes: 0, mgdl: 80)]) == nil)
        #expect(RemoteAutoSuspendLimit.problem(day) == nil)
        #expect(RemoteAutoSuspendLimit.problem((0 ..< 48).map { E(minutes: $0 * 30, mgdl: 80) }) == nil)
    }

    @Test("Invalid schedules name the problem (same texts as Trio)", arguments: [
        ([E](), "1 to 48"),
        ([E(minutes: 30, mgdl: 80)], "00:00"),
        ([E(minutes: 0, mgdl: 80), E(minutes: 45, mgdl: 80)], "full or half hours"),
        ([E(minutes: 0, mgdl: 80), E(minutes: 1440, mgdl: 80)], "full or half hours"),
        ([E(minutes: 0, mgdl: 80), E(minutes: 360, mgdl: 80), E(minutes: 360, mgdl: 85)], "in order"),
        ([E(minutes: 0, mgdl: 80), E(minutes: 60, mgdl: 141)], "Limit 141 mg/dL at 01:00 is outside 60–140 mg/dL."),
    ])
    func invalidSchedules(schedule: [E], expected: String) {
        #expect(RemoteAutoSuspendLimit.problem(schedule)?.contains(expected) == true)
    }

    @Test("49 rows are too many")
    func tooManyRows() {
        let rows = (0 ..< 49).map { E(minutes: $0 * 30, mgdl: 80) }
        #expect(RemoteAutoSuspendLimit.problem(rows) != nil)
    }

    // MARK: Command

    @Test("Command check: nothing, fixed, schedule, removal, invalid")
    func commandProblem() {
        #expect(RemoteAutoSuspendLimit.commandProblem(threshold: nil, schedule: nil) == "Nothing to send.")
        #expect(RemoteAutoSuspendLimit.commandProblem(threshold: 75, schedule: nil) == nil)
        #expect(RemoteAutoSuspendLimit.commandProblem(threshold: nil, schedule: day) == nil)
        #expect(RemoteAutoSuspendLimit.commandProblem(threshold: nil, schedule: []) == nil) // remove schedule
        #expect(RemoteAutoSuspendLimit.commandProblem(threshold: 150, schedule: nil) != nil)
        #expect(RemoteAutoSuspendLimit.commandProblem(threshold: nil, schedule: [E(minutes: 30, mgdl: 80)]) != nil)
    }

    @Test("Payload: snake_case keys Trio decodes")
    func payload() throws {
        let payload = CommandPayload(
            user: "u", commandType: .setAutoInsulinPause, timestamp: 1,
            autoThreshold: 72, autoThresholdSchedule: [E(minutes: 0, mgdl: 75), E(minutes: 360, mgdl: 85)]
        )
        let json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(payload)) as? [String: Any])
        #expect(json["command_type"] as? String == "set_auto_insulin_pause")
        #expect(json["auto_threshold"] as? Int == 72)
        let rows = try #require(json["auto_threshold_schedule"] as? [[String: Int]])
        #expect(rows == [["minutes": 0, "mgdl": 75], ["minutes": 360, "mgdl": 85]])
        #expect(json["enabled"] == nil)
    }

    @Test("Payload: empty schedule is sent as [] (remove), missing schedule is left out")
    func payloadEmpty() throws {
        let remove = CommandPayload(user: "u", commandType: .setAutoInsulinPause, timestamp: 1, autoThresholdSchedule: [])
        let r = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(remove)) as? [String: Any])
        #expect((r["auto_threshold_schedule"] as? [Any])?.isEmpty == true)
        let onOff = CommandPayload(user: "u", commandType: .setAutoInsulinPause, timestamp: 1, enabled: true)
        let o = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(onOff)) as? [String: Any])
        #expect(o["auto_threshold_schedule"] == nil)
        #expect(o["auto_threshold"] == nil)
        #expect(o["enabled"] as? Bool == true)
    }

    // MARK: Trio's state from the Nightscout profile

    @Test("Trio state: parsed from the profile values")
    func trioState() {
        let state = RemoteAutoSuspendLimit.TrioState(values: ["enabled": 1, "thresholdMgdl": 75], schedule: nil)
        #expect(state?.enabled == true)
        #expect(state?.thresholdMgdl == 75)
        #expect(state?.schedule == nil)
        #expect(RemoteAutoSuspendLimit.TrioState(values: ["enabled": 0, "thresholdMgdl": 90], schedule: [])?.schedule == nil)
        #expect(RemoteAutoSuspendLimit.TrioState(values: nil, schedule: day) == nil)
        #expect(RemoteAutoSuspendLimit.TrioState(values: ["enabled": 1], schedule: nil) == nil)
    }

    @Test("Trio state: limit at a time of day", arguments: [(3, 75), (6, 85), (12, 85), (22, 70), (23, 70)])
    func thresholdAt(hour: Int, expected: Int) {
        let state = RemoteAutoSuspendLimit.TrioState(values: ["enabled": 1, "thresholdMgdl": 80], schedule: day)
        #expect(state?.threshold(at: at(hour), calendar: utc) == expected)
    }

    @Test("Trio state: without a schedule the fixed limit applies all day")
    func thresholdFixed() {
        let state = RemoteAutoSuspendLimit.TrioState(values: ["enabled": 1, "thresholdMgdl": 80], schedule: nil)
        #expect(state?.threshold(at: at(3), calendar: utc) == 80)
        #expect(state?.threshold(at: at(15), calendar: utc) == 80)
    }

    @Test("Scheduled limit lookup: unordered rows and edges")
    func lookup() {
        #expect(RemoteAutoSuspendLimit.threshold(day.reversed(), minutes: 359) == 75)
        #expect(RemoteAutoSuspendLimit.threshold(day, minutes: 360) == 85)
        #expect(RemoteAutoSuspendLimit.threshold(day, minutes: 1439) == 70)
        #expect(RemoteAutoSuspendLimit.threshold([], minutes: 0) == nil)
    }

    @Test("Status text")
    func statusText() {
        let fixed = RemoteAutoSuspendLimit.TrioState(values: ["enabled": 1, "thresholdMgdl": 80], schedule: nil)
        #expect(RemoteAutoSuspendLimit.statusText(fixed, now: at(12), calendar: utc) == "On · ≤ 80 mg/dL")
        let scheduled = RemoteAutoSuspendLimit.TrioState(values: ["enabled": 0, "thresholdMgdl": 80], schedule: day)
        #expect(RemoteAutoSuspendLimit.statusText(scheduled, now: at(12), calendar: utc) == "Off · ≤ 85 mg/dL now (by time of day)")
        #expect(RemoteAutoSuspendLimit.statusText(nil).hasPrefix("Not known yet"))
    }

    @Test("NSProfile decodes Trio's auto suspend fields; older profiles without them still decode")
    func profileDecoding() throws {
        let base = """
        {"defaultProfile":"default","units":"mg/dl","store":{}}
        """
        let old = try JSONDecoder().decode(NSProfile.self, from: Data(base.utf8))
        #expect(old.trioAutoInsulinSuspend == nil)
        #expect(old.trioAutoInsulinSuspendSchedule == nil)
        let withFields = """
        {"defaultProfile":"default","units":"mg/dl","store":{},
         "trioAutoInsulinSuspend":{"enabled":1,"thresholdMgdl":75},
         "trioAutoInsulinSuspendSchedule":[{"minutes":0,"mgdl":75},{"minutes":360,"mgdl":85}]}
        """
        let new = try JSONDecoder().decode(NSProfile.self, from: Data(withFields.utf8))
        #expect(new.trioAutoInsulinSuspend == ["enabled": 1, "thresholdMgdl": 75])
        #expect(new.trioAutoInsulinSuspendSchedule == [E(minutes: 0, mgdl: 75), E(minutes: 360, mgdl: 85)])
    }

    // MARK: Editor helpers

    @Test("Initial rows: Trio's schedule, its fixed limit, or 80 mg/dL")
    func initialRows() {
        let scheduled = RemoteAutoSuspendLimit.TrioState(values: ["enabled": 1, "thresholdMgdl": 80], schedule: day)
        #expect(RemoteAutoSuspendLimit.initialRows(scheduled) == day)
        let fixed = RemoteAutoSuspendLimit.TrioState(values: ["enabled": 1, "thresholdMgdl": 72], schedule: nil)
        #expect(RemoteAutoSuspendLimit.initialRows(fixed) == [E(minutes: 0, mgdl: 72)])
        #expect(RemoteAutoSuspendLimit.initialRows(nil) == [E(minutes: 0, mgdl: 80)])
    }

    @Test("Add row: +1 h, +30 min near midnight, none when full")
    func nextEntry() {
        #expect(RemoteAutoSuspendLimit.nextEntry(after: [], fallbackMgdl: 80) == E(minutes: 0, mgdl: 80))
        #expect(RemoteAutoSuspendLimit.nextEntry(after: [E(minutes: 0, mgdl: 75)], fallbackMgdl: 80) == E(minutes: 60, mgdl: 75))
        #expect(RemoteAutoSuspendLimit.nextEntry(after: [E(minutes: 0, mgdl: 75), E(minutes: 1380, mgdl: 70)], fallbackMgdl: 80) == E(minutes: 1410, mgdl: 70))
        #expect(RemoteAutoSuspendLimit.nextEntry(after: [E(minutes: 0, mgdl: 75), E(minutes: 1410, mgdl: 70)], fallbackMgdl: 80) == nil)
        #expect(RemoteAutoSuspendLimit.nextEntry(after: (0 ..< 48).map { E(minutes: $0 * 30, mgdl: 80) }, fallbackMgdl: 80) == nil)
    }

    @Test("Sorting, time and schedule texts")
    func texts() {
        #expect(RemoteAutoSuspendLimit.sorted([E(minutes: 720, mgdl: 90), E(minutes: 0, mgdl: 75)]).map(\.minutes) == [0, 720])
        #expect(RemoteAutoSuspendLimit.timeText(0) == "00:00")
        #expect(RemoteAutoSuspendLimit.timeText(1410) == "23:30")
        #expect(RemoteAutoSuspendLimit.scheduleText(day) == "00:00 75 · 06:00 85 · 22:00 70 mg/dL")
    }

    @Test("Trio's limit notes are not mistaken for suspend start/end notes")
    func notesIgnored() {
        let notes = [
            (date: at(12), note: "Automatic insulin suspend limit by time of day: 00:00 75 · 06:00 85 mg/dL (LoopFollow)"),
            (date: at(12, 5), note: "Automatic insulin suspend limit 80 → 72 mg/dL (LoopFollow)"),
        ]
        #expect(AutoInsulinSuspend.intervals(notes: notes, tempBasalStarts: [], now: at(13)).isEmpty)
    }

    // MARK: Range 60–140 mg/dL

    @Test("Schedules with limits above 100 are valid")
    func highSchedule() {
        #expect(RemoteAutoSuspendLimit.problem([E(minutes: 0, mgdl: 110), E(minutes: 1320, mgdl: 140)]) == nil)
        #expect(RemoteAutoSuspendLimit.commandProblem(threshold: 140, schedule: nil) == nil)
        #expect(RemoteAutoSuspendLimit.commandProblem(threshold: 141, schedule: nil) == "The limit must be 60–140 mg/dL.")
    }

    @Test("Trio state with a limit above 100 is shown as is")
    func highStatus() {
        let state = RemoteAutoSuspendLimit.TrioState(values: ["enabled": 1, "thresholdMgdl": 130], schedule: nil)
        #expect(RemoteAutoSuspendLimit.statusText(state, now: at(12), calendar: utc) == "On · ≤ 130 mg/dL")
        #expect(RemoteAutoSuspendLimit.initialRows(state) == [E(minutes: 0, mgdl: 130)])
    }
}

