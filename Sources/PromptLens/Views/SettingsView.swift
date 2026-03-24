// SettingsView.swift — PromptLens
// Preferences window. Opened via Settings scene in PromptLensApp.
import SwiftUI

struct SettingsView: View {

    // Stored in UserDefaults so changes persist across launches
    @AppStorage("logDirectoryOverride") private var logDirOverride: String = ""
    @AppStorage("refreshIntervalSeconds") private var refreshInterval: Int  = 30
    @AppStorage("launchAtLogin")          private var launchAtLogin: Bool   = false

    @State private var apiKeyAnthropic: String = ""
    @State private var apiKeyOpenAI: String    = ""

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("General", systemImage: "gearshape") }
            apiKeysTab
                .tabItem { Label("API Keys", systemImage: "key") }
        }
        .frame(width: 420, height: 300)
        .onAppear { loadKeychain() }
    }

    // ─────────────────────────────────────────
    // MARK: - General Tab
    // ─────────────────────────────────────────

    private var generalTab: some View {
        Form {
            Section("Log Directory") {
                HStack {
                    TextField("~/.claude/logs  (default)", text: $logDirOverride)
                        .textFieldStyle(.roundedBorder)
                    Button("Browse") { browseForDirectory() }
                }
                Text("Leave blank to use Claude Code's default log path.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Polling") {
                Stepper("Refresh every \(refreshInterval)s", value: $refreshInterval, in: 10...300, step: 10)
            }

            Section("System") {
                Toggle("Launch at login", isOn: $launchAtLogin)
            }
        }
        .formStyle(.grouped)
        .padding(.top, 4)
    }

    // ─────────────────────────────────────────
    // MARK: - API Keys Tab
    // ─────────────────────────────────────────

    private var apiKeysTab: some View {
        Form {
            Section("Anthropic") {
                SecureField("ANTHROPIC_API_KEY", text: $apiKeyAnthropic)
                    .textFieldStyle(.roundedBorder)
                Text("Used to read rate limit headers. Never sent to any third party.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("OpenAI") {
                SecureField("OPENAI_API_KEY", text: $apiKeyOpenAI)
                    .textFieldStyle(.roundedBorder)
            }
            Section {
                Button("Save Keys") { saveKeychain() }
                    .buttonStyle(.borderedProminent)
            }
        }
        .formStyle(.grouped)
        .padding(.top, 4)
    }

    // ─────────────────────────────────────────
    // MARK: - Helpers
    // ─────────────────────────────────────────

    private func browseForDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Select"
        if panel.runModal() == .OK, let url = panel.url {
            logDirOverride = url.path
        }
    }

    // Minimal Keychain read/write for API keys
    private func loadKeychain() {
        apiKeyAnthropic = keychainRead(key: "promptlens.anthropic_api_key") ?? ""
        apiKeyOpenAI    = keychainRead(key: "promptlens.openai_api_key") ?? ""
    }

    private func saveKeychain() {
        keychainWrite(key: "promptlens.anthropic_api_key", value: apiKeyAnthropic)
        keychainWrite(key: "promptlens.openai_api_key",    value: apiKeyOpenAI)
    }

    private func keychainRead(key: String) -> String? {
        let query: [CFString: Any] = [
            kSecClass:       kSecClassGenericPassword,
            kSecAttrAccount: key,
            kSecReturnData:  true,
            kSecMatchLimit:  kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func keychainWrite(key: String, value: String) {
        guard let data = value.data(using: .utf8) else { return }
        let query: [CFString: Any] = [
            kSecClass:       kSecClassGenericPassword,
            kSecAttrAccount: key
        ]
        let update: [CFString: Any] = [kSecValueData: data]
        if SecItemUpdate(query as CFDictionary, update as CFDictionary) == errSecItemNotFound {
            var add = query
            add[kSecValueData] = data
            SecItemAdd(add as CFDictionary, nil)
        }
    }
}
