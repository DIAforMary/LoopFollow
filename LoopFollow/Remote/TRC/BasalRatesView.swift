// LoopFollow
// BasalRatesView.swift

import SwiftUI

/// Fork feature (branch `libre-1min-display`): edit Trio's basal rates
/// (Settings → Therapy → Basal Rates) and send them with `set_basal_schedule`.
///
/// Starts from the rates Trio uploaded to Nightscout. Trio only applies the
/// new rates if its rates are still the ones shown here (fingerprint), checks
/// them like its own editor (and against Max Basal), sends them to the pump
/// first and confirms. Needs "Allow basal rate changes from LoopFollow" in
/// Trio (Settings → Services → Remote Control) and the DIAforMary/Trio test
/// build; original Trio ignores the command.
struct BasalRatesView: View {
    private let pushNotificationManager = PushNotificationManager()

    @ObservedObject var device = Storage.shared.device

    @State private var original: [RemoteBasalEntry] = []
    @State private var entries: [RemoteBasalEntry] = []
    @State private var showConfirm = false
    @State private var showResult = false
    @State private var resultSuccess = false
    @State private var statusMessage = ""
    @State private var isLoading = false

    private static let halfHours = Array(stride(from: 0, to: 24 * 60, by: 30))

    private var hasChanges: Bool { RemoteBasalSchedule.normalized(entries) != original }

    var body: some View {
        VStack {
            if device.value != "Trio" {
                ErrorMessageView(message: "Remote commands are currently only available for Trio.")
            } else if original.isEmpty {
                ErrorMessageView(message: "No basal rates found in the Nightscout profile yet. Trio uploads them when they change or at the next loop; try again in a moment.")
            } else {
                Form {
                    Section(
                        header: Text("Basal Rates"),
                        footer: Text("Total: \(String(format: "%.2f", RemoteBasalSchedule.totalPerDay(entries))) U/day (now \(String(format: "%.2f", RemoteBasalSchedule.totalPerDay(original))) U/day)")
                    ) {
                        ForEach(entries.indices, id: \.self) { index in
                            row(index)
                        }
                        .onDelete { offsets in
                            entries.remove(atOffsets: offsets)
                        }
                        Button {
                            addRate()
                        } label: {
                            Label("Add rate", systemImage: "plus.circle")
                        }
                        .disabled(entries.count >= RemoteBasalSchedule.maximumEntries || entries.last?.minutes == 23 * 60 + 30)
                    }

                    Section(
                        footer: Text("Trio checks the rates like its own editor, never accepts more than Max Basal, sends them to the pump first and confirms. It refuses them if its basal rates changed since they were loaded here. Needs \"Allow basal rate changes from LoopFollow\" in Trio (Settings → Services → Remote Control) and the DIAforMary/Trio test build.")
                    ) {
                        Button {
                            showConfirm = true
                        } label: {
                            Label("Send to Trio", systemImage: "paperplane")
                        }
                        .disabled(!hasChanges || isLoading || RemoteBasalSchedule.problem(RemoteBasalSchedule.normalized(entries)) != nil)

                        Button("Reset to current rates") { entries = original }
                            .disabled(!hasChanges || isLoading)

                        if let problem = RemoteBasalSchedule.problem(RemoteBasalSchedule.normalized(entries)) {
                            Text(problem).foregroundColor(.red).font(.footnote)
                        }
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
        .navigationTitle("Basal Rates")
        .onAppear(perform: load)
        .alert("Send these basal rates to Trio?", isPresented: $showConfirm) {
            Button("Send", role: .destructive) { send() }
            Button("Cancel", role: .cancel) {}
        } message: {
            let normalized = RemoteBasalSchedule.normalized(entries)
            let lines = RemoteBasalSchedule.changes(from: original, to: normalized)
            Text((lines.isEmpty ? ["No changes"] : lines).joined(separator: "\n")
                + "\n\nNew total: \(String(format: "%.2f", RemoteBasalSchedule.totalPerDay(normalized))) U/day")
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

            Stepper(
                value: Binding(
                    get: { index < entries.count ? entries[index].milliunits : RemoteBasalSchedule.minimumMilliunits },
                    set: { value in
                        guard index < entries.count else { return }
                        entries[index].milliunits = value
                    }
                ),
                in: RemoteBasalSchedule.minimumMilliunits ... RemoteBasalSchedule.maximumMilliunits,
                step: RemoteBasalSchedule.step
            ) {
                if index < entries.count {
                    Text("\(RemoteBasalSchedule.rateText(entries[index].milliunits)) U/h")
                        .foregroundColor(original.contains(entries[index]) ? .primary : .orange)
                }
            }
        }
    }

    private func load() {
        original = RemoteBasalSchedule.entries(from: ProfileManager.shared.basalSchedule)
        entries = original
    }

    private func addRate() {
        let used = Set(entries.map(\.minutes))
        let start = (entries.last?.minutes ?? -30) + 30
        guard let free = Self.halfHours.first(where: { $0 >= start && !used.contains($0) }) else { return }
        entries.append(RemoteBasalEntry(minutes: free, milliunits: entries.last?.milliunits ?? 1000))
        entries = RemoteBasalSchedule.normalized(entries)
    }

    private func send() {
        let normalized = RemoteBasalSchedule.normalized(entries)
        let fingerprint = RemoteBasalSchedule.fingerprint(original)
        isLoading = true
        pushNotificationManager.sendBasalSchedulePushNotification(entries: normalized, fingerprint: fingerprint) { success, errorMessage in
            DispatchQueue.main.async {
                isLoading = false
                resultSuccess = success
                statusMessage = success
                    ? "Trio checks the basal rates, sends them to the pump and confirms with a notification."
                    : "Failed to send: \(errorMessage ?? "unknown error")"
                showResult = true
            }
        }
    }
}
