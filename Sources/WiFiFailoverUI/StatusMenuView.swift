import SwiftUI

public struct StatusMenuView: View {
    private let model: StatusViewModel
    private let quit: @MainActor () -> Void

    public init(model: StatusViewModel, quit: @escaping @MainActor () -> Void) {
        self.model = model
        self.quit = quit
    }

    public var body: some View {
        Text(model.networkText)
        Text(model.mainHealthText)
        if let date = model.lastSwitchDate {
            Text("Last switch: \(date, style: .relative) ago")
        } else {
            Text("Last switch: Never")
        }
        if let failure = model.status.joinFailure {
            Text("Could not join \(failure.ssid).")
            Text(String(failure.message.prefix(120)))
        }

        Divider()

        Button("Switch to main now") {
            Task { await model.switchNow(to: .main) }
        }
        .disabled(!model.canSwitch || model.status.state == .onMain)

        Button("Switch to hotspot now") {
            Task { await model.switchNow(to: .hotspot) }
        }
        .disabled(!model.canSwitch || model.status.state == .onFallback)

        Button(model.pauseActionTitle) {
            Task { await model.toggleAutomaticSwitching() }
        }
        .disabled(!model.canPause)

        Divider()

        SettingsLink { Text("Settings…") }
            .keyboardShortcut(",", modifiers: .command)
        Button("Quit", action: quit)
            .keyboardShortcut("q", modifiers: .command)
    }
}
