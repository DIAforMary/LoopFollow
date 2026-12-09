// LoopFollow
// TherapySettingsRemoteView.swift

import SwiftUI

/// Fork feature (branch `libre-1min-display`): separate remote menu for Trio's
/// therapy settings: Basal Rates (Settings → Therapy) and the settings of
/// Settings → Algorithm. Needs the DIAforMary/Trio test build with the
/// matching switches in Trio (Settings → Services → Remote Control).
struct TherapySettingsRemoteView: View {
    @ObservedObject var device = Storage.shared.device

    var body: some View {
        Group {
            if device.value != "Trio" {
                ErrorMessageView(message: "Remote commands are currently only available for Trio.")
            } else {
                List {
                    Section(
                        header: Text("Therapy"),
                        footer: Text("Basal Rates, Insulin Sensitivities, Carb Ratios and Glucose Targets. Needs \"Allow basic therapy changes from LoopFollow\" in Trio.")
                    ) {
                        NavigationLink(destination: BasicTherapyView()) {
                            Label("Basic Therapy", systemImage: "cross.case")
                        }
                    }
                    Section(
                        header: Text("Algorithm"),
                        footer: Text("Needs \"Allow algorithm setting changes from LoopFollow\" in Trio (Settings → Services → Remote Control). Trio only accepts values within the ranges of its own screens, and only if its settings are still the ones shown here. Every change is shown as a notification on the Trio phone.")
                    ) {
                        ForEach(RemoteAlgorithmSettings.sections) { section in
                            NavigationLink(destination: AlgorithmSettingsSectionView(section: section)) {
                                Text(section.title)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Therapy Settings")
    }
}

/// Edits one section of Settings → Algorithm and sends the changed values.
struct AlgorithmSettingsSectionView: View {
    let section: RemoteAlgorithmSettings.Section
    private let pushNotificationManager = PushNotificationManager()

    @State private var current: [String: String] = [:]
    @State private var edited: [String: String] = [:]
    @State private var fingerprint: String?
    @State private var showConfirm = false
    @State private var showResult = false
    @State private var resultSuccess = false
    @State private var statusMessage = ""
    @State private var isLoading = false

    private var changes: [String: String] {
        RemoteAlgorithmSettings.changes(edited: edited, current: current)
    }

    var body: some View {
        Group {
            if fingerprint == nil || current.isEmpty {
                ErrorMessageView(message: "Trio has not uploaded its algorithm settings to Nightscout yet. They appear here once the DIAforMary/Trio test build (1.0.2 (78) or newer) has uploaded its profile, within a few minutes.")
            } else {
                Form {
                    Section(header: Text(section.title)) {
                        ForEach(section.items) { item in
                            row(item)
                        }
                    }
                    Section {
                        Button {
                            showConfirm = true
                        } label: {
                            Label("Send to Trio", systemImage: "paperplane")
                        }
                        .disabled(changes.isEmpty || isLoading || RemoteAlgorithmSettings.problem(changes) != nil)

                        Button("Reset to current values") { edited = current }
                            .disabled(changes.isEmpty || isLoading)

                        if let problem = changes.isEmpty ? nil : RemoteAlgorithmSettings.problem(changes) {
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
        .navigationTitle(section.title)
        .onAppear(perform: load)
        .alert("Send these changes to Trio?", isPresented: $showConfirm) {
            Button("Send", role: .destructive) { send() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(RemoteAlgorithmSettings.changeLines(changes, current: current).joined(separator: "\n"))
        }
        .alert(resultSuccess ? "Sent" : "Not sent", isPresented: $showResult) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(statusMessage)
        }
    }

    @ViewBuilder private func row(_ item: RemoteAlgorithmSettings.Item) -> some View {
        let value = edited[item.key]
        let changed = value != current[item.key]
        switch item.kind {
        case .bool:
            Toggle(isOn: Binding(
                get: { edited[item.key] == "true" },
                set: { edited[item.key] = $0 ? "true" : "false" }
            )) {
                Text(item.label).foregroundColor(changed ? .orange : .primary)
            }
            .disabled(value == nil)
        case .decimal:
            Stepper {
                HStack {
                    Text(item.label).foregroundColor(changed ? .orange : .primary)
                    Spacer()
                    Text(RemoteAlgorithmSettings.display(value, item)).foregroundColor(.secondary)
                }
            } onIncrement: {
                if let value { edited[item.key] = RemoteAlgorithmSettings.stepped(value, item: item, up: true) }
            } onDecrement: {
                if let value { edited[item.key] = RemoteAlgorithmSettings.stepped(value, item: item, up: false) }
            }
            .disabled(value == nil)
        }
    }

    private func load() {
        current = ProfileManager.shared.trioAlgorithmSettings
        edited = current
        fingerprint = ProfileManager.shared.trioAlgorithmFingerprint
    }

    private func send() {
        guard let fingerprint else { return }
        let toSend = changes
        isLoading = true
        pushNotificationManager.sendAlgorithmSettingsPushNotification(changes: toSend, fingerprint: fingerprint) { success, errorMessage in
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
