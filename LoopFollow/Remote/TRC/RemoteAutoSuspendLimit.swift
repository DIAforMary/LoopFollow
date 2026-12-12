// LoopFollow
// RemoteAutoSuspendLimit.swift

import SwiftUI

/// Fork feature (branch `libre-1min-display`): glucose limit of Trio's
/// automatic insulin suspend, fixed or by time of day, changed from LoopFollow
/// (`set_auto_insulin_pause` with `auto_threshold` / `auto_threshold_schedule`).
/// Same rules as the Trio test branch; Trio checks everything again.
enum RemoteAutoSuspendLimit {
    static let range = 60 ... 140
    static let stepMinutes = 30
    static let maximumEntries = 48
    static let defaultMgdl = 80

    /// Trio's current settings from the profile it uploaded to Nightscout.
    struct TrioState: Equatable {
        var enabled: Bool
        var thresholdMgdl: Int
        var schedule: [RemoteThresholdEntry]?

        init(enabled: Bool, thresholdMgdl: Int, schedule: [RemoteThresholdEntry]?) {
            self.enabled = enabled
            self.thresholdMgdl = thresholdMgdl
            self.schedule = (schedule?.isEmpty ?? true) ? nil : schedule
        }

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

    // MARK: Sent but not yet confirmed

    /// A limit change sent to Trio. LoopFollow reads Trio's settings from its
    /// Nightscout profile, which it normally loads only every 10–30 min, so
    /// until Trio's profile shows the change, the sent values are shown.
    struct Pending: Equatable {
        var sentAt: Date
        var threshold: Int?
        /// `[]` = schedule removed.
        var schedule: [RemoteThresholdEntry]?
    }

    /// How long sent values are shown while Trio's profile does not show them.
    static let pendingTimeout: TimeInterval = 15 * 60

    /// Whether Trio's state already shows the sent change.
    static func isConfirmed(_ pending: Pending, by trio: TrioState?) -> Bool {
        guard let trio else { return false }
        if let threshold = pending.threshold, trio.thresholdMgdl != threshold { return false }
        if let schedule = pending.schedule {
            if schedule.isEmpty { return trio.schedule == nil }
            return trio.schedule == schedule
        }
        return true
    }

    /// Trio's state with a not yet confirmed change applied (for up to 15 min),
    /// plus a line saying so; after that the line says Trio has not confirmed.
    static func displayState(trio: TrioState?, pending: Pending?, now: Date = Date()) -> (state: TrioState?, note: String?) {
        guard let pending, !isConfirmed(pending, by: trio) else { return (trio, nil) }
        let time = timeOfDay(pending.sentAt)
        guard now.timeIntervalSince(pending.sentAt) < pendingTimeout else {
            return (trio, "Trio has not confirmed the change sent at \(time). Check Trio or send again.")
        }
        var state = trio ?? TrioState(enabled: false, thresholdMgdl: pending.threshold ?? defaultMgdl, schedule: nil)
        if let threshold = pending.threshold { state.thresholdMgdl = threshold }
        if let schedule = pending.schedule { state.schedule = schedule.isEmpty ? nil : schedule }
        return (state, "Sent at \(time) – waiting for Trio to confirm")
    }

    static func timeOfDay(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    /// The last change sent from this phone (kept while the app runs).
    static var pending: Pending?

    static var currentTrioState: TrioState? {
        displayState(trio: profileTrioState, pending: pending).state
    }

    static var currentNote: String? {
        displayState(trio: profileTrioState, pending: pending).note
    }

    static var profileTrioState: TrioState? {
        TrioState(
            values: ProfileManager.shared.trioAutoInsulinSuspend,
            schedule: ProfileManager.shared.trioAutoInsulinSuspendSchedule
        )
    }

    /// After a successful send: remember it and load Trio's profile again
    /// soon (Trio uploads it right after applying the change).
    static func didSend(threshold: Int?, schedule: [RemoteThresholdEntry]?) {
        pending = Pending(sentAt: Date(), threshold: threshold, schedule: schedule)
        for delay in [20.0, 75.0, 180.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                TaskScheduler.shared.rescheduleTask(id: .profile, to: Date())
            }
        }
    }

