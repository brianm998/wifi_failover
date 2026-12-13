import SwiftUI
import WiFiFailoverCore

public struct StatusMenuView: View {
    let title = WiFiFailover.name
    private let quit: @MainActor () -> Void

    public init(quit: @escaping @MainActor () -> Void) {
        self.quit = quit
    }

    public var body: some View {
        Text(title)
        Divider()
        Button("Quit", action: quit)
    }
}
