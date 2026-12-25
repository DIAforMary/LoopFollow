// LoopFollow
// RemoteBasalSchedule.swift

import CryptoKit
import Foundation

/// Fork feature (branch `libre-1min-display`): rules for changing Trio's basal
/// rates from LoopFollow (`set_basal_schedule`). Trio checks everything again
/// (and also against Max Basal and the rates its pump supports); these checks
/// only catch mistakes before sending.
enum RemoteBasalSchedule {
    static let maximumEntries = 48
    static let step = 50 // milliunits: 0.05 U/h
    static let minimumMilliunits = 50
    static let maximumMilliunits = 30000

    /// Fingerprint: "0:850;360:1100;…" hashed with SHA-256, first 16 hex
    /// characters. Must equal Trio's `RemoteBasalSchedule.fingerprint`.
    static func fingerprint(_ entries: [RemoteBasalEntry]) -> String {
        let canonical = entries
            .sorted { $0.minutes < $1.minutes }
            .map { "\($0.minutes):\($0.milliunits)" }
            .joined(separator: ";")
        let digest = SHA256.hash(data: Data(canonical.utf8))
        return String(digest.map { String(format: "%02x", $0) }.joined().prefix(16))
    }

    static func milliunits(_ rate: Double) -> Int {
        Int((rate * 1000).rounded())
    }

    /// Trio's current basal rates from the profile it uploaded to Nightscout.
    static func entries(from schedule: [ProfileManager.TimeValue<Double>]) -> [RemoteBasalEntry] {
        schedule
            .map { RemoteBasalEntry(minutes: $0.timeAsSeconds / 60, milliunits: milliunits($0.value)) }
            .sorted { $0.minutes < $1.minutes }
    }

    /// `nil` if the schedule can be sent, otherwise why not.
    static func problem(_ entries: [RemoteBasalEntry]) -> String? {
        guard !entries.isEmpty else { return "Add at least one basal rate." }
        guard entries.count <= maximumEntries else { return "At most \(maximumEntries) basal rates." }
        guard entries[0].minutes == 0 else { return "The first basal rate must start at 00:00." }
        var previous = -1
        for entry in entries {
            guard entry.minutes > previous else { return "Two basal rates start at \(timeText(entry.minutes))." }
            guard entry.minutes % 30 == 0, entry.minutes < 24 * 60 else { return "Start times must be full or half hours." }
            guard entry.milliunits >= minimumMilliunits else { return "Basal rates must be at least 0.05 U/h." }
            guard entry.milliunits <= maximumMilliunits else { return "Basal rates must be at most 30 U/h." }
            guard entry.milliunits % step == 0 else { return "Basal rates must be in steps of 0.05 U/h." }
            previous = entry.minutes
        }
        return nil
    }

    /// Sorted, with duplicates of the same start time removed (last one wins)
    /// and the first rate moved to 00:00, like Trio's editor does.
    static func normalized(_ entries: [RemoteBasalEntry]) -> [RemoteBasalEntry] {
        var byMinute: [Int: RemoteBasalEntry] = [:]
        for entry in entries {
            byMinute[entry.minutes] = entry
        }
        var sorted = byMinute.values.sorted { $0.minutes < $1.minutes }
        if !sorted.isEmpty { sorted[0].minutes = 0 }
        return sorted
    }

    /// Units per day.
    static func totalPerDay(_ entries: [RemoteBasalEntry]) -> Double {
        let sorted = entries.sorted { $0.minutes < $1.minutes }
        var total = 0
        for (index, entry) in sorted.enumerated() {
            let end = index + 1 < sorted.count ? sorted[index + 1].minutes : 24 * 60
            total += entry.milliunits * (end - entry.minutes)
        }
        return Double(total) / 60 / 1000
    }

    static func timeText(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    static func rateText(_ milliunits: Int) -> String {
        String(format: "%.2f", Double(milliunits) / 1000)
    }

    /// Lines for the confirmation, e.g. "06:00  1.10 → 1.15 U/h".
    static func changes(from old: [RemoteBasalEntry], to new: [RemoteBasalEntry]) -> [String] {
        let oldByMinute = Dictionary(old.map { ($0.minutes, $0.milliunits) }, uniquingKeysWith: { $1 })
        let newByMinute = Dictionary(new.map { ($0.minutes, $0.milliunits) }, uniquingKeysWith: { $1 })
        let minutes = Set(oldByMinute.keys).union(newByMinute.keys).sorted()
        return minutes.compactMap { minute in
            switch (oldByMinute[minute], newByMinute[minute]) {
            case let (o?, n?) where o != n: return "\(timeText(minute))  \(rateText(o)) → \(rateText(n)) U/h"
            case let (nil, n?): return "\(timeText(minute))  new: \(rateText(n)) U/h"
            case (_?, nil): return "\(timeText(minute))  removed"
            default: return nil
            }
        }
    }
}
