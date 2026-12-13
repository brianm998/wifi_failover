public actor FailoverEngine {
    public enum State: Equatable, Sendable {
        case onMain
        case onFallback
        case switching
        case noNetwork
    }

    public struct Settings: Sendable {
        public let switchBackAfter: Duration
        public let autoSwitchBack: Bool

        public init(switchBackAfter: Duration = .seconds(120), autoSwitchBack: Bool = true) {
            precondition(switchBackAfter >= .zero)
            self.switchBackAfter = switchBackAfter
            self.autoSwitchBack = autoSwitchBack
        }
    }

    public struct JoinFailure: Equatable, Sendable {
        public let ssid: String
        public let message: String
    }

    public struct Status: Equatable, Sendable {
        public let state: State
        public let joinFailure: JoinFailure?
    }

    private struct Retry {
        let failure: JoinFailure
        let delay: Duration
        let nextAttempt: Duration
    }

    private let mainSSID: String
    private let fallbackSSID: String
    private let controller: any WiFiController
    private let mainLineChecker: any MainLineChecker
    private let clock: any Clock
    private let settings: Settings
    private let pollInterval: Duration
    private var healthMonitor: HealthMonitor
    private var association: State = .noNetwork
    private var mainHealthySince: Duration?
    private var retry: Retry?
    private var isRunning = false
    private var isChecking = false

    private var observers: [Int: AsyncStream<Status>.Continuation] = [:]
    private var nextObserverID = 0
    public private(set) var status = Status(state: .noNetwork, joinFailure: nil)

    public init(
        mainSSID: String,
        fallbackSSID: String,
        controller: any WiFiController,
        healthMonitor: HealthMonitor,
        mainLineChecker: any MainLineChecker,
        clock: any Clock = SystemClock(),
        settings: Settings = Settings(),
        pollInterval: Duration = .seconds(5)
    ) {
        precondition(mainSSID != fallbackSSID)
        precondition(pollInterval > .zero)
        self.mainSSID = mainSSID
        self.fallbackSSID = fallbackSSID
        self.controller = controller
        self.healthMonitor = healthMonitor
        self.mainLineChecker = mainLineChecker
        self.clock = clock
        self.settings = settings
        self.pollInterval = pollInterval
    }

    /// Each subscriber receives the current status and subsequent changes.
    public func updates() -> AsyncStream<Status> {
        let id = nextObserverID
        nextObserverID += 1
        let (stream, continuation) = AsyncStream<Status>.makeStream()
        observers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeObserver(id) }
        }
        continuation.yield(status)
        return stream
    }

    /// Runs one round immediately, then checks periodically until cancelled.
    public func run() async {
        guard !isRunning else { return }
        isRunning = true
        defer {
            isRunning = false
            mainHealthySince = nil
        }

        while !Task.isCancelled {
            await checkOnce()
            do {
                try await clock.sleep(for: pollInterval)
            } catch {
                return
            }
        }
    }

    /// Runs one round. An in-flight round retains exclusive access to Wi-Fi.
    public func checkOnce() async {
        guard !isChecking, !Task.isCancelled else { return }
        isChecking = true
        defer { isChecking = false }

        observeAssociation(await controller.currentSSID())
        guard !Task.isCancelled else { return }

        switch association {
        case .onMain:
            switch await healthMonitor.check() {
            case .down:
                await join(fallbackSSID)
            case .healthy:
                retry = nil
                publish(.onMain)
            case .degraded:
                break
            }
        case .onFallback:
            await checkForRecovery()
        case .noNetwork:
            await join(retry?.failure.ssid ?? mainSSID)
        case .switching:
            break
        }
    }

    private func checkForRecovery() async {
        guard settings.autoSwitchBack else { return }
        guard await mainLineChecker.checkMainLine(ssid: mainSSID) == .healthy else {
            mainHealthySince = nil
            return
        }

        let now = await clock.now
        let healthySince = mainHealthySince ?? now
        mainHealthySince = healthySince
        if now - healthySince >= settings.switchBackAfter {
            await join(mainSSID)
        }
    }

    private func join(_ ssid: String) async {
        let previousRetry = retry?.failure.ssid == ssid ? retry : nil
        if let previousRetry, await clock.now < previousRetry.nextAttempt { return }
        guard !Task.isCancelled else { return }

        publish(.switching)
        do {
            try await controller.join(ssid: ssid)
            retry = nil
            observeAssociation(ssid)
        } catch {
            let currentSSID = await controller.currentSSID()
            if currentSSID != ssid && !(Task.isCancelled && error is CancellationError) {
                let delay = previousRetry.map { min($0.delay * 2, .seconds(60)) } ?? .seconds(5)
                retry = Retry(
                    failure: JoinFailure(ssid: ssid, message: String(describing: error)),
                    delay: delay,
                    nextAttempt: await clock.now + delay
                )
            }
            observeAssociation(currentSSID)
        }
    }

    private func observeAssociation(_ ssid: String?) {
        let current: State
        switch ssid {
        case mainSSID: current = .onMain
        case fallbackSSID: current = .onFallback
        default: current = .noNetwork
        }

        if current != association {
            if association == .onMain {
                healthMonitor = healthMonitor.freshForConnection()
            }
            mainHealthySince = nil
            association = current
        }
        if retry?.failure.ssid == ssid {
            retry = nil
        }
        publish(current)
    }

    private func publish(_ state: State) {
        let next = Status(state: state, joinFailure: retry?.failure)
        guard next != status else { return }
        status = next
        for observer in observers.values {
            observer.yield(next)
        }
    }

    private func removeObserver(_ id: Int) {
        observers[id] = nil
    }
}
