// LoopFollow
// InsulinPauseView.swift

import SwiftUI

/// Fork feature (branch `libre-1min-display`): remote insulin suspend.
///
/// Sends `insulin_pause` (15 … 120 min), `cancel_insulin_pause` or
/// `set_auto_insulin_pause` to Trio (command names kept for compatibility).
/// Only the DIAforMary/Trio test branch understands these commands: it
/// suspends the pump and resumes it automatically when the time is up.
/// Original Trio rejects them, so nothing happens there.
struct InsulinPauseView: View {
    @Environment(\.presentationMode) private var presentationMode
    private let pushNotificationManager = PushNotificationManager()

    @ObservedObject var device = Storage.shared.device

    private static let offeredMinutes = [15, 30, 45, 60, 90, 120]

    @State private var minutes = 30
    @State private var showAlert = false
    @State private var alertType: AlertType?
    @State private var statusMessage: String?
    @State private var isLoading = false

    /// Last on/off command sent from this phone (Trio's confirmation is the
    /// authoritative answer).
    @AppStorage("InsulinPause.autoLastSent") private var autoLastSent = ""
    @AppStorage("InsulinPause.autoLastSentDate") private var autoLastSentDate: Double = 0

    enum AlertType {
        case confirmPause
        case confirmResume
        case confirmAutoOn
        case confirmAutoOff
        case statusSuccess
        case statusFailure
    }

    var body: some View {
        NavigationView {
            VStack {
                if device.value != "Trio" {
                    ErrorMessageView(message: "Remote commands are currently only available for Trio.")
                } else {
                    Form {
                        Section(
                            header: Text("Insulin Suspend"),
                            footer: Text("Trio suspends the pump: no basal, no SMB, no bolus. It resumes automatically after the chosen time (max. 2 h). Needs the DIAforMary/Trio test build; original Trio ignores this command.")
                        ) {
                            Picker("Duration", selection: $minutes) {
                                ForEach(Self.offeredMinutes, id: \.self) { value in
                                    Text("\(value) min").tag(value)
                                }
                            }
                            Button {
                                alertType = .confirmPause
                                showAlert = true
                            } label: {
                                HStack {
                                    Text("Insulin Suspend")
                                    Spacer()
                                    Image(systemName: "pause.circle")
                                        .font(.title)
                                }
                            }
                            .tint(.orange)
                            .disabled(isLoading)
                        }

                        Section(
                            header: Text("Automatic Insulin Suspend"),
                            footer: Text("When switched on in Trio, Trio suspends insulin if two minute readings in a row are at or below 80 mg/dL (limit and an optional IOB minimum set in Trio). There is no fixed time: insulin resumes at the first reading at or above the same limit (80 mg/dL). While it runs, a red \"Automatic insulin suspend\" bar is shown on the main screen. Switch it off here if you don't want it. A running suspend is ended with \"Resume Insulin Now\".")
                        ) {
                            Button {
                                alertType = .confirmAutoOff
                                showAlert = true
                            } label: {
                                HStack {
                                    Text("Turn Automatic Suspend Off")
                                    Spacer()
                                    Image(systemName: "bolt.slash")
                                        .font(.title2)
                                }
                            }
                            .tint(.red)
                            .disabled(isLoading)
                            Button {
                                alertType = .confirmAutoOn
                                showAlert = true
                            } label: {
                                HStack {
                                    Text("Turn Automatic Suspend On")
                                    Spacer()
                                    Image(systemName: "bolt")
                                        .font(.title2)
                                }
                            }
                            .disabled(isLoading)
                            if !autoLastSent.isEmpty {
                                HStack {
                                    Text("Last sent from this phone")
                                    Spacer()
                                    Text("\(autoLastSent) · \(Date(timeIntervalSince1970: autoLastSentDate).formatted(date: .abbreviated, time: .shortened))")
                                        .foregroundColor(.secondary)
                                }
                                .font(.footnote)
                            }
                        }

                        Section(header: Text("Resume Insulin")) {
                            Button {
                                alertType = .confirmResume
                                showAlert = true
                            } label: {
                                HStack {
                                    Text("Resume Insulin Now")
                                    Spacer()
                                    Image(systemName: "play.circle")
                                        .font(.title)
                                }
                            }
                            .disabled(isLoading)
                        }
                    }

                    if isLoading {
                        ProgressView("Please wait...")
                            .padding()
                    }
                }
            }
            .navigationTitle("Insulin Suspend")
            .navigationBarTitleDisplayMode(.inline)
            .alert(isPresented: $showAlert) {
                switch alertType {
                case .confirmPause:
                    return Alert(
                        title: Text("Insulin Suspend?"),
                        message: Text("Trio stops all insulin delivery for \(minutes) minutes, then resumes it automatically."),
                        primaryButton: .destructive(Text("Insulin Suspend"), action: sendPause),
                        secondaryButton: .cancel()
                    )
                case .confirmResume:
                    return Alert(
                        title: Text("Resume Insulin?"),
                        message: Text("Trio ends the insulin suspend and resumes the pump now."),
                        primaryButton: .default(Text("Resume"), action: sendResume),
                        secondaryButton: .cancel()
                    )
                case .confirmAutoOn:
                    return Alert(
                        title: Text("Turn Automatic Suspend On?"),
                        message: Text("Trio will suspend insulin automatically when two minute readings in a row are low (limits set in Trio), until the first reading at or above the limit."),
                        primaryButton: .default(Text("Turn On"), action: { sendAuto(enabled: true) }),
                        secondaryButton: .cancel()
                    )
                case .confirmAutoOff:
                    return Alert(
                        title: Text("Turn Automatic Suspend Off?"),
                        message: Text("Trio will no longer suspend insulin on its own. A suspend that is already running continues until the first reading at or above the limit or until you resume insulin."),
                        primaryButton: .destructive(Text("Turn Off"), action: { sendAuto(enabled: false) }),
                        secondaryButton: .cancel()
                    )
                case .statusSuccess:
                    return Alert(
                        title: Text("Command Sent"),
                        message: Text(statusMessage ?? ""),
                        dismissButton: .default(Text("OK"), action: {
                            presentationMode.wrappedValue.dismiss()
                        })
                    )
                case .statusFailure:
                    return Alert(
                        title: Text("Status"),
                        message: Text(statusMessage ?? ""),
                        dismissButton: .default(Text("OK"))
                    )
                case .none:
                    return Alert(title: Text("Unknown Alert"))
                }
            }
        }
    }

