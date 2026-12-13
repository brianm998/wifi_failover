import AppKit
import SwiftUI
import WiFiFailoverCore
import WiFiFailoverUI

@main
struct WiFiFailoverApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var isJoining = false
    @State private var joinMessage: String?

    private let controller = CoreWLANController()
    private let joinSSID: String? = {
        let arguments = CommandLine.arguments.dropFirst()
        guard let option = arguments.firstIndex(of: "--join-ssid") else { return nil }
        return arguments[arguments.index(after: option)...].first
    }()

    var body: some Scene {
        MenuBarExtra(WiFiFailover.name, systemImage: "wifi") {
            if let message = appDelegate.locationPermission.menuMessage {
                Text(message)
            } else if let joinSSID, !joinSSID.isEmpty {
                Button("Join \(joinSSID)") {
                    isJoining = true
                    joinMessage = "Joining \(joinSSID)…"
                    Task {
                        defer { isJoining = false }
                        do {
                            try await controller.join(ssid: joinSSID)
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
            StatusMenuView {
                NSApp.terminate(nil)
            }
        }
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    let locationPermission = LocationPermission()

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        locationPermission.requestIfNeeded()
    }
}