    // MARK: Editor

    /// Editing state of the schedule screen (pure, so it can be tested).
    struct Editor: Equatable {
        private(set) var rows: [RemoteThresholdEntry]

        init(state: TrioState?) {
            rows = RemoteAutoSuspendLimit.initialRows(state)
        }

        init(rows: [RemoteThresholdEntry]) {
            self.rows = rows.isEmpty ? [RemoteThresholdEntry(minutes: 0, mgdl: RemoteAutoSuspendLimit.defaultMgdl)] : rows
        }

        var canAdd: Bool { RemoteAutoSuspendLimit.nextEntry(after: rows, fallbackMgdl: defaultMgdl) != nil }

        mutating func add() {
            if let next = RemoteAutoSuspendLimit.nextEntry(after: rows, fallbackMgdl: rows.last?.mgdl ?? defaultMgdl) {
                rows.append(next)
            }
        }

        /// Deletes rows; the first row (00:00) always stays.
        mutating func delete(at offsets: IndexSet) {
            for index in offsets.filter({ $0 > 0 && $0 < rows.count }).sorted(by: >) {
                rows.remove(at: index)
            }
        }

        func minutes(at index: Int) -> Int { rows.indices.contains(index) ? rows[index].minutes : 0 }
        func limit(at index: Int) -> Int { rows.indices.contains(index) ? rows[index].mgdl : defaultMgdl }

        mutating func setMinutes(_ minutes: Int, at index: Int) {
            guard index > 0, rows.indices.contains(index) else { return }
            rows[index].minutes = min(max(minutes / stepMinutes * stepMinutes, 0), 24 * 60 - stepMinutes)
        }

        mutating func setLimit(_ mgdl: Int, at index: Int) {
            guard rows.indices.contains(index) else { return }
            rows[index].mgdl = min(max(mgdl, range.lowerBound), range.upperBound)
        }

        /// The schedule to send (sorted by time) or why it cannot be sent.
        func validated() -> Result<[RemoteThresholdEntry], EditorError> {
            let schedule = RemoteAutoSuspendLimit.sorted(rows)
            if let problem = RemoteAutoSuspendLimit.problem(schedule) { return .failure(EditorError(message: problem)) }
            return .success(schedule)
        }
    }

    struct EditorError: Error, Equatable {
        let message: String
    }
}

/// Editor for the limit by time of day (Remote → Insulin Suspend), shown as
/// a sheet so nothing resets the rows before they are sent.
struct AutoSuspendLimitScheduleView: View {
    @Environment(\.dismiss) private var dismiss
    private let pushNotificationManager = PushNotificationManager()

    @State private var editor = RemoteAutoSuspendLimit.Editor(rows: [])
    @State private var loaded = false
    @State private var isLoading = false
    @State private var message: String?
    @State private var sent = false
    @State private var confirmation: Confirmation?

    private enum Confirmation: Identifiable {
        case send([RemoteThresholdEntry])
        case remove
        var id: String {
            switch self {
            case .send: return "send"
            case .remove: return "remove"
            }
        }
    }

    private static let startTimes = Array(stride(from: 0, to: 24 * 60, by: RemoteAutoSuspendLimit.stepMinutes))

