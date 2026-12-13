import Foundation
import Observation
import WiFiFailoverCore

public protocol StatusEngine: Sendable {
    func updates() async -> AsyncStream<FailoverEngine.Status>
    func switchNow(to network: FailoverEngine.Network) async
    func setAutomaticSwitchingPaused(_ paused: Bool) async
}

extension FailoverEngine: StatusEngine {}

@MainActor
@Observable
public final class StatusViewModel {
    public private(set) var status = FailoverEngine.Status()
    private(set) var lastSwitchDate: Date?

    private let engine: (any StatusEngine)?
    private let clock: any WiFiFailoverCore.Clock
    private let now: () -> Date
    private let notify: (String) -> Void
    private var acceptsActions = true
    private var manualSwitch: Task<Void, Never>?

    public init(
        engine: (any StatusEngine)? = nil,
        clock: any WiFiFailoverCore.Clock = SystemClock(),
        now: @escaping () -> Date = { .now },
        notify: @escaping (String) -> Void = { _ in }
    ) {
        self.engine = engine
        self.clock = clock
        self.now = now
        self.notify = notify
    }

    public var iconName: String {
        switch status.state {
        case .onMain: status.mainHealth == .healthy ? "wifi" : "wifi.exclamationmark"
        case .onFallback: "personalhotspot"
        case .switching: "arrow.triangle.2.circlepath"
        case .noNetwork: "wifi.slash"
        }
    }

    var networkText: String {
        "Current network: \(status.currentSSID ?? "None")"
    }

    var mainHealthText: String {
        let health: String
        switch status.mainHealth {
        case .healthy: health = "Healthy"
        case .degraded: health = "Degraded"
        case .down: health = "Down"
        case nil: health = "Unknown"
        }
        return "Main line: \(health)"
    }

    var pauseActionTitle: String {
        status.automaticSwitchingPaused ? "Resume automatic switching" : "Pause automatic switching"
    }

    var canSwitch: Bool { canPause && manualSwitch == nil && status.state != .switching }
    var canPause: Bool { acceptsActions && engine != nil }

    public func stopAcceptingActions() {
        acceptsActions = false
    }

    public func waitForManualSwitch() async {
        await manualSwitch?.value
    }

    public func observe() async {
        guard let engine else { return }
        await observe(await engine.updates())
    }

    public func observe(_ updates: AsyncStream<FailoverEngine.Status>) async {
        var receivedInitialStatus = false
        for await update in updates {
            guard !Task.isCancelled else { return }
            if let event = update.lastSwitch, event != status.lastSwitch {
                let elapsed = max(.zero, await clock.now - event.time)
                guard !Task.isCancelled else { return }
                let seconds = elapsed.components
                lastSwitchDate = now() - (Double(seconds.seconds) + Double(seconds.attoseconds) / 1e18)
                if receivedInitialStatus {
                    notify(event.ssid)
                }
            }
            status = update
            receivedInitialStatus = true
        }
    }

    func switchNow(to network: FailoverEngine.Network) async {
        guard canSwitch, let engine else { return }
        let task = Task { await engine.switchNow(to: network) }
        manualSwitch = task
        await task.value
        manualSwitch = nil
    }

    func toggleAutomaticSwitching() async {
        guard canPause else { return }
        await engine?.setAutomaticSwitchingPaused(!status.automaticSwitchingPaused)
    }
}
