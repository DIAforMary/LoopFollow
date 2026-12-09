// LoopFollow
// RemoteBasalScheduleTests.swift

import Foundation
@testable import LoopFollow
import Testing

/// Fork (libre-1min-display, 8 Dec 2026): basal rates sent to Trio with
/// `set_basal_schedule`.
struct RemoteBasalScheduleTests {
    private let day = [
        RemoteBasalEntry(minutes: 0, milliunits: 850),
        RemoteBasalEntry(minutes: 360, milliunits: 1100),
        RemoteBasalEntry(minutes: 720, milliunits: 900),
        RemoteBasalEntry(minutes: 1320, milliunits: 750),
    ]

    // MARK: Fingerprint (must match Trio)

    @Test("Fingerprint: same values as Trio computes (shared test vectors)") func fingerprintVectors() {
        #expect(RemoteBasalSchedule.fingerprint(day) == "12ecc1efc8022b28")
        #expect(RemoteBasalSchedule.fingerprint([RemoteBasalEntry(minutes: 0, milliunits: 1000)]) == "82224d19399f7eaa")
        var changed = day
        changed[1].milliunits = 1150
        #expect(RemoteBasalSchedule.fingerprint(changed) == "d3800f95e72c4a69")
        #expect(RemoteBasalSchedule.fingerprint(day.reversed()) == "12ecc1efc8022b28")
    }

    @Test("Current rates from the Nightscout profile (seconds, U/h as Double)") func fromProfile() {
        let schedule: [ProfileManager.TimeValue<Double>] = [
            .init(timeAsSeconds: 43200, value: 0.9),
            .init(timeAsSeconds: 0, value: 0.85),
            .init(timeAsSeconds: 21600, value: 1.1),
            .init(timeAsSeconds: 79200, value: 0.75),
        ]
        let entries = RemoteBasalSchedule.entries(from: schedule)
        #expect(entries == day)
        #expect(RemoteBasalSchedule.fingerprint(entries) == "12ecc1efc8022b28")
    }

    @Test("Rates like 0.15 or 1.15 (inexact as Double) become exact milliunits") func milliunits() {
        #expect(RemoteBasalSchedule.milliunits(0.15) == 150)
        #expect(RemoteBasalSchedule.milliunits(1.15) == 1150)
        #expect(RemoteBasalSchedule.milliunits(0.8500000001) == 850)
    }

    // MARK: Checks before sending

    @Test("A normal day can be sent") func validDay() {
        #expect(RemoteBasalSchedule.problem(day) == nil)
    }

    @Test("Not sent: empty, too many, not starting at 00:00, duplicates, not on half hours") func structure() {
        #expect(RemoteBasalSchedule.problem([]) != nil)
        #expect(RemoteBasalSchedule.problem((0 ..< 49).map { RemoteBasalEntry(minutes: $0 * 30, milliunits: 500) }) != nil)
        #expect(RemoteBasalSchedule.problem([RemoteBasalEntry(minutes: 30, milliunits: 500)]) != nil)
        #expect(RemoteBasalSchedule.problem([RemoteBasalEntry(minutes: 0, milliunits: 500), RemoteBasalEntry(minutes: 0, milliunits: 600)]) != nil)
        #expect(RemoteBasalSchedule.problem([RemoteBasalEntry(minutes: 0, milliunits: 500), RemoteBasalEntry(minutes: 45, milliunits: 600)]) != nil)
    }

    @Test("Not sent: 0 U/h, above 30 U/h, not in 0.05 steps") func rates() {
        #expect(RemoteBasalSchedule.problem([RemoteBasalEntry(minutes: 0, milliunits: 0)]) != nil)
        #expect(RemoteBasalSchedule.problem([RemoteBasalEntry(minutes: 0, milliunits: 30050)]) != nil)
        #expect(RemoteBasalSchedule.problem([RemoteBasalEntry(minutes: 0, milliunits: 830)]) != nil)
        #expect(RemoteBasalSchedule.problem([RemoteBasalEntry(minutes: 0, milliunits: 50)]) == nil)
    }

    @Test("Normalized like Trio's editor: sorted, duplicates removed, first at 00:00") func normalized() {
        let messy = [
            RemoteBasalEntry(minutes: 720, milliunits: 900),
            RemoteBasalEntry(minutes: 60, milliunits: 850),
            RemoteBasalEntry(minutes: 720, milliunits: 950),
        ]
        #expect(RemoteBasalSchedule.normalized(messy) == [
            RemoteBasalEntry(minutes: 0, milliunits: 850),
            RemoteBasalEntry(minutes: 720, milliunits: 950),
        ])
    }

    // MARK: Totals and confirmation text

    @Test("Units per day") func totals() {
        #expect(abs(RemoteBasalSchedule.totalPerDay(day) - 22.2) < 0.0001)
        #expect(RemoteBasalSchedule.totalPerDay([RemoteBasalEntry(minutes: 0, milliunits: 1000)]) == 24)
    }

    @Test("Confirmation lists only what changes") func changes() {
        var new = day
        new[1].milliunits = 1150
        new.append(RemoteBasalEntry(minutes: 1380, milliunits: 700))
        new.remove(at: 2)
        #expect(RemoteBasalSchedule.changes(from: day, to: new) == [
            "06:00  1.10 → 1.15 U/h",
            "12:00  removed",
            "23:00  new: 0.70 U/h",
        ])
        #expect(RemoteBasalSchedule.changes(from: day, to: day).isEmpty)
    }

    // MARK: Command

    @Test("The command JSON has the fields Trio expects") func commandJSON() throws {
        let payload = CommandPayload(
            user: "LoopFollow",
            commandType: .setBasalSchedule,
            timestamp: 1_800_000_000,
            basalSchedule: Array(day.prefix(2)),
            basalFingerprint: "12ecc1efc8022b28"
        )
        let data = try JSONEncoder().encode(payload)
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["command_type"] as? String == "set_basal_schedule")
        #expect(json["basal_fingerprint"] as? String == "12ecc1efc8022b28")
        let schedule = try #require(json["basal_schedule"] as? [[String: Any]])
        #expect(schedule.count == 2)
        #expect(schedule[0]["minutes"] as? Int == 0)
        #expect(schedule[0]["milliunits"] as? Int == 850)
        #expect(schedule[1]["minutes"] as? Int == 360)
        #expect(schedule[1]["milliunits"] as? Int == 1100)
        #expect(TRCCommandType.setBasalSchedule.displayName == "Basal Rates")
    }
}
