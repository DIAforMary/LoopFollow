// LoopFollow
// MealNameTests.swift

import Foundation
@testable import LoopFollow
import Testing

/// Fork (libre-1min-display): meal name of a carb entry.
struct MealNameTests {
    private typealias Entry = [String: AnyObject]
    private let mealID = "11111111-1111-4111-8111-111111111111"

    private func trioEntry(notes: String?, carbs: Double = 40, fat: Double = 0, fpuID: String? = nil) -> Entry {
        var entry: Entry = [
            "_id": "ns-meal" as AnyObject,
            "id": mealID as AnyObject,
            "enteredBy": "Trio" as AnyObject,
            "eventType": "Carb Correction" as AnyObject,
            "carbs": carbs as AnyObject,
            "fat": fat as AnyObject,
            "protein": 0.0 as AnyObject,
        ]
        if let notes { entry["notes"] = notes as AnyObject }
        if let fpuID { entry["fpuID"] = fpuID as AnyObject }
        return entry
    }

    // MARK: Sending

    @Test("Name for the command is trimmed and on one line")
    func forCommand() {
        #expect(MealName.forCommand("  Pizza ") == "Pizza")
        #expect(MealName.forCommand("Pasta\nSalad") == "Pasta Salad")
        #expect(MealName.forCommand("") == nil)
        #expect(MealName.forCommand("   ") == nil)
        #expect(MealName.forCommand(nil) == nil)
    }

    @Test("Name for the command leaves room for Trio's 📡 marker")
    func forCommandLimit() {
        let name = MealName.forCommand(String(repeating: "x", count: 80))
        #expect(name?.count == MealName.maximumLength - 2)
        #expect(name?.hasSuffix("…") == true)
        let exact = String(repeating: "y", count: MealName.maximumLength - 2)
        #expect(MealName.forCommand(exact) == exact)
    }

    @Test("meal command carries meal_name only when there is one")
    func payload() throws {
        let named = CommandPayload(user: "u", commandType: .meal, timestamp: 0, carbs: 40, mealName: "Pizza")
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(named)) as? [String: Any]
        #expect(json?["meal_name"] as? String == "Pizza")
        #expect(json?["carbs"] as? Int == 40)

