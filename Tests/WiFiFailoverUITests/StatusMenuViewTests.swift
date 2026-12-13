import Foundation
import SwiftUI
import Testing
import WiFiFailoverCore
@testable import WiFiFailoverUI

@MainActor
struct StatusMenuViewTests {
    @Test(arguments: [
        MenuState(.init(state: .onMain, currentSSID: "Home", mainHealth: .healthy),
                  icon: "wifi", network: "Home", health: "Healthy"),
        MenuState(.init(state: .onMain, currentSSID: "Home", mainHealth: .degraded),
                  icon: "wifi.exclamationmark", network: "Home", health: "Degraded"),
        MenuState(.init(state: .onFallback, currentSSID: "Phone", mainHealth: .down),
                  icon: "personalhotspot", network: "Phone", health: "Down"),
        MenuState(.init(state: .switching, currentSSID: "Home", mainHealth: .down),
                  icon: "arrow.triangle.2.circlepath", network: "Home", health: "Down"),
        MenuState(.init(), icon: "wifi.slash", network: "None", health: "Unknown"),
    ])
    func statusMenuRendersOffscreen(_ fixture: MenuState) async throws {
        let engine = FakeStatusEngine([fixture.status])
        let model = StatusViewModel(engine: engine)
        await model.observe()

        #expect(model.iconName == fixture.icon)
        #expect(model.networkText == "Current network: \(fixture.network)")
        #expect(model.mainHealthText == "Main line: \(fixture.health)")
        #expect(model.lastSwitchDate == nil)
        #expect(model.pauseActionTitle == "Pause automatic switching")

        let renderer = ImageRenderer(content: VStack {
            Image(systemName: model.iconName)
            StatusMenuView(model: model) {}
        })
        let image = try #require(renderer.cgImage)
        #expect(image.width > 0)
        #expect(image.height > 0)
    }

    @Test func handlesMenuActionsAndNotifiesOncePerNewSwitch() async {
        let previous = FailoverEngine.NetworkSwitch(ssid: "Home", time: .seconds(10))
        let new = FailoverEngine.NetworkSwitch(ssid: "Phone", time: .seconds(50))
        let engine = FakeStatusEngine([
            .init(state: .onMain, currentSSID: "Home", lastSwitch: previous),
            .init(state: .switching, currentSSID: "Home", lastSwitch: previous),
            .init(state: .onFallback, currentSSID: "Phone", lastSwitch: new),
            .init(state: .onFallback, currentSSID: "Phone", mainHealth: .healthy,
                  lastSwitch: new, automaticSwitchingPaused: true),
        ])
        let now = Date(timeIntervalSince1970: 100)
        var notifications: [String] = []
        let model = StatusViewModel(engine: engine, clock: FixedClock(), now: { now }) {
            notifications.append($0)
        }
        await model.observe()

        #expect(model.lastSwitchDate == now - 10)
        #expect(notifications == ["Phone"])
        #expect(model.pauseActionTitle == "Resume automatic switching")

        await model.switchNow(to: .main)
        await model.switchNow(to: .hotspot)
        await model.toggleAutomaticSwitching()
        #expect(await engine.switches == [.main, .hotspot])
        #expect(await engine.pauseRequests == [false])
    }
}

struct MenuState: Sendable {
    let status: FailoverEngine.Status
    let icon: String
    let network: String
    let health: String

    init(_ status: FailoverEngine.Status, icon: String, network: String, health: String) {
        self.status = status
        self.icon = icon
        self.network = network
        self.health = health
    }
}

private actor FakeStatusEngine: StatusEngine {
    private let statuses: [FailoverEngine.Status]
    private(set) var switches: [FailoverEngine.Network] = []
    private(set) var pauseRequests: [Bool] = []

    init(_ statuses: [FailoverEngine.Status]) {
        self.statuses = statuses
    }

    func updates() -> AsyncStream<FailoverEngine.Status> {
        AsyncStream { continuation in
            for status in statuses {
                continuation.yield(status)
            }
            continuation.finish()
        }
    }

    func switchNow(to network: FailoverEngine.Network) {
        switches.append(network)
    }

    func setAutomaticSwitchingPaused(_ paused: Bool) {
        pauseRequests.append(paused)
    }
}

private struct FixedClock: WiFiFailoverCore.Clock {
    var now: Duration { .seconds(60) }
    func sleep(for duration: Duration) async throws {}
}
