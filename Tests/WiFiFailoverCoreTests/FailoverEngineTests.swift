import Testing
import WiFiFailoverCore

struct FailoverEngineTests {
    @Test(.timeLimit(.minutes(1))) func failoverAfterConsecutiveFailedInternetRounds() async {
        let fixture = Fixture(initialSSID: "Main", probeResults: [false, false, false])
        let updates = await fixture.engine.updates()
        var iterator = updates.makeAsyncIterator()
        #expect(await iterator.next()?.state == .noNetwork)

        for _ in 0..<2 {
            await fixture.engine.checkOnce()
            #expect(await fixture.engine.status.state == .onMain)
            #expect(await fixture.controller.joins.isEmpty)
        }

        await fixture.engine.checkOnce()

        #expect(await fixture.controller.joins == ["Hotspot"])
        #expect(await iterator.next()?.state == .onMain)
        #expect(await iterator.next()?.mainHealth == .degraded)
        let switching = await iterator.next()
        #expect(switching?.state == .switching)
        #expect(switching?.mainHealth == .down)
        let fallback = await iterator.next()
        #expect(fallback?.state == .onFallback)
        #expect(fallback?.currentSSID == "Hotspot")
        #expect(fallback?.lastSwitch == .init(ssid: "Hotspot", time: .zero))
    }

    @Test func pausingKeepsMainHealthCurrentAndAllowsManualSwitches() async {
        let fixture = Fixture(initialSSID: "Main", probeResults: [false, false, false])
        await fixture.engine.setAutomaticSwitchingPaused(true)
        for _ in 0..<3 { await fixture.engine.checkOnce() }

        #expect(await fixture.engine.status.mainHealth == .down)
        #expect(await fixture.controller.joins.isEmpty)

        await fixture.clock.advance(by: .seconds(5))
        await fixture.engine.switchNow(to: .hotspot)
        await fixture.engine.checkOnce()

        #expect(await fixture.controller.joins == ["Hotspot"])
        #expect(await fixture.checker.checkedSSIDs.isEmpty)
        #expect(await fixture.engine.status.automaticSwitchingPaused)
        #expect(await fixture.engine.status.lastSwitch == .init(ssid: "Hotspot", time: .seconds(5)))
    }

    @Test func switchBackAtTheEndOfTheDefaultHealthyWindow() async {
        let fixture = Fixture(initialSSID: "Hotspot", mainHealth: [.healthy, .healthy, .healthy])

        await fixture.engine.checkOnce()
        await fixture.clock.advance(by: .seconds(119))
        await fixture.engine.checkOnce()
        #expect(await fixture.engine.status.state == .onFallback)
        #expect(await fixture.controller.joins.isEmpty)

        await fixture.clock.advance(by: .seconds(1))
        await fixture.engine.checkOnce()
        #expect(await fixture.engine.status.state == .onMain)
        #expect(await fixture.controller.joins == ["Main"])
        #expect(await fixture.checker.checkedSSIDs == ["Main", "Main", "Main"])
    }

    @Test func degradedAndDownResultsBothInterruptTheHealthyWindow() async {
        let fixture = Fixture(
            initialSSID: "Hotspot",
            mainHealth: [.healthy, .degraded, .healthy, .down, .healthy, .degraded],
            settings: .init(switchBackAfter: .seconds(30))
        )

        for _ in 0..<6 {
            await fixture.engine.checkOnce()
            await fixture.clock.advance(by: .seconds(20))
        }

        #expect(await fixture.engine.status.state == .onFallback)
        #expect(await fixture.controller.joins.isEmpty)
    }