    var body: some View {
        NavigationView {
            Form {
                Section {
                    ForEach(editor.rows.indices, id: \.self) { index in
                        row(index)
                    }
                    .onDelete { offsets in editor.delete(at: offsets) }
                    Button("Add") { editor.add() }
                        .disabled(!editor.canAdd)
                } header: {
                    Text("Trio: \(RemoteAutoSuspendLimit.statusText(RemoteAutoSuspendLimit.currentTrioState))")
                } footer: {
                    Text("Each limit applies from its start time until the next row (half-hour steps, 60–140 mg/dL). Trio starts the automatic suspend at two readings in a row at or below the limit of that time and resumes at the first reading at or above the limit it started with.")
                }
                if let note = RemoteAutoSuspendLimit.currentNote {
                    Section { Text(note).font(.footnote) }
                }
                Section {
                    Button("Send to Trio") {
                        switch editor.validated() {
                        case let .failure(error): message = error.message
                        case let .success(schedule): confirmation = .send(schedule)
                        }
                    }
                    .disabled(isLoading)
                    if RemoteAutoSuspendLimit.currentTrioState?.schedule != nil {
                        Button("Use One Limit All Day", role: .destructive) { confirmation = .remove }
                            .disabled(isLoading)
                    }
                }
                if isLoading {
                    ProgressView("Please wait...")
                }
                if let message {
                    Section { Text(message).foregroundColor(sent ? .primary : .red) }
                }
            }
            .navigationTitle("Limit by Time of Day")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(sent ? "Done" : "Cancel") { dismiss() }
                }
            }
            .alert(item: $confirmation) { item in
                switch item {
                case let .send(schedule):
                    return Alert(
                        title: Text("Send Limit Schedule?"),
                        message: Text(RemoteAutoSuspendLimit.scheduleText(schedule)),
                        primaryButton: .default(Text("Send")) { send(schedule) },
                        secondaryButton: .cancel()
                    )
                case .remove:
                    return Alert(
                        title: Text("Use One Limit All Day?"),
                        message: Text("Trio removes the limit by time of day and uses its fixed limit (\(RemoteAutoSuspendLimit.currentTrioState?.thresholdMgdl ?? RemoteAutoSuspendLimit.defaultMgdl) mg/dL) all day."),
                        primaryButton: .destructive(Text("Remove Schedule")) { send([]) },
                        secondaryButton: .cancel()
                    )
                }
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            editor = RemoteAutoSuspendLimit.Editor(state: RemoteAutoSuspendLimit.currentTrioState)
        }
    }

    private func row(_ index: Int) -> some View {
        HStack {
            if index == 0 {
                Text("00:00")
            } else {
                Picker("", selection: Binding(
                    get: { editor.minutes(at: index) },
                    set: { editor.setMinutes($0, at: index) }
                )) {
                    ForEach(Self.startTimes, id: \.self) { minutes in
                        Text(RemoteAutoSuspendLimit.timeText(minutes)).tag(minutes)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
            Spacer()
            Stepper(
                value: Binding(
                    get: { editor.limit(at: index) },
                    set: { editor.setLimit($0, at: index) }
                ),
                in: RemoteAutoSuspendLimit.range
            ) {
                Text("≤ \(editor.limit(at: index)) mg/dL").frame(maxWidth: .infinity, alignment: .trailing)
            }
            .fixedSize()
        }
    }

    private func send(_ schedule: [RemoteThresholdEntry]) {
        isLoading = true
        pushNotificationManager.sendAutoInsulinPauseLimitPushNotification(threshold: nil, schedule: schedule) { success, error in
            DispatchQueue.main.async {
                isLoading = false
                sent = success
                if success {
                    RemoteAutoSuspendLimit.didSend(threshold: nil, schedule: schedule)
                    if schedule.isEmpty { editor = RemoteAutoSuspendLimit.Editor(state: RemoteAutoSuspendLimit.currentTrioState) }
                    message = "Sent to Trio. Trio confirms with a notification; this screen shows the new limits right away and Trio's own values within a few minutes."
                } else {
                    message = error ?? "Failed to send the limit schedule."
                }
                LogManager.shared.log(category: .apns, message: success ? "Sent auto suspend limit schedule" : "Sending auto suspend limit schedule failed: \(error ?? "unknown")")
            }
        }
    }
}
