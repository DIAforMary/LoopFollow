// LoopFollow
// RemoteAutoSuspendLimit.swift

import SwiftUI

/// Fork feature (branch `libre-1min-display`): glucose limit of Trio's
/// automatic insulin suspend, fixed or by time of day, changed from LoopFollow
/// (`set_auto_insulin_pause` with `auto_threshold` / `auto_threshold_schedule`).
/// Same rules as the Trio test branch; Trio checks everything again.
enum RemoteAutoSuspendLimit {
    static let range = 60 ... 100
    static let stepMinutes = 30
    static let maximumEntries = 48
    static let defaultMgdl = 80

    /// Trio's current settings from the profile it uploaded to Nightscout.
    struct TrioState: Equatable {
        var enabled: Bool
        var thresholdMgdl: Int
        var schedule: [RemoteThresholdEntry]?

        init?(values: [String: Int]?, schedule: [RemoteThresholdEntry]?) {
            guard let values, let threshold = values["thresholdMgdl"] else { return nil }
            enabled = values["enabled"] == 1
            thresholdMgdl = threshold
            self.schedule = (schedule?.isEmpty ?? true) ? nil : schedule
        }

        /// Limit at `date` (schedule entry with the latest start at or before it).
        func threshold(at date: Date, calendar: Calendar = .current) -> Int {
            guard let schedule else { return thresholdMgdl }
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            let minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            return RemoteAutoSuspendLimit.threshold(schedule, minutes: minutes) ?? thresholdMgdl
        }
    }

    static func threshold(_ schedule: [RemoteThresholdEntry], minutes: Int) -> Int? {
        let sorted = schedule.sorted { $0.minutes < $1.minutes }
        return sorted.last(where: { $0.minutes <= minutes })?.mgdl ?? sorted.last?.mgdl
    }

    /// "On · ≤ 80 mg/dL", "Off · ≤ 75 mg/dL now (by time of day)", or a hint
    /// when Trio has not uploaded its settings yet.
    static func statusText(_ state: TrioState?, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let state else { return "Not known yet (needs Trio test build 82 or newer)" }
        let limit = state.threshold(at: now, calendar: calendar)
        return "\(state.enabled ? "On" : "Off") · ≤ \(limit) mg/dL"
            + (state.schedule != nil ? " now (by time of day)" : "")
    }

    /// `nil` if the fixed limit can be sent, otherwise why not.
    static func problem(threshold: Int) -> String? {
        range.contains(threshold) ? nil : "The limit must be \(range.lowerBound)–\(range.upperBound) mg/dL."
    }

    /// `nil` if the schedule can be sent, otherwise why not (same rules as Trio).
    static func problem(_ schedule: [RemoteThresholdEntry]) -> String? {
        guard !schedule.isEmpty, schedule.count <= maximumEntries else {
            return "The schedule needs 1 to \(maximumEntries) rows."
        }
        guard schedule[0].minutes == 0 else { return "The first row must start at 00:00." }
        for (index, entry) in schedule.enumerated() {
            guard entry.minutes >= 0, entry.minutes < 24 * 60, entry.minutes % stepMinutes == 0 else {
                return "Start times must be full or half hours (\(timeText(entry.minutes)))."
            }
            if index > 0, entry.minutes <= schedule[index - 1].minutes {
                return "Start times must be in order without duplicates (\(timeText(entry.minutes)))."
            }
            guard range.contains(entry.mgdl) else {
                return "Limit \(entry.mgdl) mg/dL at \(timeText(entry.minutes)) is outside \(range.lowerBound)–\(range.upperBound) mg/dL."
            }
        }
        return nil
    }

    /// `nil` if a limit command can be sent: at least one of both, each valid
    /// (an empty schedule removes Trio's schedule).
    static func commandProblem(threshold: Int?, schedule: [RemoteThresholdEntry]?) -> String? {
        guard threshold != nil || schedule != nil else { return "Nothing to send." }
        if let threshold, let problem = problem(threshold: threshold) { return problem }
        if let schedule, !schedule.isEmpty, let problem = problem(schedule) { return problem }
        return nil
    }

    static func sorted(_ schedule: [RemoteThresholdEntry]) -> [RemoteThresholdEntry] {
        schedule.sorted { $0.minutes < $1.minutes }
    }

    /// Row added by "Add": one hour after the last (half an hour near
    /// midnight), same limit; nil when the day is full.
    static func nextEntry(after schedule: [RemoteThresholdEntry], fallbackMgdl: Int) -> RemoteThresholdEntry? {
        guard schedule.count < maximumEntries else { return nil }
        guard let last = schedule.max(by: { $0.minutes < $1.minutes }) else {
            return RemoteThresholdEntry(minutes: 0, mgdl: fallbackMgdl)
        }
        for step in [60, stepMinutes] where last.minutes + step < 24 * 60 {
            return RemoteThresholdEntry(minutes: last.minutes + step, mgdl: last.mgdl)
        }
        return nil
    }

