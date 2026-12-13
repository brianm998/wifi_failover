import Testing
import WiFiFailoverCore

struct HealthMonitorTests {
    @Test func allPassingProbesAreHealthy() async {
        let monitor = HealthMonitor(probes: [FakeProbe([true]), FakeProbe([true])])

        #expect(await monitor.check() == .healthy)
    }

    @Test func intermittentFailuresAreDegradedAndClearTheFailureStreak() async {
        let monitor = HealthMonitor(
            probes: [FakeProbe([false, true, false, true]), FakeProbe([false, false, false, false])],
            failedRoundsBeforeDown: 2
        )

        for _ in 0..<4 {
            #expect(await monitor.check() == .degraded)
        }
    }

    @Test func consecutiveFailedRoundsReportDownAtTheThreshold() async {
        let monitor = HealthMonitor(
            probes: [FakeProbe([false, false, false]), FakeProbe([false, false, false])],
            failedRoundsBeforeDown: 2
        )

        #expect(await monitor.check() == .degraded)
        #expect(await monitor.check() == .down)
        #expect(await monitor.check() == .down)
    }

    @Test func recoveryReturnsToHealthyAndRestartsTheFailureStreak() async {
        let monitor = HealthMonitor(
            probes: [FakeProbe([false, false, true, false]), FakeProbe([false, false, true, false])],
            failedRoundsBeforeDown: 2
        )

        #expect(await monitor.check() == .degraded)
        #expect(await monitor.check() == .down)
        #expect(await monitor.check() == .healthy)
        #expect(await monitor.check() == .degraded)
    }

    @Test func healthySuccessThresholdAllowsAPartialFailure() async {
        let monitor = HealthMonitor(
            probes: [FakeProbe([true]), FakeProbe([true]), FakeProbe([false])],
            minimumHealthySuccesses: 2
        )

        #expect(await monitor.check() == .healthy)
    }
}

private struct FakeClock {
    private(set) var now: Duration = .zero

    mutating func advance(by duration: Duration) {
        now += duration
    }
}

private actor FakeProbe: ConnectivityProbe {
    private var successes: ArraySlice<Bool>
    private var clock = FakeClock()

    init(_ successes: [Bool]) {
        self.successes = successes[...]
    }

    func check() async -> ProbeResult {
        let start = clock.now
        clock.advance(by: .milliseconds(10))
        let latency = clock.now - start
        return successes.removeFirst() ? .success(latency: latency) : .failure(latency: latency)
    }
}
