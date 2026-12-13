import AppKit
import Observation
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
        } label: {
            Label(WiFiFailover.name, systemImage: appDelegate.statusModel.iconName)
        }

        Settings {
            NetworkSettings(configuration: appDelegate.configuration, save: appDelegate.configure)
        }
    }
}

private struct NetworkConfiguration: Equatable {
    var mainSSID: String
    var hotspotSSID: String

    var isValid: Bool {
        !mainSSID.isEmpty && !hotspotSSID.isEmpty && mainSSID != hotspotSSID
    }
}

private struct NetworkSettings: View {
    @State private var configuration: NetworkConfiguration
    let save: (NetworkConfiguration) -> Void

    init(configuration: NetworkConfiguration, save: @escaping (NetworkConfiguration) -> Void) {
        _configuration = State(initialValue: configuration)
        self.save = save
    }

    var body: some View {
        Form {
            TextField("Main network", text: $configuration.mainSSID)
            TextField("Hotspot network", text: $configuration.hotspotSSID)
            Button("Save") { save(configuration) }
                .disabled(!configuration.isValid)
        }
        .padding()
        .frame(width: 340)
    }
}

@MainActor
@Observable
private final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let locationPermission = LocationPermission()
    let controller = CoreWLANController()
    let joinSSID: String? = {
        let arguments = CommandLine.arguments.dropFirst()
        guard let option = arguments.firstIndex(of: "--join-ssid") else { return nil }
        return arguments[arguments.index(after: option)...].first
    }()

    private(set) var configuration = NetworkConfiguration(
        mainSSID: UserDefaults.standard.string(forKey: "mainSSID") ?? "",
        hotspotSSID: UserDefaults.standard.string(forKey: "hotspotSSID") ?? ""
    )
    private(set) var statusModel = StatusViewModel()
    private var monitoring: Task<Void, Never>?

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().delegate = self
        }
        locationPermission.requestIfNeeded()
        followLocationPermission()
    }

    func configure(_ configuration: NetworkConfiguration) {
        guard configuration.isValid, configuration != self.configuration else { return }
        self.configuration = configuration
        UserDefaults.standard.set(configuration.mainSSID, forKey: "mainSSID")
        UserDefaults.standard.set(configuration.hotspotSSID, forKey: "hotspotSSID")
        restartMonitoring()
    }

    private func followLocationPermission() {
        withObservationTracking {
            _ = locationPermission.status
        } onChange: { [weak self] in
            Task { @MainActor in self?.followLocationPermission() }
        }
        restartMonitoring()
    }

    private func restartMonitoring() {
        let previous = monitoring
        previous?.cancel()
        statusModel = StatusViewModel()
        guard locationPermission.menuMessage == nil, configuration.isValid, joinSSID == nil else { return }

        let probes = [
            HTTPProbe(urls: [URL(string: "https://www.apple.com/library/test/success.html")!]),
            HTTPProbe(urls: [URL(string: "https://www.gstatic.com/generate_204")!]),
        ]
        let clock = SystemClock()
        let engine = FailoverEngine(
            mainSSID: configuration.mainSSID,
            fallbackSSID: configuration.hotspotSSID,
            controller: controller,
            healthMonitor: HealthMonitor(probes: probes),
            mainLineChecker: MainLineProbe(controller: controller, fallbackSSID: configuration.hotspotSSID, probes: probes),
            clock: clock,
            settings: .init(recoveryCheckInterval: .seconds(60))
        )
        let model = StatusViewModel(engine: engine, clock: clock, notify: Self.notifySwitch)

        monitoring = Task { [weak self] in
            await previous?.value
            guard !Task.isCancelled else { return }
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
