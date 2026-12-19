import BackgroundTasks
import Flutter
import Network
import UIKit

/// Coordinates iOS background refresh/processing tasks with the Flutter
/// `com.example.app/background_sync` channel and the local outbox flush.
final class BackgroundSyncManager: NSObject {
    static let shared = BackgroundSyncManager()

    static let refreshTaskIdentifier = "com.example.app.sync.refresh"
    static let processingTaskIdentifier = "com.example.app.sync.processing"
    static let channelName = "com.example.app/background_sync"
    static let minimumEarliestInterval: TimeInterval = 15 * 60
    static let normalBatchSize = 25
    static let constrainedBatchSize = 5

    private let networkMonitor = NWPathMonitor()
    private let networkQueue = DispatchQueue(label: "com.example.app.background_sync.network")
    private let stateLock = NSLock()
    private var channel: FlutterMethodChannel?
    private var isOnline = true
    private var isConstrained = false
    private var interfaceType = "unknown"

    private override init() {
        super.init()
        networkMonitor.pathUpdateHandler = { [weak self] path in
            self?.updateNetworkState(from: path)
        }
        networkMonitor.start(queue: networkQueue)
    }

    // MARK: - Registration and channel wiring

    /// Registers both BGTaskScheduler handlers. Must run before launch completes.
    func registerTasks() {
        let scheduler = BGTaskScheduler.shared
        _ = scheduler.register(
            forTaskWithIdentifier: Self.refreshTaskIdentifier,
            using: nil
        ) { [weak self] task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            self?.handleRefreshTask(refreshTask)
        }
        _ = scheduler.register(
            forTaskWithIdentifier: Self.processingTaskIdentifier,
            using: nil
        ) { [weak self] task in
            guard let processingTask = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            self?.handleProcessingTask(processingTask)
        }
    }

    /// Binds the Flutter method channel.
    func attach(messenger: FlutterBinaryMessenger) {
        let methodChannel = FlutterMethodChannel(
            name: Self.channelName,
            binaryMessenger: messenger
        )
        methodChannel.setMethodCallHandler { [weak self] call, result in
            self?.handleMethodCall(call, result: result)
        }
        stateLock.lock()
        channel = methodChannel
        stateLock.unlock()
    }

