import SwiftUI

/// The app's settings, in a sheet.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LibraryModel.self) private var library
    @AppStorage("debugOverlay") private var debugOverlay = false
    @State private var taps = 0

    var body: some View {
        NavigationStack {
            Form {
                Section("Library") {
                    NavigationLink { BackupView() } label: { Label("Library Backup", systemImage: "externaldrive.badge.timemachine") }
                        .accessibilityIdentifier("settings-backup")
                    NavigationLink { StorageView() } label: { Label("Photos on Drives", systemImage: "externaldrive") }
                        .accessibilityIdentifier("settings-storage")
                    NavigationLink { ServersView(library: library) } label: { Label("Photo Servers", systemImage: "network") }
                        .accessibilityIdentifier("settings-servers")
                    NavigationLink { MetadataSettingsView() } label: { Label("Metadata", systemImage: "tag") }
                        .accessibilityIdentifier("settings-metadata")
                }
                Section("About") {
                    // (tapped five times it shows the measurements switch, for reports about slow or failing devices)
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                        .contentShape(.rect)
                        .onTapGesture { taps += 1 }
                        .accessibilityIdentifier("settings-version")
                    if taps >= 5 || debugOverlay { Toggle("Show Measurements", isOn: $debugOverlay) }
                }
            }
            .navigationTitle("Settings")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
