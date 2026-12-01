import SwiftUI

struct SettingsView: View {
    @Bindable var notifications: NotificationSettings
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Form {
            Section {
                Toggle("Daily Reminder", isOn: Binding(
                    get: { notifications.isEnabled },
                    set: { value in Task { await notifications.setEnabled(value) } }
                ))

                DatePicker("Time", selection: $notifications.time, displayedComponents: .hourAndMinute)
                    .disabled(!notifications.isEnabled)
            } header: {
                Text("Notifications")
            } footer: {
                if notifications.permissionDenied {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Notifications are turned off for this app in system Settings.")
                        Button("Open System Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                    }
                } else {
                    Text("Get a notification each day to read the latest strip.")
                }
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: scenePhase) {
            if scenePhase == .active { await notifications.refresh() }
        }
    }
}

#Preview {
    NavigationStack { SettingsView(notifications: NotificationSettings()) }
}