    private func currentChannel() -> FlutterMethodChannel? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return channel
    }

    private func handleMethodCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "scheduleSync":
            let earliest = Self.earliestInterval(from: call.arguments)
            result(scheduleRefresh(earliest: earliest))
        case "scheduleHeavyFlush":
            let earliest = Self.earliestInterval(from: call.arguments)
            result(scheduleProcessing(earliest: earliest))
        case "networkState":
            result(networkSnapshot())
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - App lifecycle hooks

    func onDidEnterBackground() {
        scheduleRefresh()
    }

    func onWillEnterForeground() {
        let scheduler = BGTaskScheduler.shared
        scheduler.cancel(taskRequestWithIdentifier: Self.refreshTaskIdentifier)
        scheduler.cancel(taskRequestWithIdentifier: Self.processingTaskIdentifier)
    }

    // MARK: - Scheduling

    @discardableResult
    func scheduleRefresh(earliest: TimeInterval = minimumEarliestInterval) -> Bool {
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskIdentifier)
        request.earliestBeginDate = Date(
            timeIntervalSinceNow: max(Self.minimumEarliestInterval, earliest)
        )
        return submit(request)
    }

    @discardableResult
    func scheduleProcessing(earliest: TimeInterval = minimumEarliestInterval) -> Bool {
        let request = BGProcessingTaskRequest(identifier: Self.processingTaskIdentifier)
        request.requiresNetworkConnectivity = true
        request.requiresExternalPower = false
        request.earliestBeginDate = Date(
            timeIntervalSinceNow: max(Self.minimumEarliestInterval, earliest)
        )
        return submit(request)
    }

    private func submit(_ request: BGTaskRequest) -> Bool {
        let scheduler = BGTaskScheduler.shared
        // Replace any pending request so the earliest hint is respected and
        // the OS scheduler stays in charge of actual launch timing.
        scheduler.cancel(taskRequestWithIdentifier: request.identifier)
        do {
            try scheduler.submit(request)
            return true
        } catch {
            NSLog(
                "[BackgroundSync] Failed to schedule \(request.identifier): \(error.localizedDescription)"
            )
            return false
        }
    }

    // MARK: - Task execution

    private func handleRefreshTask(_ task: BGAppRefreshTask) {
        // Keep the refresh chain alive for the next background window.
        scheduleRefresh()
        let constrained = isNetworkConstrained()
        runFlush(
            task: task,
            constrained: constrained,
            batchSize: constrained ? Self.constrainedBatchSize : Self.normalBatchSize
        )
    }

    private func handleProcessingTask(_ task: BGProcessingTask) {
        let constrained = isNetworkConstrained()
        runFlush(
            task: task,
            constrained: constrained,
            batchSize: constrained ? Self.constrainedBatchSize : Self.normalBatchSize
        )
    }

    /// Runs one outbox flush through Dart, completing the OS task once. The
    /// expiration handler immediately cancels the in-flight Rust flush.
    private func runFlush(task: BGTask, constrained: Bool, batchSize: Int) {
        let completionLock = NSLock()
        var didComplete = false
        let finish: (Bool) -> Void = { success in
            completionLock.lock()
            if didComplete {
                completionLock.unlock()
                return
            }
            didComplete = true
            completionLock.unlock()
            task.setTaskCompleted(success: success)
        }

        task.expirationHandler = { [weak self] in
            self?.sendCancelFlush()
            finish(false)
        }

        DispatchQueue.main.async { [weak self] in
            guard let self = self, let channel = self.currentChannel() else {
                finish(false)
                return
            }
            let arguments: [String: Any] = [
                "constrained": constrained,
                "batchSize": batchSize
            ]
            channel.invokeMethod("flushOfflineQueue", arguments: arguments) { result in
                if result is FlutterError {
                    finish(false)
                } else {
                    finish(true)
                }
            }
        }
    }

    private func sendCancelFlush() {
        DispatchQueue.main.async { [weak self] in
            self?.currentChannel()?.invokeMethod("cancel_flush", arguments: nil)
        }
    }

    // MARK: - Connectivity

    private func updateNetworkState(from path: NWPath) {
        let online = path.status == .satisfied
        let constrained = online && path.isConstrained
        let interface = Self.interfaceName(for: path)
        stateLock.lock()
        isOnline = online
        isConstrained = constrained
        interfaceType = interface
        stateLock.unlock()
    }

    private static func interfaceName(for path: NWPath) -> String {
        if path.usesInterfaceType(.wifi) { return "wifi" }
        if path.usesInterfaceType(.cellular) { return "cellular" }
        if path.usesInterfaceType(.wiredEthernet) { return "ethernet" }
        if path.usesInterfaceType(.other) { return "other" }
        return "none"
    }

    /// Constrained or offline links use the small batch size.
    private func isNetworkConstrained() -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return isConstrained || !isOnline
    }

    private func networkSnapshot() -> [String: Any] {
        stateLock.lock()
        let online = isOnline
        let constrained = isConstrained || !isOnline
        let interface = interfaceType
        stateLock.unlock()
        return [
            "online": online,
            "constrained": constrained,
            "interface": interface,
            "batchSize": constrained ? Self.constrainedBatchSize : Self.normalBatchSize
        ]
    }

    private static func earliestInterval(from arguments: Any?) -> TimeInterval {
        guard
            let args = arguments as? [String: Any],
            let seconds = args["earliestSeconds"] as? NSNumber
        else {
            return minimumEarliestInterval
        }
        return max(minimumEarliestInterval, seconds.doubleValue)
    }
}