        let plain = CommandPayload(user: "u", commandType: .meal, timestamp: 0, carbs: 40)
        let plainJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(plain)) as? [String: Any]
        #expect(plainJSON?["meal_name"] == nil)
    }

    // MARK: Showing

    @Test("Display strips Trio's 📡 marker")
    func display() {
        #expect(MealName.display("📡 Pizza") == "Pizza")
        #expect(MealName.display("📡") == nil)
        #expect(MealName.display(" 📡  ") == nil)
        #expect(MealName.display("2× Pizza, Apple") == "2× Pizza, Apple")
        #expect(MealName.display(nil) == nil)
        #expect(MealName.display("") == nil)
        #expect(MealName.display("Pizza 📡") == "Pizza 📡")
    }

    @Test("Trio meal note is the name; Loop's food type otherwise")
    func displayFromTreatments() {
        let meal = TrioMealTreatment(nightscoutEntry: trioEntry(notes: "📡 Pizza"), date: 0)
        #expect(MealName.display(trioMeal: meal, loopCarb: nil) == "Pizza")
        let loop = LoopCarbTreatment(nightscoutEntry: [
            "enteredBy": "loop://iPhone" as AnyObject,
            "eventType": "Carb Correction" as AnyObject,
            "syncIdentifier": "abc" as AnyObject,
            "carbs": NSNumber(value: 30),
            "foodType": "🍕" as AnyObject,
        ], date: 0)
        #expect(MealName.display(trioMeal: nil, loopCarb: loop) == "🍕")
        #expect(MealName.display(trioMeal: nil, loopCarb: nil) == nil)
    }

    @Test("Treatments list: \"Carbs • Pizza\"")
    func listSubtitle() {
        let named = Treatment.historyEntries(from: trioEntry(notes: "2× Pizza, Apple"), date: 100) { 120 }
        #expect(named.carb?.subtitle == "Carbs • 2× Pizza, Apple")
        let remote = Treatment.historyEntries(from: trioEntry(notes: "📡 Pasta"), date: 100) { 120 }
        #expect(remote.carb?.subtitle == "Carbs • Pasta")
        let marker = Treatment.historyEntries(from: trioEntry(notes: "📡"), date: 100) { 120 }
        #expect(marker.carb?.subtitle == "Carbs")
        let none = Treatment.historyEntries(from: trioEntry(notes: nil), date: 100) { 120 }
        #expect(none.carb?.subtitle == "Carbs")
    }

    @Test("Treatments list: fat/protein-only meal keeps the grams first")
    func listSubtitleFatOnly() {
        let result = Treatment.historyEntries(from: trioEntry(notes: "Cheese", carbs: 0, fat: 20), date: 100) { 120 }
        #expect(result.carb?.subtitle == "20 g fat • Cheese")
    }

    @Test("Treatments list: FPU child stays \"Carbs • FPU\"")
    func listSubtitleFPUChild() {
        let result = Treatment.historyEntries(from: trioEntry(notes: "Pizza", fpuID: mealID), date: 100) { 120 }
        #expect(result.carb?.subtitle == "Carbs • FPU")
    }

    @Test("Chart pill shows the name between grams and time")
    func pill() {
        #expect(BGChartModel.carbPillText(grams: 40, name: "Pizza", time: "12:00") == "Carbs\n40g\nPizza\n12:00")
        #expect(BGChartModel.carbPillText(grams: 40, name: nil, time: "12:00") == "Carbs\n40g\n12:00")
        #expect(BGChartModel.carbPillText(grams: 40, name: "", time: "12:00") == "Carbs\n40g\n12:00")
    }

    // MARK: Deeper edge cases

    @Test("Command name: tabs and carriage returns")
    func forCommandWhitespace() {
        #expect(MealName.forCommand("\tPizza\t") == "Pizza")
        #expect(MealName.forCommand("Pizza\r\nSalad") == "Pizza  Salad" || MealName.forCommand("Pizza\r\nSalad") == "Pizza Salad")
        #expect(MealName.forCommand("\n\n") == nil)
    }

    @Test("Command name: one over the limit is cut, emoji count as one character")
    func forCommandBoundary() {
        let limit = MealName.maximumLength - 2
        let over = String(repeating: "a", count: limit + 1)
        let cut = MealName.forCommand(over)
        #expect(cut?.count == limit)
        #expect(cut == String(repeating: "a", count: limit - 1) + "…")
        let emoji = String(repeating: "🍕", count: limit)
        #expect(MealName.forCommand(emoji) == emoji)
    }

    @Test("Display: marker without space and multiline notes")
    func displayVariants() {
        #expect(MealName.display("📡Pizza") == "Pizza")
        #expect(MealName.display("\n📡 Pizza\n") == "Pizza")
        #expect(MealName.display("📡 📡") == "📡")
    }

    @Test("Display: Trio note wins over Loop food type")
    func displayPrecedence() {
        let meal = TrioMealTreatment(nightscoutEntry: trioEntry(notes: "Pasta"), date: 0)
        let loop = LoopCarbTreatment(nightscoutEntry: [
            "enteredBy": "loop://iPhone" as AnyObject,
            "eventType": "Carb Correction" as AnyObject,
            "syncIdentifier": "abc" as AnyObject,
            "carbs": NSNumber(value: 30),
            "foodType": "🍕" as AnyObject,
        ], date: 0)
        #expect(MealName.display(trioMeal: meal, loopCarb: loop) == "Pasta")
        // A Trio meal with only the 📡 marker falls back to Loop's food type.
        let marker = TrioMealTreatment(nightscoutEntry: trioEntry(notes: "📡"), date: 0)
        #expect(MealName.display(trioMeal: marker, loopCarb: loop) == "🍕")
    }

    @Test("Trio's foodType is used when notes is missing")
    func foodTypeFallback() {
        var entry = trioEntry(notes: nil)
        entry["foodType"] = "Soup" as AnyObject
        let result = Treatment.historyEntries(from: entry, date: 100) { 120 }
        #expect(result.carb?.subtitle == "Carbs • Soup")
    }

    @Test("Meal Bolus from Trio: carb entry named, bolus entry unchanged")
    func mealBolus() {
        let entry: Entry = [
            "_id": "mb" as AnyObject,
            "eventType": "Meal Bolus" as AnyObject,
            "carbs": 30.0 as AnyObject,
            "insulin": 2.5 as AnyObject,
            "notes": "Pizza" as AnyObject,
        ]
        let result = Treatment.historyEntries(from: entry, date: 100) { 120 }
        #expect(result.carb?.subtitle == "Carbs")
        #expect(result.bolus?.subtitle == "Bolus")
    }

    @Test("Loop carb entry shows its food type in the list")
    func loopSubtitle() {
        let entry: Entry = [
            "_id": "lc" as AnyObject,
            "enteredBy": "loop://iPhone" as AnyObject,
            "eventType": "Carb Correction" as AnyObject,
            "syncIdentifier": "abc" as AnyObject,
            "carbs": NSNumber(value: 30),
            "foodType": "🌮" as AnyObject,
        ]
        let result = Treatment.historyEntries(from: entry, date: 100) { 120 }
        #expect(result.carb?.subtitle == "Carbs • 🌮")
    }

    @Test("meal_name is encoded with the snake_case key next to the other meal fields")
    func payloadKeys() throws {
        let payload = CommandPayload(
            user: "u", commandType: .meal, timestamp: 1, carbs: 40, protein: 5, fat: 10,
            scheduledTime: 2, mealName: "📡-free name"
        )
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(payload)) as? [String: Any]
        #expect(json?["meal_name"] as? String == "📡-free name")
        #expect(json?["mealName"] == nil)
        #expect(json?["protein"] as? Int == 5)
        #expect(json?["fat"] as? Int == 10)
        #expect(json?["scheduled_time"] as? Double == 2)
    }

    @Test("Same maximum length as the Trio test branch")
    func maximumLength() {
        #expect(MealName.maximumLength == 50)
        #expect(MealName.remoteMarker == "📡")
    }

    // MARK: Meal name on the dashboard chart

    @Test("Chart label: grams only, with absorption, with meal name")
    func carbLabel() {
        #expect(BGChartModel.carbLabel(grams: 40, absorptionHours: nil, mealName: nil) == "40")
        #expect(BGChartModel.carbLabel(grams: 40, absorptionHours: 3, mealName: nil) == "40 3h")
        #expect(BGChartModel.carbLabel(grams: 40, absorptionHours: nil, mealName: "Pizza") == "40\nPizza")
        #expect(BGChartModel.carbLabel(grams: 40, absorptionHours: 3, mealName: "📡 Pizza") == "40 3h\nPizza")
    }

    @Test("Chart label: blank or marker-only name adds no line")
    func carbLabelBlank() {
        #expect(BGChartModel.carbLabel(grams: 25, absorptionHours: nil, mealName: "") == "25")
        #expect(BGChartModel.carbLabel(grams: 25, absorptionHours: nil, mealName: "   ") == "25")
        #expect(BGChartModel.carbLabel(grams: 25, absorptionHours: nil, mealName: "📡") == "25")
    }

    @Test("Chart name: cut at 14 characters with …, exactly 14 kept")
    func chartName() {
        #expect(MealName.chartLength == 14)
        #expect(MealName.chartName("Pizza Margherita") == "Pizza Margher…")
        #expect(MealName.chartName("Pizza Margher…")?.count == 14)
        #expect(MealName.chartName("12345678901234") == "12345678901234")
        #expect(MealName.chartName("2× Pizza, Apple") == "2× Pizza, App…")
        #expect(MealName.chartName("🍕🍕🍕") == "🍕🍕🍕")
        #expect(MealName.chartName(nil) == nil)
    }

    @Test("Chart name: line breaks become spaces (one line under the dot)")
    func chartNameOneLine() {
        #expect(MealName.chartName("Pizza\nSalad") == "Pizza Salad")
    }

    @Test("Chart label from a Trio carb treatment shows its preset name")
    func carbLabelFromTreatment() {
        let entry = Treatment.historyEntries(from: trioEntry(notes: "2× Pizza"), date: 100) { 120 }
        let name = MealName.display(trioMeal: entry.carb?.trioMeal, loopCarb: entry.carb?.loopCarb)
        #expect(BGChartModel.carbLabel(grams: 40, absorptionHours: nil, mealName: name) == "40\n2× Pizza")
    }
}
