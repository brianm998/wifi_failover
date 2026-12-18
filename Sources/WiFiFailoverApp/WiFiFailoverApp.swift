import AppKit
import Observation
import OSLog
import ServiceManagement
import SwiftUI
import UserNotifications
import WiFiFailoverCore
import WiFiFailoverUI

@main
struct WiFiFailoverApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var isJoining = false
    @State private var joinMessage: String?

    var body: some Scene {
        MenuBarExtra {
            if appDelegate.isSandboxProbe {
                Button("Quit Wi-Fi Failover") { NSApp.terminate(nil) }
            } else {
                if let message = appDelegate.locationPermission.menuMessage {
                    Text(message)
                } else if let joinSSID = appDelegate.joinSSID, !joinSSID.isEmpty {
                    Button("Join \(joinSSID)") {
                        isJoining = true
                        joinMessage = "Joining \(joinSSID)…"
                        Task {
                            defer { isJoining = false }
                            do {
                                try await appDelegate.controller.join(ssid: joinSSID)
                                joinMessage = "Joined \(joinSSID)."
                            } catch {
                                joinMessage = error.localizedDescription
                            }
                        }
                    }
                    .disabled(isJoining)
                    if let joinMessage {
                        Text(joinMessage)
                    }
                }
                StatusMenuView(model: appDelegate.statusModel) {
                    NSApp.terminate(nil)
                }
            }
        } label: {
            Label(WiFiFailover.name, systemImage: appDelegate.statusModel.iconName)
        }

        Settings {
            SettingsView(
                settings: appDelegate.settings,
                save: appDelegate.saveSettings,
                canDiscoverNetworks: appDelegate.locationPermission.menuMessage == nil,
                knownNetworks: { await appDelegate.controller.knownNetworkNames() },
                scanNetworks: { try await appDelegate.controller.scanNetworkNames() },
                // A closure, not `set: appDelegate.setLaunchAtLogin`: passing the
                // @MainActor method reference makes Swift 6.2.1 crash in IRGen
                // (SmallVector overflow) while emitting its @isolated(any) thunk.
                launchAtLogin: Binding(
                    get: { appDelegate.launchAtLogin },
                    set: { appDelegate.setLaunchAtLogin($0) }
                ),
                loginApprovalRequired: appDelegate.loginStatus == .requiresApproval,
                loginError: appDelegate.loginError,
                openLoginItems: { SMAppService.openSystemSettingsLoginItems() },
                hasPassword: { ssid in
                    ((try? await appDelegate.passwordStore.password(for: ssid)) ?? nil) != nil
                },
                savePassword: { ssid, password in
                    try await appDelegate.passwordStore.setPassword(password, for: ssid)
                },
                copySystemPassword: { ssid in
                    try await appDelegate.controller.copySystemPassword(for: ssid)
                }
            )
            .onAppear { appDelegate.refreshLoginStatus() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                appDelegate.refreshLoginStatus()
            }
        }
    }
}

