import AppKit
import SwiftUI
import WiFiFailoverCore
import WiFiFailoverUI

@main
struct WiFiFailoverApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra(WiFiFailover.name, systemImage: "wifi") {
            StatusMenuView {
                NSApp.terminate(nil)
            }
        }
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}
