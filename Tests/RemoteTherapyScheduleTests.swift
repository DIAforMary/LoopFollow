// LoopFollow
// RemoteTherapyScheduleTests.swift

import Foundation
@testable import LoopFollow
import Testing

/// Fork (libre-1min-display, 9 Dec 2026): Trio's ISF, carb ratios and glucose
/// targets sent with `set_therapy_schedule`.
struct RemoteTherapyScheduleTests {
    private typealias R = RemoteTherapySchedule
    private typealias E = RemoteTherapyEntry

    @Test("Same three schedules and ranges as Trio's editors") func kindsAndRanges() {
        #expect(R.Kind.allCases.map(\.rawValue) == ["isf", "carbRatio", "target"])
        #expect(R.Kind.isf.range == (9, 540, 1))
        #expect(R.Kind.carbRatio.range == (1, 50, Decimal(string: "0.1")!))
        #expect(R.Kind.target.range == (72, 180, 1))
    }

    @Test("Valid schedules can be sent") func valid() {
        #expect(R.problem([E(minutes: 0, value: "50"), E(minutes: 360, value: "45")], kind: .isf) == nil)
        #expect(R.problem([E(minutes: 0, value: "10"), E(minutes: 720, value: "12.5")], kind: .carbRatio) == nil)
        #expect(R.problem([E(minutes: 0, value: "100")], kind: .target) == nil)
        #expect(R.problem((0 ..< 48).map { E(minutes: $0 * 30, value: "50") }, kind: .isf) == nil)
    }

    @Test("Not sent: out of range or off-step values") func values() {
        #expect(R.problem([E(minutes: 0, value: "8")], kind: .isf) != nil)
        #expect(R.problem([E(minutes: 0, value: "541")], kind: .isf) != nil)
        #expect(R.problem([E(minutes: 0, value: "50.5")], kind: .isf) != nil)
        #expect(R.problem([E(minutes: 0, value: "0.9")], kind: .carbRatio) != nil)
        #expect(R.problem([E(minutes: 0, value: "12.55")], kind: .carbRatio) != nil)
        #expect(R.problem([E(minutes: 0, value: "71")], kind: .target) != nil)
        #expect(R.problem([E(minutes: 0, value: "181")], kind: .target) != nil)
        #expect(R.problem([E(minutes: 0, value: "x")], kind: .target) != nil)
    }

    @Test("Not sent: empty, not at 00:00, duplicates, not on half hours, too many") func structure() {
        #expect(R.problem([], kind: .isf) != nil)
        #expect(R.problem([E(minutes: 30, value: "50")], kind: .isf) != nil)
        #expect(R.problem([E(minutes: 0, value: "50"), E(minutes: 0, value: "55")], kind: .isf) != nil)
        #expect(R.problem([E(minutes: 0, value: "50"), E(minutes: 45, value: "55")], kind: .isf) != nil)
        #expect(R.problem((0 ..< 49).map { E(minutes: $0 * 30, value: "50") }, kind: .isf) != nil)
    }

    @Test("Normalized like Trio's editors") func normalized() {
        let messy = [E(minutes: 720, value: "12"), E(minutes: 60, value: "10"), E(minutes: 720, value: "13")]
        #expect(R.normalized(messy) == [E(minutes: 0, value: "10"), E(minutes: 720, value: "13")])
    }

    @Test("Stepping stays on Trio's grid and within the range") func stepping() {
        #expect(R.stepped("10", kind: .carbRatio, up: true) == "10.1")
        #expect(R.stepped("10", kind: .carbRatio, up: false) == "9.9")
        #expect(R.stepped("50", kind: .carbRatio, up: true) == "50")
        #expect(R.stepped("9", kind: .isf, up: false) == "9")
        #expect(R.stepped("100", kind: .target, up: true) == "101")
    }

    @Test("Display in mg/dL or mmol/L; carb ratio in g/U") func display() {
        #expect(R.display("50", kind: .isf, mmol: false) == "50 mg/dL/U")
        #expect(R.display("54", kind: .isf, mmol: true) == "3.0 mmol/L/U")
        #expect(R.display("100", kind: .target, mmol: false) == "100 mg/dL")
        #expect(R.display("108", kind: .target, mmol: true) == "6.0 mmol/L")
        #expect(R.display("12.5", kind: .carbRatio, mmol: true) == "12.5 g/U")
    }

    @Test("Confirmation lists only what changes") func changes() {
        let old = [E(minutes: 0, value: "50"), E(minutes: 360, value: "45"), E(minutes: 720, value: "48")]
        let new = [E(minutes: 0, value: "50"), E(minutes: 360, value: "42"), E(minutes: 1320, value: "55")]
        #expect(R.changes(from: old, to: new, kind: .isf, mmol: false) == [
            "06:00  45 mg/dL/U → 42 mg/dL/U",
            "12:00  removed",
            "22:00  new: 55 mg/dL/U",
        ])
        #expect(R.changes(from: old, to: old, kind: .isf, mmol: false).isEmpty)
    }

    @Test("The command JSON has the fields Trio expects") func commandJSON() throws {
        let payload = CommandPayload(
            user: "LoopFollow",
            commandType: .setTherapySchedule,
            timestamp: 1_800_000_000,
            therapyScheduleKind: "carbRatio",
            therapySchedule: [E(minutes: 0, value: "10"), E(minutes: 720, value: "12.5")],
            therapyFingerprint: "0123456789abcdef"
        )
        let json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(payload)) as? [String: Any])
        #expect(json["command_type"] as? String == "set_therapy_schedule")
        #expect(json["therapy_schedule_kind"] as? String == "carbRatio")
        #expect(json["therapy_fingerprint"] as? String == "0123456789abcdef")
        let schedule = try #require(json["therapy_schedule"] as? [[String: Any]])
        #expect(schedule.count == 2)
        #expect(schedule[1]["minutes"] as? Int == 720)
        #expect(schedule[1]["value"] as? String == "12.5")
        #expect(TRCCommandType.setTherapySchedule.displayName == "Therapy Schedule")
    }

    @Test("Schedules and fingerprints are read from Trio's Nightscout profile") func profile() throws {
        let json = #"""
        {"defaultProfile":"default","units":"mg/dl",
         "store":{"default":{"basal":[],"sens":[],"carbratio":[],"timezone":"UTC","units":"mg/dl"}},
         "trioTherapySchedules":{"isf":[{"minutes":0,"value":"50"}],"target":[{"minutes":0,"value":"100"}]},
         "trioTherapyFingerprints":{"isf":"aaaa","target":"bbbb"}}
        """#
        let profile = try JSONDecoder().decode(NSProfile.self, from: Data(json.utf8))
        #expect(profile.trioTherapySchedules?["isf"] == [E(minutes: 0, value: "50")])
        #expect(profile.trioTherapyFingerprints?["target"] == "bbbb")
    }
}