    private func sendPause() {
        isLoading = true
        let minutes = minutes
        pushNotificationManager.sendInsulinPausePushNotification(minutes: minutes) { success, errorMessage in
            DispatchQueue.main.async {
                handleResult(success: success, errorMessage: errorMessage, what: "insulin suspend (\(minutes) min)")
            }
        }
    }

    private func sendResume() {
        isLoading = true
        pushNotificationManager.sendCancelInsulinPausePushNotification { success, errorMessage in
            DispatchQueue.main.async {
                handleResult(success: success, errorMessage: errorMessage, what: "resume insulin")
            }
        }
    }

    private func sendAuto(enabled: Bool) {
        isLoading = true
        pushNotificationManager.sendAutoInsulinPausePushNotification(enabled: enabled) { success, errorMessage in
            DispatchQueue.main.async {
                if success {
                    autoLastSent = enabled ? "On" : "Off"
                    autoLastSentDate = Date().timeIntervalSince1970
                }
                handleResult(success: success, errorMessage: errorMessage, what: "automatic insulin suspend \(enabled ? "on" : "off")")
            }
        }
    }

    private func handleResult(success: Bool, errorMessage: String?, what: String) {
        isLoading = false
        if success {
            statusMessage = RemoteCommandMessage.sent
            alertType = .statusSuccess
            LogManager.shared.log(category: .apns, message: "Sent \(what) command")
        } else {
            statusMessage = errorMessage ?? "Failed to send \(what) command."
            alertType = .statusFailure
            LogManager.shared.log(category: .apns, message: "Sending \(what) command failed: \(errorMessage ?? "unknown error")")
        }
        showAlert = true
    }
}
