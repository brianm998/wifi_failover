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
        public let recoveryCheckInterval: Duration

        public init(
            switchBackAfter: Duration = .seconds(120),
            autoSwitchBack: Bool = true,
            recoveryCheckInterval: Duration = .zero
        ) {
            precondition(switchBackAfter >= .zero)
            precondition(recoveryCheckInterval >= .zero)
            self.switchBackAfter = switchBackAfter
            self.autoSwitchBack = autoSwitchBack
            self.recoveryCheckInterval = recoveryCheckInterval
        }
    }

    public struct JoinFailure: Equatable, Sendable {
        public let ssid: String
        public let message: String
    }

    public struct Status: Equatable, Sendable {
        public let state: State
        public let joinFailure: JoinFailure?
        public let currentSSID: String?
        public let mainHealth: Health?
        public let lastSwitch: NetworkSwitch?
        public let automaticSwitchingPaused: Bool

        public init(
            state: State = .noNetwork,
            joinFailure: JoinFailure? = nil,
            currentSSID: String? = nil,
            mainHealth: Health? = nil,
            lastSwitch: NetworkSwitch? = nil,
            automaticSwitchingPaused: Bool = false
        ) {
            self.state = state
            self.joinFailure = joinFailure
            self.currentSSID = currentSSID
            self.mainHealth = mainHealth
            self.lastSwitch = lastSwitch
            self.automaticSwitchingPaused = automaticSwitchingPaused
        }
    }

    public struct NetworkSwitch: Equatable, Sendable {
        public let ssid: String
        public let time: Duration

        public init(ssid: String, time: Duration) {
            self.ssid = ssid
            self.time = time
        }
    }

    public enum Network: Equatable, Sendable {
        case main
        case hotspot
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
    private var currentSSID: String?
    private var mainHealth: Health?
    private var lastSwitch: NetworkSwitch?
    private var automaticSwitchingPaused = false
    private var pendingManualSwitch: Network?
    private var mainHealthySince: Duration?
    private var nextRecoveryCheck: Duration?
    private var retry: Retry?
    private var isRunning = false
    private var isChecking = false

    private var observers: [Int: AsyncStream<Status>.Continuation] = [:]
    private var nextObserverID = 0
    public private(set) var status = Status()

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

        await checkConnection()
        await performPendingSwitches()
    }

    public func setAutomaticSwitchingPaused(_ paused: Bool) {
        automaticSwitchingPaused = paused
        mainHealthySince = nil
        publish(status.state)
    }

    /// A manual request takes precedence over the next automatic switch and
    /// waits for any Wi-Fi operation already in progress.
    public func switchNow(to network: Network) async {
        pendingManualSwitch = network
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        await performPendingSwitches()
    }

    private func performPendingSwitches() async {
        while let network = pendingManualSwitch, !Task.isCancelled {
            pendingManualSwitch = nil
            observeAssociation(await controller.currentSSID())
            let ssid = network == .main ? mainSSID : fallbackSSID
            guard currentSSID != ssid else { continue }
            await join(ssid, automatic: false)
        }
    }

    private var canSwitchAutomatically: Bool {
        !automaticSwitchingPaused && pendingManualSwitch == nil
    }

    private func checkConnection() async {
        observeAssociation(await controller.currentSSID())
        guard !Task.isCancelled else { return }

        switch association {
        case .onMain:
            let health = await healthMonitor.check()
            mainHealth = health
            switch health {
            case .down:
                await join(fallbackSSID)
            case .healthy:
                retry = nil
            case .degraded:
                break
            }
            publish(association)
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
        // A checker may temporarily associate with main, so skip it while paused.
        guard canSwitchAutomatically else { return }
        let checkTime = await clock.now
        guard canSwitchAutomatically else { return }
        if let nextRecoveryCheck, checkTime < nextRecoveryCheck { return }
        let health = await mainLineChecker.checkMainLine(ssid: mainSSID)
        nextRecoveryCheck = await clock.now + settings.recoveryCheckInterval
        mainHealth = health
        observeAssociation(await controller.currentSSID())
        guard association == .onFallback, health == .healthy, canSwitchAutomatically else {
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

    private func join(_ ssid: String, automatic: Bool = true) async {
        let previousRetry = retry?.failure.ssid == ssid ? retry : nil
        if automatic, let previousRetry, await clock.now < previousRetry.nextAttempt { return }
        guard !Task.isCancelled, !automatic || canSwitchAutomatically else { return }

        publish(.switching)
        do {
            try await controller.join(ssid: ssid)
            retry = nil
            lastSwitch = NetworkSwitch(ssid: ssid, time: await clock.now)
            observeAssociation(ssid)
        } catch {
            let currentSSID = await controller.currentSSID()
            if currentSSID == ssid {
                lastSwitch = NetworkSwitch(ssid: ssid, time: await clock.now)
            } else if !(Task.isCancelled && error is CancellationError) {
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
        currentSSID = ssid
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
            nextRecoveryCheck = nil
            association = current
        }
        if retry?.failure.ssid == ssid {
            retry = nil
        }
        publish(current)
    }

    private func publish(_ state: State) {
        let next = Status(
            state: state,
            joinFailure: retry?.failure,
            currentSSID: currentSSID,
            mainHealth: mainHealth,
            lastSwitch: lastSwitch,
            automaticSwitchingPaused: automaticSwitchingPaused
        )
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
