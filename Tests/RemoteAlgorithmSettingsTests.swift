// LoopFollow
// RemoteAlgorithmSettingsTests.swift

import Foundation
@testable import LoopFollow
import Testing

/// Fork (libre-1min-display, 8 Dec 2026): Trio's Settings → Algorithm changed
/// with `set_algorithm_settings`.
struct RemoteAlgorithmSettingsTests {
    private typealias R = RemoteAlgorithmSettings

    /// Must be the same 39 keys as Trio's `RemoteAlgorithmSettings.all`.
    private let trioKeys: Set<String> = [
        "autosensMax", "autosensMin", "rewindResetsAutosens",
        "enableSMBAlways", "enableSMBWithCOB", "enableSMBWithTemptarget", "enableSMBAfterCarbs",
        "allowSMBWithHighTemptarget", "enableSMB_high_bg", "enableSMB_high_bg_target", "maxSMBBasalMinutes",
        "maxUAMSMBBasalMinutes", "maxDeltaBGthreshold", "bolusIncrement", "enableUAM",
        "useNewFormula", "sigmoid", "adjustmentFactor", "adjustmentFactorSigmoid", "weightPercentage", "tddAdjBasal",
        "highTemptargetRaisesSensitivity", "lowTemptargetLowersSensitivity", "sensitivityRaisesTarget",
        "resistanceLowersTarget", "halfBasalExerciseTarget",
        "maxDailySafetyMultiplier", "currentBasalSafetyMultiplier", "useCustomPeakTime", "insulinPeakTime", "dia",
        "skipNeutralTemps", "unsuspendIfNoTemp", "smbDeliveryRatio", "smbInterval", "min5mCarbimpact",
        "remainingCarbsFraction", "remainingCarbsCap", "noisyCGMTargetMultiplier",
    ]

    @Test("Same settings as Trio, each once, in Trio's five sections") func coverage() {
        let keys = R.allItems.map(\.key)
        #expect(keys.count == 39)
        #expect(Set(keys) == trioKeys)
        #expect(R.sections.map(\.title) == ["Autosens", "Super Micro Bolus (SMB)", "Dynamic Settings", "Target Behavior", "Additionals"])
    }

    @Test("Every number has a valid range and step") func ranges() {
        for item in R.allItems {
            if case let .decimal(min, max, step, _) = item.kind {
                #expect(min < max, "\(item.key)")
                #expect(step > 0, "\(item.key)")
            }
        }
    }

    @Test("Ranges as in Trio's screens (samples)") func trioRanges() {
        #expect(R.item("autosensMax")?.kind == .decimal(min: 0.5, max: 2, step: Decimal(string: "0.05")!, unit: "×"))
        #expect(R.item("maxSMBBasalMinutes")?.kind == .decimal(min: 15, max: 180, step: 5, unit: "min"))
        #expect(R.item("dia")?.kind == .decimal(min: 5, max: 10, step: Decimal(string: "0.5")!, unit: "h"))
        #expect(R.item("halfBasalExerciseTarget")?.kind == .decimal(min: 105, max: 300, step: 5, unit: "mg/dL"))
    }

    // MARK: Checks before sending

    @Test("Valid changes can be sent") func valid() {
        #expect(R.problem(["autosensMax": "1.3", "enableUAM": "true", "dia": "7.5"]) == nil)
        #expect(R.problem(["autosensMax": "0.5"]) == nil)
        #expect(R.problem(["autosensMax": "2"]) == nil)
    }

    @Test("Not sent: nothing, unknown setting, wrong type, out of range, off-step") func invalid() {
        #expect(R.problem([:]) != nil)
        #expect(R.problem(["maxIOB": "10"]) != nil)
        #expect(R.problem(["enableUAM": "yes"]) != nil)
        #expect(R.problem(["autosensMax": "x"]) != nil)
        #expect(R.problem(["autosensMax": "2.05"]) != nil)
        #expect(R.problem(["maxSMBBasalMinutes": "47"]) != nil)
        #expect(R.problem(["dia": "4.5"]) != nil)
    }

