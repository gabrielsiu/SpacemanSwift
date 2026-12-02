import SwiftUI

struct SettingsView: View {
    @Bindable var notifications: NotificationSettings
    let cache: StripCache
    @State private var cacheSize: Int64?
    @State private var confirmingClear = false
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Form {
            Section {
                Toggle("Daily Notification", isOn: Binding(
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

            Section {
                LabeledContent("Size") {
                    if let cacheSize {
                        Text(cacheSize, format: .byteCount(style: .file))
                    } else {
                        ProgressView()
                    }
                }
                Button("Clear Cache", role: .destructive) { confirmingClear = true }
                    .disabled(cacheSize == nil)
            } header: {
                Text("Cache")
            } footer: {
                Text("Strips you've read are saved on this device so they load instantly. Today's strip is always kept for the widget.")
            }
        }
        .confirmationDialog("Clear cached strips?", isPresented: $confirmingClear, titleVisibility: .visible) {
            Button("Clear Cache", role: .destructive) {
                Task {
                    await Task.detached { cache.clear() }.value
                    await refreshCacheSize()
                }
            }
        } message: {
            Text("Strips will be downloaded again when you view them. Today's strip and your favourites are kept.")
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: scenePhase) {
            if scenePhase == .active { await notifications.refresh() }
        }
        .task { await refreshCacheSize() }
    }

    private func refreshCacheSize() async {
        cacheSize = await Task.detached { cache.totalSize() }.value
    }
}

#Preview {
    NavigationStack { SettingsView(notifications: NotificationSettings(), cache: StripCache()) }
}