@MainActor
@Observable
private final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let locationPermission = LocationPermission()
    let passwordStore = KeychainPasswordStore()
    let controller: CoreWLANController

    override init() {
        controller = CoreWLANController(passwordStore: passwordStore)
        super.init()
    }

    let joinSSID: String? = {
        let arguments = CommandLine.arguments.dropFirst()
        guard let option = arguments.firstIndex(of: "--join-ssid") else { return nil }
        return arguments[arguments.index(after: option)...].first
    }()

    private let settingsStore = SettingsStore()
    private(set) var settings = SettingsStore().load()
    private(set) var loginStatus = SMAppService.Status.notRegistered
    private(set) var loginError: String?
    private(set) var statusModel = StatusViewModel()
    private var monitoring: Task<Void, Never>?
    private let sandboxProbe = SandboxProbe(arguments: CommandLine.arguments.dropFirst())
    private var sandboxProbeStarted = false

    var isSandboxProbe: Bool { sandboxProbe != nil }

    var launchAtLogin: Bool {
        loginStatus == .enabled || loginStatus == .requiresApproval
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let sandboxProbe {
            if sandboxProbe.ssid != nil {
                locationPermission.requestIfNeeded()
                waitForProbeLocationPermission()
            } else {
                runSandboxProbe()
            }
            return
        }
        if Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().delegate = self
        }
        locationPermission.requestIfNeeded()
        followLocationPermission()
    }

    func saveSettings(_ settings: FailoverSettings) {
        guard settings != self.settings else { return }
        let previous = self.settings
        do {
            try settingsStore.save(settings)
        } catch {
            return
        }
        self.settings = settings
        var engineSettings = settings
        engineSettings.notifyOnSwitch = previous.notifyOnSwitch
        if engineSettings != previous {
            restartMonitoring()
        }
    }

    func refreshLoginStatus() {
        loginStatus = SMAppService.mainApp.status
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        refreshLoginStatus()
        loginError = nil
        guard enabled != launchAtLogin else { return }
        defer { refreshLoginStatus() }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            loginError = error.localizedDescription
        }
    }

    private func followLocationPermission() {
        withObservationTracking {
            _ = locationPermission.status
        } onChange: { [weak self] in
            Task { @MainActor in self?.followLocationPermission() }
        }
        restartMonitoring()
    }

    private func waitForProbeLocationPermission() {
        let status = withObservationTracking {
            locationPermission.status
        } onChange: { [weak self] in
            Task { @MainActor in self?.runSandboxProbe() }
        }
        if status == .notDetermined {
            // Still produce a report if macOS never resolves the permission request.
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(60))
                self?.runSandboxProbe()
            }
        } else {
            runSandboxProbe()
        }
    }

    private func runSandboxProbe() {
        guard let sandboxProbe, !sandboxProbeStarted else { return }
        sandboxProbeStarted = true
        Task {
            let report = await sandboxProbe.report(using: controller)
            let logger = Logger(subsystem: "com.brianm998.WiFiFailover", category: "sandbox-probe")
            logger.notice("\(report, privacy: .public)")

            let alert = NSAlert()
            alert.messageText = "Wi-Fi Failover Sandbox Probe"
            alert.informativeText = report
            NSApp.activate()
            alert.runModal()
            NSApp.terminate(nil)
        }
    }

    private func restartMonitoring() {
        let previous = monitoring
        let previousModel = statusModel
        previous?.cancel()
        previousModel.stopAcceptingActions()
        let settings = self.settings
        guard !isSandboxProbe, locationPermission.menuMessage == nil,
              settings.validationError == nil, joinSSID == nil else {
            statusModel = StatusViewModel()
            monitoring = Task {
                await previous?.value
                await previousModel.waitForManualSwitch()
            }
            return
        }

        let probes = [
            HTTPProbe(urls: [URL(string: "https://www.apple.com/library/test/success.html")!]),
            HTTPProbe(urls: [URL(string: "https://www.gstatic.com/generate_204")!]),
        ]
        let clock = SystemClock()
        let engine = FailoverEngine(
            mainSSID: settings.mainSSID,
            fallbackSSID: settings.fallbackSSID,
            controller: controller,
            healthMonitor: HealthMonitor(probes: probes, failedRoundsBeforeDown: settings.failuresBeforeFailover),
            mainLineChecker: MainLineProbe(controller: controller, fallbackSSID: settings.fallbackSSID, probes: probes),
            clock: clock,
            settings: .init(
                switchBackAfter: .seconds(settings.stableTimeSeconds),
                autoSwitchBack: settings.autoSwitchBack,
                recoveryCheckInterval: .seconds(60)
            ),
            pollInterval: .seconds(settings.checkIntervalSeconds)
        )
        let model = StatusViewModel(engine: engine, clock: clock, notify: { [weak self] ssid in
            guard self?.settings.notifyOnSwitch == true else { return }
            Self.notifySwitch(to: ssid)
        })

        monitoring = Task { [weak self] in
            await previous?.value
            await previousModel.waitForManualSwitch()
            guard !Task.isCancelled else { return }
            if previousModel.status.automaticSwitchingPaused {
                await engine.setAutomaticSwitchingPaused(true)
            }
            let updates = await engine.updates()
            guard !Task.isCancelled else { return }
            self?.statusModel = model
            await withTaskGroup(of: Void.self) { group in
                group.addTask { await model.observe(updates) }
                await engine.run()
                group.cancelAll()
            }
        }
    }

    private static func notifySwitch(to ssid: String) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            guard (try? await center.requestAuthorization(options: [.alert])) == true else { return }
            let content = UNMutableNotificationContent()
            content.title = WiFiFailover.name
            content.body = "Switched to \(ssid)."
            try? await center.add(UNNotificationRequest(
                identifier: UUID().uuidString,
                content: content,
                trigger: nil
            ))
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }
}