    /// Rows to start editing from: Trio's schedule, or one row with its
    /// fixed limit (or 80 mg/dL when Trio's settings are not known).
    static func initialRows(_ state: TrioState?) -> [RemoteThresholdEntry] {
        state?.schedule ?? [RemoteThresholdEntry(minutes: 0, mgdl: state?.thresholdMgdl ?? defaultMgdl)]
    }

    static func timeText(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    /// "00:00 75 · 06:00 85 mg/dL"
    static func scheduleText(_ schedule: [RemoteThresholdEntry]) -> String {
        schedule.map { "\(timeText($0.minutes)) \($0.mgdl)" }.joined(separator: " · ") + " mg/dL"
    }

    static var currentTrioState: TrioState? {
        TrioState(
            values: ProfileManager.shared.trioAutoInsulinSuspend,
            schedule: ProfileManager.shared.trioAutoInsulinSuspendSchedule
        )
    }
}

/// Editor for the limit by time of day (Remote → Insulin Suspend).
struct AutoSuspendLimitScheduleView: View {
    @Environment(\.presentationMode) private var presentationMode
    private let pushNotificationManager = PushNotificationManager()

    @State private var rows: [RemoteThresholdEntry] = []
    @State private var loaded = false
    @State private var isLoading = false
    @State private var message: String?
    @State private var confirmSend = false
    @State private var confirmRemove = false

    private static let startTimes = Array(stride(from: 0, to: 24 * 60, by: RemoteAutoSuspendLimit.stepMinutes))

    var body: some View {
        Form {
            Section {
                ForEach(rows.indices, id: \.self) { index in
                    HStack {
                        if index == 0 {
                            Text("00:00")
                        } else {
                            Picker("", selection: $rows[index].minutes) {
                                ForEach(Self.startTimes, id: \.self) { minutes in
                                    Text(RemoteAutoSuspendLimit.timeText(minutes)).tag(minutes)
                                }
                            }
                            .labelsHidden()
                            .fixedSize()
                        }
                        Spacer()
                        Stepper(value: $rows[index].mgdl, in: RemoteAutoSuspendLimit.range) {
                            Text("≤ \(rows[index].mgdl) mg/dL").frame(maxWidth: .infinity, alignment: .trailing)
                        }
                    }
                }
                .onDelete { offsets in rows.remove(atOffsets: IndexSet(offsets.filter { $0 > 0 })) }
                Button("Add") {
                    if let next = RemoteAutoSuspendLimit.nextEntry(after: rows, fallbackMgdl: RemoteAutoSuspendLimit.defaultMgdl) {
                        rows.append(next)
                    }
                }
                .disabled(RemoteAutoSuspendLimit.nextEntry(after: rows, fallbackMgdl: RemoteAutoSuspendLimit.defaultMgdl) == nil)
            } header: {
                Text("Trio: \(RemoteAutoSuspendLimit.statusText(RemoteAutoSuspendLimit.currentTrioState))")
            } footer: {
                Text("Each limit applies from its start time until the next row (half-hour steps, 60–100 mg/dL). Trio starts the automatic suspend at two readings in a row at or below the limit of that time and resumes at the first reading at or above the limit it started with.")
            }
            Section {
                Button("Send to Trio") {
                    let schedule = RemoteAutoSuspendLimit.sorted(rows)
                    if let problem = RemoteAutoSuspendLimit.problem(schedule) {
                        message = problem
                        return
                    }
                    rows = schedule
                    confirmSend = true
                }
                .disabled(isLoading)
                if RemoteAutoSuspendLimit.currentTrioState?.schedule != nil {
                    Button("Use One Limit All Day", role: .destructive) { confirmRemove = true }
                        .disabled(isLoading)
                }
            }
            if isLoading {
                ProgressView("Please wait...")
            }
            if let message {
                Section { Text(message) }
            }
        }
        .navigationTitle("Limit by Time of Day")
        .onAppear {
            guard !loaded else { return }
            loaded = true
            rows = RemoteAutoSuspendLimit.initialRows(RemoteAutoSuspendLimit.currentTrioState)
        }
        .alert("Send Limit Schedule?", isPresented: $confirmSend) {
            Button("Send") { send(rows) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(RemoteAutoSuspendLimit.scheduleText(rows))
        }
        .alert("Use One Limit All Day?", isPresented: $confirmRemove) {
            Button("Remove Schedule", role: .destructive) { send([]) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Trio removes the limit by time of day and uses its fixed limit (\(RemoteAutoSuspendLimit.currentTrioState?.thresholdMgdl ?? RemoteAutoSuspendLimit.defaultMgdl) mg/dL) all day.")
        }
    }

    private func send(_ schedule: [RemoteThresholdEntry]) {
        isLoading = true
        pushNotificationManager.sendAutoInsulinPauseLimitPushNotification(threshold: nil, schedule: schedule) { success, error in
            DispatchQueue.main.async {
                isLoading = false
                message = success ? RemoteCommandMessage.sent : (error ?? "Failed to send the limit schedule.")
                LogManager.shared.log(category: .apns, message: success ? "Sent auto suspend limit schedule" : "Sending auto suspend limit schedule failed: \(error ?? "unknown")")
            }
        }
    }
}
