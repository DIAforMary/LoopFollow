// LoopFollow
// InsulinPauseView.swift

import SwiftUI

/// Fork feature (branch `libre-1min-display`): remote insulin pause.
///
/// Sends `insulin_pause` (15 … 120 min) or `cancel_insulin_pause` to Trio.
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

    enum AlertType {
        case confirmPause
        case confirmResume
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
                            header: Text("Pause Insulin"),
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
                                    Text("Pause Insulin")
                                    Spacer()
                                    Image(systemName: "pause.circle")
                                        .font(.title)
                                }
                            }
                            .tint(.orange)
                            .disabled(isLoading)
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
            .navigationTitle("Insulin Pause")
            .navigationBarTitleDisplayMode(.inline)
            .alert(isPresented: $showAlert) {
                switch alertType {
                case .confirmPause:
                    return Alert(
                        title: Text("Pause Insulin?"),
                        message: Text("Trio stops all insulin delivery for \(minutes) minutes, then resumes it automatically."),
                        primaryButton: .destructive(Text("Pause Insulin"), action: sendPause),
                        secondaryButton: .cancel()
                    )
                case .confirmResume:
                    return Alert(
                        title: Text("Resume Insulin?"),
                        message: Text("Trio ends the insulin pause and resumes the pump now."),
                        primaryButton: .default(Text("Resume"), action: sendResume),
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
                handleResult(success: success, errorMessage: errorMessage, what: "insulin pause (\(minutes) min)")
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