    @Test func recoveryChecksCanRunLessOftenThanAssociationPolling() async {
        let fixture = Fixture(
            initialSSID: "Hotspot",
            mainHealth: [.healthy, .healthy],
            settings: .init(switchBackAfter: .seconds(60), recoveryCheckInterval: .seconds(60))
        )

        await fixture.engine.checkOnce()
        await fixture.clock.advance(by: .seconds(59))
        await fixture.engine.checkOnce()
        #expect(await fixture.checker.checkedSSIDs == ["Main"])
        #expect(await fixture.controller.joins.isEmpty)

        await fixture.clock.advance(by: .seconds(1))
        await fixture.engine.checkOnce()
        #expect(await fixture.checker.checkedSSIDs == ["Main", "Main"])
        #expect(await fixture.controller.joins == ["Main"])
    }

    @Test func pollingChecksMainAtTheConfiguredInterval() async {
        let fixture = Fixture(
            initialSSID: "Hotspot",
            mainHealth: [.healthy, .healthy, .healthy],
            settings: .init(switchBackAfter: .seconds(20)),
            pollInterval: .seconds(10),
            sleepsBeforeStopping: 2
        )

        await fixture.engine.run()

        #expect(await fixture.clock.now == .seconds(20))
        #expect(await fixture.checker.checkedSSIDs.count == 3)
        #expect(await fixture.controller.joins == ["Main"])
    }

    @Test func disablingAutomaticSwitchBackSkipsMainChecks() async {
        let fixture = Fixture(
            initialSSID: "Hotspot",
            settings: .init(switchBackAfter: .zero, autoSwitchBack: false)
        )

        await fixture.engine.checkOnce()

        #expect(await fixture.engine.status.state == .onFallback)
        #expect(await fixture.checker.checkedSSIDs.isEmpty)
        #expect(await fixture.controller.joins.isEmpty)
    }

    @Test func failedJoinsReportTheErrorAndBackOffBetweenAttempts() async throws {
        let fixture = Fixture(
            initialSSID: "Main",
            probeResults: Array(repeating: false, count: 7),
            joinOutcomes: [.keepCurrentSSID, .disconnect, .success]
        )

        for _ in 0..<3 { await fixture.engine.checkOnce() }

        let status = await fixture.engine.status
        let failure = try #require(status.joinFailure)
        #expect(status.state == .onMain)
        #expect(failure.ssid == "Hotspot")
        #expect(failure.message.contains("unavailable"))

        await fixture.clock.advance(by: .seconds(4))
        await fixture.engine.checkOnce()
        #expect(await fixture.controller.joins.count == 1)

        await fixture.clock.advance(by: .seconds(1))
        await fixture.engine.checkOnce()
        #expect(await fixture.controller.joins.count == 2)
        #expect(await fixture.engine.status.state == .noNetwork)

        await fixture.clock.advance(by: .seconds(9))
        await fixture.engine.checkOnce()
        #expect(await fixture.controller.joins.count == 2)

        await fixture.clock.advance(by: .seconds(1))
        await fixture.engine.checkOnce()
        #expect(await fixture.controller.joins == ["Hotspot", "Hotspot", "Hotspot"])
        #expect(await fixture.engine.status.state == .onFallback)
        #expect(await fixture.engine.status.joinFailure == nil)
    }

    @Test func aFailedSwitchBackRequiresMainToStayHealthyThroughTheRetry() async {
        let fixture = Fixture(
            initialSSID: "Hotspot",
            mainHealth: [.healthy, .healthy, .down, .healthy, .healthy],
            settings: .init(switchBackAfter: .seconds(10)),
            joinOutcomes: [.keepCurrentSSID, .success]
        )

        await fixture.engine.checkOnce()
        await fixture.clock.advance(by: .seconds(10))
        await fixture.engine.checkOnce()
        #expect(await fixture.engine.status.joinFailure?.ssid == "Main")

        await fixture.clock.advance(by: .seconds(5))
        await fixture.engine.checkOnce()
        await fixture.engine.checkOnce()
        #expect(await fixture.controller.joins == ["Main"])
        #expect(await fixture.engine.status.state == .onFallback)

        await fixture.clock.advance(by: .seconds(10))
        await fixture.engine.checkOnce()
        #expect(await fixture.controller.joins == ["Main", "Main"])
        #expect(await fixture.engine.status.state == .onMain)
        #expect(await fixture.engine.status.joinFailure == nil)
    }

