import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import WiFiFailoverCore
import WiFiFailoverUI

@main
struct ScreenshotTool {
    private static let settings = FailoverSettings(mainSSID: "Home Wi-Fi", fallbackSSID: "Phone Hotspot")
    private static let output = URL(fileURLWithPath: "AppStore/screenshots", isDirectory: true)

    @MainActor
    static func main() async throws {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

        let healthy = FailoverEngine.Status(state: .onMain, currentSSID: settings.mainSSID, mainHealth: .healthy)
        try await writeStatus(healthy, caption: "See when your main connection is healthy", file: "01-main-healthy")

        let fallback = FailoverEngine.Status(
            state: .onFallback,
            currentSSID: settings.fallbackSSID,
            mainHealth: .down,
            lastSwitch: .init(ssid: settings.fallbackSSID, time: .seconds(0))
        )
        try await writeStatus(fallback, caption: "Switch to your hotspot when the internet goes down", file: "02-on-hotspot")

        let settingsView = SettingsView(
            settings: settings,
            save: { _ in },
            canDiscoverNetworks: true,
            knownNetworks: { [settings.mainSSID, settings.fallbackSSID] },
            scanNetworks: { [] },
            launchAtLogin: .constant(true),
            rendersStaticControls: true
        )
        .buttonStyle(ScreenshotButtonStyle())
        .toggleStyle(ScreenshotToggleStyle())
        try write(settingsView, caption: "Set when to switch over and when to return", file: "03-settings")
    }

    @MainActor
    private static func writeStatus(_ status: FailoverEngine.Status, caption: String, file: String) async throws {
        let model = StatusViewModel(engine: ScreenshotStatusEngine(status: status), clock: ScreenshotClock())
        await model.observe()
        let menu = VStack(alignment: .leading, spacing: 10) {
            Label(WiFiFailover.name, systemImage: model.iconName)
                .font(.headline)
            Divider()
            StatusMenuView(model: model) {}
        }
        .buttonStyle(.plain)
        .font(.system(size: 16))
        .padding(20)
        .frame(width: 330, alignment: .leading)
        try write(menu, caption: caption, file: file)
    }

    @MainActor
    private static func write<Content: View>(_ content: Content, caption: String, file: String) throws {
        let canvas = VStack(spacing: 24) {
            Text(caption)
                .font(.system(size: 42, weight: .semibold))
                .foregroundStyle(Color(red: 0.10, green: 0.18, blue: 0.25))
                .lineLimit(1)

            content
                .background(.white, in: RoundedRectangle(cornerRadius: 12))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .shadow(color: .black.opacity(0.16), radius: 14, y: 7)
                .scaleEffect(1.35)
                .frame(height: 650)
        }
        .frame(width: 1440, height: 900)
        .background(Color(red: 0.89, green: 0.93, blue: 0.96))
        .environment(\.colorScheme, .light)
        .environment(\.locale, Locale(identifier: "en_US"))

        let renderer = ImageRenderer(content: canvas)
        renderer.scale = 2
        renderer.isOpaque = true

        let url = output.appendingPathComponent(file).appendingPathExtension("png")
        guard let image = renderer.cgImage,
              let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: url])
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: url])
        }
        print(url.path)
    }
}

private struct ScreenshotButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isEnabled ? Color.primary : Color.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(.background, in: RoundedRectangle(cornerRadius: 5))
            .overlay {
                RoundedRectangle(cornerRadius: 5).strokeBorder(.quaternary)
            }
    }
}

private struct ScreenshotToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Label {
            configuration.label
        } icon: {
            Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                .foregroundStyle(configuration.isOn ? Color.accentColor : Color.secondary)
        }
    }
}

private struct ScreenshotStatusEngine: StatusEngine {
    let status: FailoverEngine.Status

    func updates() async -> AsyncStream<FailoverEngine.Status> {
        AsyncStream { continuation in
            continuation.yield(status)
            continuation.finish()
        }
    }

    func switchNow(to network: FailoverEngine.Network) async {}
    func setAutomaticSwitchingPaused(_ paused: Bool) async {}
}

private struct ScreenshotClock: WiFiFailoverCore.Clock {
    var now: Duration { .seconds(180) }
    func sleep(for duration: Duration) async throws {}
}
