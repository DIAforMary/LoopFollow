// LoopFollow
// NotLoopingTitleTests.swift

import Foundation
@testable import LoopFollow
import Testing

/// Fork feature (libre-1min-display): title of the red Not Looping card on the lock screen.
struct NotLoopingTitleTests {
    private func snapshot(autoSuspended: Bool) -> GlucoseSnapshot {
        GlucoseSnapshot(
            glucose: 74, delta: -2, trend: .flat, updatedAt: Date(timeIntervalSince1970: 1_790_000_000),
            iob: nil, cob: nil, projected: nil, unit: .mgdl,
            isNotLooping: true, isAutoInsulinSuspended: autoSuspended
        )
    }

    @Test("An automatic insulin suspend is named with the current glucose")
    func automaticSuspend() {
        let title = snapshot(autoSuspended: true).notLoopingTitle(glucoseText: "74")
        #expect(title == "Automatic Insulin Suspend below 74 - Not Looping")
    }

    @Test("The glucose text keeps the display unit's format")
    func mmolText() {
        let title = snapshot(autoSuspended: true).notLoopingTitle(glucoseText: "4.1")
        #expect(title == "Automatic Insulin Suspend below 4.1 - Not Looping")
    }

    @Test("Without an automatic suspend the title stays Not Looping")
    func otherReasons() {
        #expect(snapshot(autoSuspended: false).notLoopingTitle(glucoseText: "74") == "Not Looping")
    }

    @Test("The suspend state reaches the lock screen", arguments: [true, false])
    func roundTrip(autoSuspended: Bool) throws {
        let data = try JSONEncoder().encode(snapshot(autoSuspended: autoSuspended))
        let decoded = try JSONDecoder().decode(GlucoseSnapshot.self, from: data)
        #expect(decoded.isAutoInsulinSuspended == autoSuspended)
    }

    @Test("A state without the field, from an older build, reads as Not Looping")
    func missingField() throws {
        let encoded = try JSONEncoder().encode(snapshot(autoSuspended: true))
        var object = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object["isAutoInsulinSuspended"] = nil
        let data = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(GlucoseSnapshot.self, from: data)
        #expect(!decoded.isAutoInsulinSuspended)
        #expect(decoded.notLoopingTitle(glucoseText: "74") == "Not Looping")
    }

    @Test("The renewal overlay copy keeps the suspend state")
    func renewalCopy() {
        #expect(snapshot(autoSuspended: true).withRenewalOverlay(true).isAutoInsulinSuspended)
    }

    @Test("Starting or ending the suspend counts as a change, so the card is updated")
    func changeIsDetected() {
        #expect(snapshot(autoSuspended: true) != snapshot(autoSuspended: false))
    }
}
