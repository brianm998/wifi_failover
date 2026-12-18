import SwiftUI
import WiFiFailoverCore

public struct SettingsView: View {
    @State private var draft: FailoverSettings
    @State private var knownSSIDs: [String] = []
    @State private var scannedSSIDs: [String] = []
    @State private var isScanning = false
    @State private var scanMessage: String?
    @State private var passwords: [String: String] = [:]
    @State private var passwordSaved: [String: Bool]
    @State private var passwordMessage: String?

    private let settings: FailoverSettings
    private let save: (FailoverSettings) -> Void
    private let canDiscoverNetworks: Bool
    private let knownNetworks: () async -> [String]
    private let scanNetworks: () async throws -> [String]
    private let launchAtLogin: Binding<Bool>
    private let loginApprovalRequired: Bool
    private let loginError: String?
    private let openLoginItems: () -> Void
    private let rendersStaticControls: Bool
    private let hasPassword: (String) async -> Bool
    private let savePassword: (String, String) async throws -> Void
    private let copySystemPassword: (String) async throws -> String?

    public init(
        settings: FailoverSettings,
        save: @escaping (FailoverSettings) -> Void,
        canDiscoverNetworks: Bool,
        knownNetworks: @escaping () async -> [String],
        scanNetworks: @escaping () async throws -> [String],
        launchAtLogin: Binding<Bool>,
        loginApprovalRequired: Bool = false,
        loginError: String? = nil,
        openLoginItems: @escaping () -> Void = {},
        rendersStaticControls: Bool = false,
        hasPassword: @escaping (String) async -> Bool = { _ in false },
        savePassword: @escaping (String, String) async throws -> Void = { _, _ in },
        copySystemPassword: @escaping (String) async throws -> String? = { _ in nil },
        initialPasswordStatus: [String: Bool] = [:]
    ) {
        _passwordSaved = State(initialValue: initialPasswordStatus)
        self.hasPassword = hasPassword
        self.savePassword = savePassword
        self.copySystemPassword = copySystemPassword
        _draft = State(initialValue: settings)
        self.settings = settings
        self.save = save
        self.canDiscoverNetworks = canDiscoverNetworks
        self.knownNetworks = knownNetworks
        self.scanNetworks = scanNetworks
        self.launchAtLogin = launchAtLogin
        self.loginApprovalRequired = loginApprovalRequired
        self.loginError = loginError
        self.openLoginItems = openLoginItems
        self.rendersStaticControls = rendersStaticControls
    }

