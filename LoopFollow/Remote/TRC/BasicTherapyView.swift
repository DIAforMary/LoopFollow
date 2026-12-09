// LoopFollow
// BasicTherapyView.swift

import SwiftUI

/// Fork feature (branch `libre-1min-display`): Remote → Therapy Settings →
/// Basic Therapy: Trio's Settings → Therapy without Units and Limits.
struct BasicTherapyView: View {
    var body: some View {
        List {
            Section(footer: Text("Needs \"Allow basic therapy changes from LoopFollow\" in Trio (Settings → Services → Remote Control) and the DIAforMary/Trio test build. Trio checks the values like its own editors, only accepts changes made from its current values and shows a notification for every change. Units and Limits can only be changed in Trio.")) {
                NavigationLink(destination: BasalRatesView()) {
                    Label("Basal Rates", systemImage: "chart.bar.xaxis")
                }
                ForEach(RemoteTherapySchedule.Kind.allCases) { kind in
                    NavigationLink(destination: TherapyScheduleView(kind: kind)) {
                        Label(kind.title, systemImage: kind.icon)
                    }
                }
            }
        }
        .navigationTitle("Basic Therapy")
    }
}

/// Edits Trio's insulin sensitivities, carb ratios or glucose targets.
struct TherapyScheduleView: View {
    let kind: RemoteTherapySchedule.Kind
    private let pushNotificationManager = PushNotificationManager()

    @State private var original: [RemoteTherapyEntry] = []
    @State private var entries: [RemoteTherapyEntry] = []
    @State private var fingerprint: String?
    @State private var showConfirm = false
    @State private var showResult = false
    @State private var resultSuccess = false
    @State private var statusMessage = ""
    @State private var isLoading = false

    private static let halfHours = Array(stride(from: 0, to: 24 * 60, by: 30))

    private var normalized: [RemoteTherapyEntry] { RemoteTherapySchedule.normalized(entries) }
    private var hasChanges: Bool { normalized != original }

    var body: some View {
        Group {
            if fingerprint == nil || original.isEmpty {
                ErrorMessageView(message: "Trio has not uploaded its \(kind.title.lowercased()) to Nightscout yet. They appear here once the DIAforMary/Trio test build (1.0.2 (79) or newer) has uploaded its profile, within a few minutes.")
            } else {
                Form {
                    Section(header: Text(kind.title)) {
                        ForEach(entries.indices, id: \.self) { index in
                            row(index)
                        }
                        .onDelete { entries.remove(atOffsets: $0) }
                        Button {
                            addEntry()
                        } label: {
                            Label("Add entry", systemImage: "plus.circle")
                        }
                        .disabled(entries.count >= RemoteTherapySchedule.maximumEntries || entries.last?.minutes == 23 * 60 + 30)
                    }
                    Section {
                        Button {
                            showConfirm = true
                        } label: {
                            Label("Send to Trio", systemImage: "paperplane")
                        }
                        .disabled(!hasChanges || isLoading || RemoteTherapySchedule.problem(normalized, kind: kind) != nil)

                        Button("Reset to current values") { entries = original }
                            .disabled(!hasChanges || isLoading)

                        if let problem = RemoteTherapySchedule.problem(normalized, kind: kind) {
                            Text(problem).foregroundColor(.red).font(.footnote)
                        }
                        if isLoading {
                            HStack {
                                ProgressView()
                                Text("Sending …")
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(kind.title)
        .onAppear(perform: load)
        .alert("Send these \(kind.title.lowercased()) to Trio?", isPresented: $showConfirm) {
            Button("Send", role: .destructive) { send() }
            Button("Cancel", role: .cancel) {}
        } message: {
            let lines = RemoteTherapySchedule.changes(from: original, to: normalized, kind: kind)
            Text((lines.isEmpty ? ["No changes"] : lines).joined(separator: "\n"))
        }
        .alert(resultSuccess ? "Sent" : "Not sent", isPresented: $showResult) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(statusMessage)
        }
    }

    private func row(_ index: Int) -> some View {
        HStack {
            Picker("", selection: Binding(
                get: { index < entries.count ? entries[index].minutes : 0 },
                set: { value in
                    guard index < entries.count else { return }
                    entries[index].minutes = value
                    entries.sort { $0.minutes < $1.minutes }
                }
            )) {
                ForEach(Self.halfHours, id: \.self) { minute in
                    Text(RemoteBasalSchedule.timeText(minute)).tag(minute)
                }
            }
            .labelsHidden()
            .disabled(index == 0)
            .frame(maxWidth: 110)

            if index < entries.count {
                Stepper {
                    Text(RemoteTherapySchedule.display(entries[index].value, kind: kind))
                        .foregroundColor(original.contains(entries[index]) ? .primary : .orange)
                } onIncrement: {
                    guard index < entries.count else { return }
                    entries[index].value = RemoteTherapySchedule.stepped(entries[index].value, kind: kind, up: true)
                } onDecrement: {
                    guard index < entries.count else { return }
                    entries[index].value = RemoteTherapySchedule.stepped(entries[index].value, kind: kind, up: false)
                }
            }
        }
    }

    private func load() {
        original = (ProfileManager.shared.trioTherapySchedules[kind.rawValue] ?? []).sorted { $0.minutes < $1.minutes }
        entries = original
        fingerprint = ProfileManager.shared.trioTherapyFingerprints[kind.rawValue]
    }

    private func addEntry() {
        let used = Set(entries.map(\.minutes))
        let start = (entries.last?.minutes ?? -30) + 30
        guard let free = Self.halfHours.first(where: { $0 >= start && !used.contains($0) }) else { return }
        entries.append(RemoteTherapyEntry(minutes: free, value: entries.last?.value ?? kind.defaultValue))
        entries = RemoteTherapySchedule.normalized(entries)
    }

    private func send() {
        guard let fingerprint else { return }
        isLoading = true
        pushNotificationManager.sendTherapySchedulePushNotification(kind: kind, entries: normalized, fingerprint: fingerprint) { success, errorMessage in
            DispatchQueue.main.async {
                isLoading = false
                resultSuccess = success
                statusMessage = success
                    ? "Trio checks the values, saves them and confirms with a notification."
                    : "Failed to send: \(errorMessage ?? "unknown error")"
                showResult = true
            }
        }
    }
}