    @Test func returningToMainStartsAFreshFailureStreak() async {
        let fixture = Fixture(
            initialSSID: "Main",
            probeResults: Array(repeating: false, count: 6),
            mainHealth: [.healthy],
            settings: .init(switchBackAfter: .zero)
        )

        for _ in 0..<3 { await fixture.engine.checkOnce() }
        await fixture.engine.checkOnce()

        for _ in 0..<2 {
            await fixture.engine.checkOnce()
            #expect(await fixture.engine.status.state == .onMain)
        }
        await fixture.engine.checkOnce()
        #expect(await fixture.controller.joins == ["Hotspot", "Main", "Hotspot"])
    }
}

private struct Fixture {
    let controller: FakeController
    let checker: FakeMainLineChecker
    let clock: ManualClock
    let engine: FailoverEngine

    init(
        initialSSID: String?,
        probeResults: [Bool] = [],
        mainHealth: [Health] = [],
        settings: FailoverEngine.Settings = .init(),
        pollInterval: Duration = .seconds(5),
        sleepsBeforeStopping: Int = 0,
        joinOutcomes: [FakeController.Outcome] = []
    ) {
        controller = FakeController(ssid: initialSSID, outcomes: joinOutcomes)
        checker = FakeMainLineChecker(mainHealth)
        clock = ManualClock(sleepsBeforeStopping: sleepsBeforeStopping)
        engine = FailoverEngine(
            mainSSID: "Main",
            fallbackSSID: "Hotspot",
            controller: controller,
            healthMonitor: HealthMonitor(probes: [ScriptedProbe(probeResults)]),
            mainLineChecker: checker,
            clock: clock,
            settings: settings,
            pollInterval: pollInterval
        )
    }
}

private actor FakeController: WiFiController {
    enum Outcome {
        case keepCurrentSSID
        case disconnect
        case success
    }

    enum JoinError: Error { case unavailable }

    private var ssid: String?
    private var outcomes: ArraySlice<Outcome>
    private(set) var joins: [String] = []

    init(ssid: String?, outcomes: [Outcome]) {
        self.ssid = ssid
        self.outcomes = outcomes[...]
    }

    func currentSSID() async -> String? { ssid }

    func join(ssid: String) async throws {
        joins.append(ssid)
        switch outcomes.popFirst() ?? .success {
        case .keepCurrentSSID:
            throw JoinError.unavailable
        case .disconnect:
            self.ssid = nil
            throw JoinError.unavailable
        case .success:
            self.ssid = ssid
        }
    }
}

private actor FakeMainLineChecker: MainLineChecker {
    private var health: ArraySlice<Health>
    private(set) var checkedSSIDs: [String] = []

    init(_ health: [Health]) { self.health = health[...] }

    func checkMainLine(ssid: String) async -> Health {
        checkedSSIDs.append(ssid)
        return health.removeFirst()
    }
}

private actor ManualClock: WiFiFailoverCore.Clock {
    private(set) var now: Duration = .zero
    private var sleepsBeforeStopping: Int

    init(sleepsBeforeStopping: Int) { self.sleepsBeforeStopping = sleepsBeforeStopping }

    func advance(by duration: Duration) { now += duration }

    func sleep(for duration: Duration) async throws {
        guard sleepsBeforeStopping > 0 else { throw CancellationError() }
        sleepsBeforeStopping -= 1
        advance(by: duration)
    }
}

private actor ScriptedProbe: ConnectivityProbe {
    private var results: ArraySlice<Bool>

    init(_ results: [Bool]) { self.results = results[...] }

    func check() async -> ProbeResult {
        results.removeFirst() ? .success(latency: .zero) : .failure(latency: .zero)
    }
}