    public var body: some View {
        Form {
            Section("Networks") {
                networkField("Main Wi-Fi network", ssid: $draft.mainSSID)
                passwordRow(ssid: draft.mainSSID)
                networkField("Fallback hotspot", ssid: $draft.fallbackSSID)
                passwordRow(ssid: draft.fallbackSSID)
                if let passwordMessage {
                    Text(passwordMessage)
                        .foregroundStyle(.secondary)
                }
                Button(isScanning ? "Scanning…" : "Scan for nearby networks", action: scan)
                    .disabled(!canDiscoverNetworks || isScanning)
                if !canDiscoverNetworks {
                    Text("Allow Location Services to find Wi-Fi networks, or enter the names above.")
                        .foregroundStyle(.secondary)
                } else if let scanMessage {
                    Text(scanMessage)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Failover") {
                numberField("Check interval", value: $draft.checkIntervalSeconds,
                            range: FailoverSettings.checkIntervals, unit: "seconds")
                numberField("Failures before failover", value: $draft.failuresBeforeFailover,
                            range: FailoverSettings.failureThresholds, unit: "rounds")
                Toggle("Switch back automatically", isOn: $draft.autoSwitchBack)
                numberField("Stable time before switching back", value: $draft.stableTimeSeconds,
                            range: FailoverSettings.stableTimes, unit: "seconds")
                    .disabled(!draft.autoSwitchBack)
                Toggle("Notify on switch", isOn: $draft.notifyOnSwitch)
            }

            Section {
                if let error = draft.validationError {
                    Text(error.localizedDescription)
                        .foregroundStyle(.secondary)
                }
                Button("Save Settings", action: saveAll)
                    .disabled((draft == settings && !hasTypedPassword) || draft.validationError != nil)
            }

            Section {
                Toggle("Launch at login", isOn: launchAtLogin)
                if let loginError {
                    Text(loginError)
                        .foregroundStyle(.secondary)
                }
                if loginApprovalRequired {
                    Button("Approve in System Settings…", action: openLoginItems)
                }
            }
        }
        .padding(24)
        .frame(width: 580)
        .fixedSize(horizontal: false, vertical: true)
        .task(id: [draft.mainSSID, draft.fallbackSSID]) { await refreshPasswordStatus() }
        .task(id: canDiscoverNetworks) {
            let names = canDiscoverNetworks ? await knownNetworks() : []
            guard !Task.isCancelled else { return }
            knownSSIDs = names
            if !canDiscoverNetworks {
                scannedSSIDs = []
                scanMessage = nil
            }
        }
    }

    private var hasTypedPassword: Bool {
        [draft.mainSSID, draft.fallbackSSID].contains { !(passwords[$0] ?? "").isEmpty }
    }

    /// Saves each non-empty typed password. An empty field never overwrites or
    /// deletes a saved password.
    public static func commitPasswords(
        _ typed: [(ssid: String, password: String)],
        save: (String, String) async throws -> Void
    ) async throws {
        for (ssid, password) in typed where !ssid.isEmpty && !password.isEmpty {
            try await save(ssid, password)
        }
    }

    private func refreshPasswordStatus() async {
        for ssid in [draft.mainSSID, draft.fallbackSSID] where !ssid.isEmpty {
            let saved = await hasPassword(ssid)
            guard !Task.isCancelled else { return }
            passwordSaved[ssid] = saved
        }
    }

    private func saveAll() {
        let current = draft
        let typed = [current.mainSSID, current.fallbackSSID].map { (ssid: $0, password: passwords[$0] ?? "") }
        Task {
            do {
                try await Self.commitPasswords(typed, save: savePassword)
                passwordMessage = nil
                for entry in typed where !entry.password.isEmpty { passwords[entry.ssid] = nil }
            } catch {
                passwordMessage = "Could not save the password: \(error.localizedDescription)"
            }
            await refreshPasswordStatus()
            if current != settings { save(current) }
        }
    }

    private func copyFromSystem(_ ssid: String) {
        Task {
            do {
                if let found = try await copySystemPassword(ssid) {
                    passwords[ssid] = found
                    passwordMessage = nil
                } else {
                    passwordMessage = "macOS has no saved password for “\(ssid)”."
                }
            } catch {
                passwordMessage = "Could not copy the password: \(error.localizedDescription)"
            }
        }
    }

    @ViewBuilder
    private func passwordRow(ssid: String) -> some View {
        if !ssid.isEmpty {
            let text = Binding(get: { passwords[ssid] ?? "" }, set: { passwords[ssid] = $0 })
            LabeledContent("Password") {
                VStack(alignment: .trailing, spacing: 4) {
                    HStack {
                        if rendersStaticControls {
                            staticField(String(repeating: "•", count: (passwords[ssid] ?? "").count),
                                        alignment: .leading)
                            Label("Copy from macOS", systemImage: "key")
                                .foregroundStyle(.secondary)
                        } else {
                            SecureField("Password", text: text, prompt: Text("Password"))
                                .labelsHidden()
                            Button("Copy from macOS") { copyFromSystem(ssid) }
                        }
                    }
                    Text(passwordSaved[ssid] == true ? "Password saved" : "No password saved")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var networkNames: [String] {
        guard canDiscoverNetworks else { return [] }
        return Set(knownSSIDs + scannedSSIDs).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private func networkField(_ title: String, ssid: Binding<String>) -> some View {
        let names = networkNames
        let choice = Binding<String?> {
            names.contains(ssid.wrappedValue) ? ssid.wrappedValue : nil
        } set: { selected in
            if let selected { ssid.wrappedValue = selected }
        }

        return LabeledContent(title) {
            HStack {
                if rendersStaticControls {
                    staticField(ssid.wrappedValue, alignment: .leading)
                    Label("Choose…", systemImage: "chevron.up.chevron.down")
                        .foregroundStyle(.secondary)
                } else {
                    TextField(title, text: ssid, prompt: Text("Network name"))
                        .labelsHidden()
                    Picker("Choose \(title)", selection: choice) {
                        Text("Choose…").tag(nil as String?)
                        ForEach(names, id: \.self) { name in
                            Text(name).tag(Optional(name))
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                    .disabled(names.isEmpty)
                }
            }
        }
    }

    private func numberField(_ title: String, value: Binding<Int>, range: ClosedRange<Int>, unit: String) -> some View {
        LabeledContent(title) {
            HStack {
                if rendersStaticControls {
                    staticField(String(value.wrappedValue), alignment: .trailing)
                        .frame(width: 64)
                    Image(systemName: "chevron.up.chevron.down")
                        .foregroundStyle(.secondary)
                } else {
                    TextField(title, value: value, format: .number.grouping(.never))
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                        .frame(width: 64)
                    Stepper(title, value: value, in: range)
                        .labelsHidden()
                }
                Text(unit)
            }
        }
    }

    // ImageRenderer cannot draw the AppKit-backed text fields, pickers, or steppers.
    private func staticField(_ value: String, alignment: Alignment) -> some View {
        Text(value)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity, alignment: alignment)
            .background(.background, in: RoundedRectangle(cornerRadius: 4))
            .overlay {
                RoundedRectangle(cornerRadius: 4).strokeBorder(.quaternary)
            }
    }

    private func scan() {
        isScanning = true
        scanMessage = nil
        Task {
            defer { isScanning = false }
            do {
                scannedSSIDs = try await scanNetworks()
                if scannedSSIDs.isEmpty {
                    scanMessage = "No nearby networks found."
                }
            } catch {
                scanMessage = error.localizedDescription
            }
        }
    }
}