    // MARK: Editing

    @Test("Stepping stays on the grid and within the range") func stepping() throws {
        let autosens = try #require(R.item("autosensMax"))
        #expect(R.stepped("1.2", item: autosens, up: true) == "1.25")
        #expect(R.stepped("1.2", item: autosens, up: false) == "1.15")
        #expect(R.stepped("2", item: autosens, up: true) == "2")
        #expect(R.stepped("0.5", item: autosens, up: false) == "0.5")
        let dia = try #require(R.item("dia"))
        #expect(R.stepped("7.5", item: dia, up: true) == "8")
    }

    @Test("Canonical numbers like Trio (no trailing zeros, max. 3 decimals)") func canonical() {
        #expect(R.text(Decimal(string: "1.20")!) == "1.2")
        #expect(R.text(30) == "30")
        #expect(R.text(Decimal(0.35)) == "0.35")
        #expect(R.text(Decimal(string: "0.1234")!) == "0.123")
    }

    @Test("Only changed values are sent; confirmation lists them") func changes() {
        let current = ["autosensMax": "1.2", "enableUAM": "false", "dia": "10"]
        let edited = ["autosensMax": "1.3", "enableUAM": "false", "dia": "10"]
        let changes = R.changes(edited: edited, current: current)
        #expect(changes == ["autosensMax": "1.3"])
        #expect(R.changeLines(changes, current: current) == ["Autosens Max: 1.2 → 1.3"])
        let more = ["enableUAM": "true", "dia": "8"]
        #expect(R.changeLines(more, current: current) == ["Enable UAM: off → on", "Duration of Insulin Action: 10 h → 8 h"])
    }

    // MARK: Command and profile

    @Test("The command JSON has the fields Trio expects") func commandJSON() throws {
        let payload = CommandPayload(
            user: "LoopFollow",
            commandType: .setAlgorithmSettings,
            timestamp: 1_800_000_000,
            algorithmSettings: ["autosensMax": "1.3"],
            algorithmFingerprint: "0123456789abcdef"
        )
        let json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(payload)) as? [String: Any])
        #expect(json["command_type"] as? String == "set_algorithm_settings")
        #expect(json["algorithm_settings"] as? [String: String] == ["autosensMax": "1.3"])
        #expect(json["algorithm_fingerprint"] as? String == "0123456789abcdef")
        #expect(TRCCommandType.setAlgorithmSettings.displayName == "Algorithm Settings")
    }

    @Test("Values and fingerprint are read from Trio's Nightscout profile") func profile() throws {
        let json = #"""
        {"defaultProfile":"default","units":"mg/dl",
         "store":{"default":{"basal":[{"value":0.85,"time":"00:00","timeAsSeconds":0}],
           "sens":[{"value":50,"time":"00:00","timeAsSeconds":0}],
           "carbratio":[{"value":10,"time":"00:00","timeAsSeconds":0}],
           "timezone":"Europe/Vienna","units":"mg/dl"}},
         "trioAlgorithmSettings":{"autosensMax":"1.2","enableUAM":"true"},
         "trioAlgorithmFingerprint":"0123456789abcdef"}
        """#
        let profile = try JSONDecoder().decode(NSProfile.self, from: Data(json.utf8))
        #expect(profile.trioAlgorithmSettings == ["autosensMax": "1.2", "enableUAM": "true"])
        #expect(profile.trioAlgorithmFingerprint == "0123456789abcdef")
    }

    @Test("A profile without these fields (original Trio) still loads") func profileWithoutFields() throws {
        let json = #"""
        {"defaultProfile":"default","units":"mg/dl",
         "store":{"default":{"basal":[],"sens":[],"carbratio":[],"timezone":"UTC","units":"mg/dl"}}}
        """#
        let profile = try JSONDecoder().decode(NSProfile.self, from: Data(json.utf8))
        #expect(profile.trioAlgorithmSettings == nil)
        #expect(profile.trioAlgorithmFingerprint == nil)
    }
}
