// LoopFollow
// MealName.swift

import Foundation

/// Fork feature (DIAforMary/LoopFollow, branch libre-1min-display): meal name
/// of a carb entry.
///
/// Trio uploads a meal's note (typed note or the picked meal presets, e.g.
/// "2× Pizza, Apple") as `notes`/`foodType`. A meal sent from LoopFollow is
/// marked "📡" by Trio, followed by the meal name typed in LoopFollow.
enum MealName {
    /// Same limit as the DIAforMary/Trio test branch.
    static let maximumLength = 50
    static let remoteMarker = "📡"

    /// Name to send with a remote meal: trimmed, one line, at most
    /// `maximumLength - 2` characters (Trio adds "📡 "); `nil` if empty.
    static func forCommand(_ text: String?) -> String? {
        guard let text else { return nil }
        let oneLine = text.components(separatedBy: .newlines).joined(separator: " ")
        let trimmed = oneLine.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        let limit = maximumLength - 2
        return trimmed.count > limit ? String(trimmed.prefix(limit - 1)) + "…" : trimmed
    }

    /// Name to show for a meal note: without Trio's "📡" marker; `nil` if
    /// nothing is left.
    static func display(_ note: String?) -> String? {
        guard var text = note?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        if text.hasPrefix(remoteMarker) {
            text = String(text.dropFirst(remoteMarker.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text.isEmpty ? nil : text
    }

    /// Name of a carb entry in the Treatments list / chart.
    static func display(trioMeal: TrioMealTreatment?, loopCarb: LoopCarbTreatment?) -> String? {
        display(trioMeal?.note) ?? display(loopCarb?.foodType)
    }
}
