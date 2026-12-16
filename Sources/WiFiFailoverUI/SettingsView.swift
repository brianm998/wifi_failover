import SwiftUI
import WiFiFailoverCore

public struct SettingsView: View {
    @State private var draft: FailoverSettings
    @State private var knownSSIDs: [String] = []
    @State private var scannedSSIDs: [String] = []
    @State private var isScanning = false
    @State private var scanMessage: String?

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
        rendersStaticControls: Bool = false
    ) {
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
                networkField("Fallback hotspot", ssid: $draft.fallbackSSID)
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
                Button("Save Settings") { save(draft) }
                    .disabled(draft == settings || draft.validationError != nil)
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
