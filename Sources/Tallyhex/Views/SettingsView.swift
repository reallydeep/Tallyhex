// SettingsView.swift — Tallyhex
// Preferences window. Opened from the gear in the popover.
import SwiftUI
import TallyhexCore

struct SettingsView: View {

    @AppStorage("billingMode")            private var billingMode: BillingMode = .plan
    @AppStorage("logDirectoryOverride")   private var logDirOverride: String = ""
    @AppStorage("refreshIntervalSeconds") private var refreshInterval: Int = 30

    var body: some View {
        Form {
            Section {
                Picker("How you pay for Claude", selection: $billingMode) {
                    Text("Subscription").tag(BillingMode.plan)
                    Text("API, per token").tag(BillingMode.api)
                }
            } footer: {
                Text("On a subscription, dollar amounts show what your usage would cost at API prices. They are not a bill.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Logs") {
                HStack {
                    TextField("Folder", text: $logDirOverride, prompt: Text("~/.claude/projects"))
                    Button("Browse") { browseForDirectory() }
                }
                Stepper("Refresh every \(refreshInterval) s", value: $refreshInterval, in: 10...300, step: 10)
            }

            Section {
                LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Development build")
                HStack {
                    // Opens the browser. The app itself never goes online.
                    Link("See the latest version", destination: URL(string: "https://github.com/reallydeep/Tallyhex/releases/latest")!)
                    Spacer()
                    Button("Quit Tallyhex") { NSApp.terminate(nil) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 420, height: 360)
    }

    private func browseForDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.showsHiddenFiles = true
        panel.prompt = "Select"
        if panel.runModal() == .OK, let url = panel.url { logDirOverride = url.path }
    }
}
