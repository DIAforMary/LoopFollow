// LoopFollow
// NSProfile.swift

import Foundation

struct NSProfile: Decodable {
    struct Store: Decodable {
        struct BasalEntry: Decodable {
            let value: Double
            let time: String
            let timeAsSeconds: Double
        }

        struct SensEntry: Decodable {
            let value: Double
            let time: String
            let timeAsSeconds: Double
        }

        struct CarbRatioEntry: Decodable {
            let value: Double
            let time: String
            let timeAsSeconds: Double
        }

        struct TargetEntry: Decodable {
            let value: Double
            let time: String
            let timeAsSeconds: Double
        }

        let basal: [BasalEntry]
        let sens: [SensEntry]
        let carbratio: [CarbRatioEntry]
        let target_high: [TargetEntry]?
        let target_low: [TargetEntry]?
        let timezone: String

        let units: String
    }

    let store: [String: Store]
    let defaultProfile: String
    let units: String

    let bundleIdentifier: String?
    let isAPNSProduction: Bool?
    let deviceToken: String?
    let teamID: String?
    let expirationDate: String?
    let startDate: String?
    let createdAt: String?
    let remoteCommands: [String]?

    struct TrioOverrideEntry: Decodable {
        let name: String
        let duration: Double?
        let percentage: Double?
        let target: Double?
    }

    struct LoopSettings: Decodable {
        struct LoopOverridePreset: Decodable {
            let name: String
            let duration: Int?
            let targetRange: [Double]?
            let insulinNeedsScaleFactor: Double?
            let symbol: String?
        }

        let deviceToken: String?
        let bundleIdentifier: String?
        let minimumBGGuard: Double?
        let maximumBolus: Double?
        let maximumBasalRatePerHour: Double?
        let scheduleOverride: ScheduleOverride?
        let dosingStrategy: String?
        let overridePresets: [LoopOverridePreset]?
        let dosingEnabled: Bool?

        struct ScheduleOverride: Decodable {
            let symbol: String?
            let duration: Int?
            let insulinNeedsScaleFactor: Double?
            let name: String?
        }
    }

    let trioOverrides: [TrioOverrideEntry]?
    let loopSettings: LoopSettings?
    /// Fork (libre-1min-display): Trio test branch's algorithm settings and fingerprint.
    /// `var` with a default so existing callers of the memberwise initializer keep working.
    var trioAlgorithmSettings: [String: String]? = nil
    var trioAlgorithmFingerprint: String? = nil
    /// Fork (libre-1min-display): Trio's ISF / carb ratio / target schedules (mg/dL) and fingerprints.
    var trioTherapySchedules: [String: [RemoteTherapyEntry]]? = nil
    var trioTherapyFingerprints: [String: String]? = nil
    /// Fork (libre-1min-display): Trio's automatic insulin suspend ("enabled" 0/1,
    /// "thresholdMgdl") and its limit by time of day.
    var trioAutoInsulinSuspend: [String: Int]? = nil
    var trioAutoInsulinSuspendSchedule: [RemoteThresholdEntry]? = nil

    enum CodingKeys: String, CodingKey {
        case store
        case defaultProfile
        case units
        case bundleIdentifier
        case isAPNSProduction
        case deviceToken
        case trioOverrides = "overridePresets"
        case loopSettings
        case teamID
        case expirationDate
        case startDate
        case createdAt = "created_at"
        case remoteCommands
        case trioAlgorithmSettings
        case trioAlgorithmFingerprint
        case trioTherapySchedules
        case trioTherapyFingerprints
        case trioAutoInsulinSuspend
        case trioAutoInsulinSuspendSchedule
    }
}
