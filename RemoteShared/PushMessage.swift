// LoopFollow
// PushMessage.swift

import Foundation

struct EncryptedPushMessage: Encodable {
    let aps: APSPayload
    let encryptedData: String

    init(encryptedData: String, commandType: TRCCommandType) {
        self.encryptedData = encryptedData
        aps = APSPayload(alert: "Remote Command: \(commandType.displayName)")
    }

    struct APSPayload: Encodable {
        let contentAvailable: Int = 1
        let interruptionLevel: String = "time-sensitive"
        let alert: String

        enum CodingKeys: String, CodingKey {
            case contentAvailable = "content-available"
            case interruptionLevel = "interruption-level"
            case alert
        }
    }

    enum CodingKeys: String, CodingKey {
        case aps
        case encryptedData = "encrypted_data"
    }
}

struct CommandPayload: Encodable {
    var user: String
    var commandType: TRCCommandType
    var timestamp: TimeInterval

    var bolusAmount: Decimal?
    var target: Int?
    var duration: Int?
    var carbs: Int?
    var protein: Int?
    var fat: Int?
    var overrideName: String?
    var scheduledTime: TimeInterval?
    var commandID: String?
    var mealID: String?
    /// Newest Nightscout treatment `_id` the sender had seen; Trio rejects bolus and meal commands when newer insulin or carbs exist.
    var knownThroughID: String?
    var profileName: String?
    var originalProfileName: String?
    var baseFingerprint: String?
    var profile: TherapyProfileValues?
    var scheduledSwitches: [ScheduledProfileSwitch]?
    /// Fork (libre-1min-display): on/off for `set_auto_insulin_pause`.
    var enabled: Bool?
    /// Fork (libre-1min-display): automatic insulin suspend limit (mg/dL) and
    /// limit by time of day (empty = remove it) for `set_auto_insulin_pause`.
    var autoThreshold: Int?
    var autoThresholdSchedule: [RemoteThresholdEntry]?
    /// Fork (libre-1min-display): new basal rates for `set_basal_schedule`.
    var basalSchedule: [RemoteBasalEntry]?
    /// Fork (libre-1min-display): fingerprint of the basal rates that were edited.
    var basalFingerprint: String?
    /// Fork (libre-1min-display): changed algorithm settings for `set_algorithm_settings`.
    var algorithmSettings: [String: String]?
    /// Fork (libre-1min-display): fingerprint of the algorithm settings that were shown.
    var algorithmFingerprint: String?
    /// Fork (libre-1min-display): "isf", "carbRatio" or "target" for `set_therapy_schedule`.
    var therapyScheduleKind: String?
    var therapySchedule: [RemoteTherapyEntry]?
    var therapyFingerprint: String?
    /// Fork (libre-1min-display): meal name for `meal` (Trio stores it as the note).
    var mealName: String?
    var returnNotification: ReturnNotificationInfo?

    var apnsCollapseID: String {
        if commandType.usesCommandIDAsCollapseID, let commandID {
            return commandID
        }
        return commandType.rawValue
    }

    enum CodingKeys: String, CodingKey {
        case user
        case commandType = "command_type"
        case timestamp
        case bolusAmount = "bolus_amount"
        case target
        case duration
        case carbs
        case protein
        case fat
        case overrideName
        case scheduledTime = "scheduled_time"
        case commandID = "command_id"
        case mealID = "meal_id"
        case knownThroughID = "known_through_id"
        case profileName = "profile_name"
        case originalProfileName = "original_profile_name"
        case baseFingerprint = "base_fingerprint"
        case profile
        case scheduledSwitches = "scheduled_switches"
        case enabled
        case autoThreshold = "auto_threshold"
        case autoThresholdSchedule = "auto_threshold_schedule"
        case basalSchedule = "basal_schedule"
        case basalFingerprint = "basal_fingerprint"
        case algorithmSettings = "algorithm_settings"
        case algorithmFingerprint = "algorithm_fingerprint"
        case therapyScheduleKind = "therapy_schedule_kind"
        case therapySchedule = "therapy_schedule"
        case therapyFingerprint = "therapy_fingerprint"
        case mealName = "meal_name"
        case returnNotification = "return_notification"
    }
}

/// Fork (libre-1min-display): one row of Trio's automatic insulin suspend
/// limit schedule: from `minutes` after midnight, `mgdl`.
struct RemoteThresholdEntry: Codable, Equatable, Hashable {
    var minutes: Int
    var mgdl: Int
}

/// Fork (libre-1min-display): one basal rate for `set_basal_schedule`: start in
/// minutes after midnight, rate in milliunits per hour (0.85 U/h = 850).
struct RemoteBasalEntry: Codable, Equatable, Hashable {
    var minutes: Int
    var milliunits: Int
}

/// Fork (libre-1min-display): one ISF / carb ratio / target entry for
/// `set_therapy_schedule`: start in minutes after midnight, value as text
/// ("50", "12.5"); glucose always in mg/dL.
struct RemoteTherapyEntry: Codable, Equatable, Hashable {
    var minutes: Int
    var value: String
}
