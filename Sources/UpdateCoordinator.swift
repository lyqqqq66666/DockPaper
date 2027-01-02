import AppKit
import Combine
import UserNotifications

@MainActor
final class UpdateCoordinator: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    enum Phase: Equatable {
        case idle, restoring, checking, available, downloading(Int), verifying, ready, preparing, installing, current, failed(String)
        var busy: Bool {
            switch self {
            case .restoring, .checking, .downloading, .verifying, .preparing, .installing: true
            default: false
            }
        }
    }

    private let defaults: UserDefaults
    private let storage: UpdateStorage
    private let identifier: String
    private let key: Data?
    private let current: Int
    private let notificationID = "dev.dockpaper.update.ready"
    private var started = false
    private var suspended = false
    private var panelVisible = false
    private var automaticTask = false
    private var resumeAutomatic = false
    private var operation: Task<Void, Never>?
    private var generation = 0
    #if DOCKPAPER_SPARKLE
    private lazy var installer = UpdateInstaller()
    #endif

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var package: UpdatePackage?
    @Published private(set) var automatic: Bool
    @Published private(set) var wantsNotifications: Bool
    @Published private(set) var permission: UNAuthorizationStatus = .notDetermined
    @Published private(set) var onboarding = false
    @Published private(set) var hidden = false
    @Published private(set) var lastSuccess: Date?
    @Published private(set) var notice: String?

    init(defaults: UserDefaults = .standard, storage: UpdateStorage = .shared, bundle: Bundle = .main) {
        self.defaults = defaults
        self.storage = storage
        identifier = bundle.bundleIdentifier ?? ""
        current = Int(bundle.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
        #if DOCKPAPER_SPARKLE
        key = Data(base64Encoded: bundle.infoDictionary?["SUPublicEDKey"] as? String ?? "")
        #else
        key = nil
        #endif
        automatic = defaults.bool(forKey: "dp.update.auto")
        wantsNotifications = defaults.bool(forKey: "dp.update.notifications")
        lastSuccess = defaults.object(forKey: "dp.update.lastSuccess") as? Date
        super.init()
    }

    var configured: Bool { key?.count == 32 && current > 0 && !identifier.isEmpty }

    func start() {
        guard !started, configured, let key else { return }
        started = true
        environmentChanged(AppConfig.shared.env)
        if wantsNotifications {
            UNUserNotificationCenter.current().delegate = self
            removeNotification()
        }
        let target = defaults.integer(forKey: "dp.update.installTarget")
        if target > 0 {
            defaults.removeObject(forKey: "dp.update.installTarget")
            if target == current {
                notice = "更新已完成"
                defaults.removeObject(forKey: "dp.update.failedBuild")
            } else if current < target {
                markFailed(target)
            }
        }
        phase = .restoring
        operation = Task {
            let cached = await storage.restore(key: key, identifier: identifier, current: current)
            guard !Task.isCancelled else { return }
            operation = nil
            if let cached { showReady(cached, notify: false) } else { phase = .idle }
            checkIfDue()
        }
    }

    func stop() {
        started = false
        operation?.cancel()
    }

    func environmentChanged(_ env: EnvironmentSnapshot) {
        let wasSuspended = suspended
        suspended = env.updatesSuspended
        guard started, automatic, wasSuspended != suspended else { return }
        if suspended {
            if automaticTask { resumeAutomatic = true; cancel() }
        } else { checkIfDue() }
    }

    func panelOpened() {
        panelVisible = true
        guard configured else { return }
        if !defaults.bool(forKey: "dp.update.introduced") && !automatic {
            onboarding = true
            defaults.set(true, forKey: "dp.update.introduced")
        }
        if let package { hidden = UpdatePolicy.hidden(build: package.build, defaults: defaults, now: Date()) }
        checkIfDue()
    }

    func panelClosed() {
        panelVisible = false
        onboarding = false
    }

    func setAutomatic(_ enabled: Bool) {
        guard configured else { return }
        onboarding = false
        defaults.set(true, forKey: "dp.update.introduced")
        automatic = enabled
        defaults.set(enabled, forKey: "dp.update.auto")
        if enabled { checkIfDue() }
        else {
            resumeAutomatic = false
            if automaticTask { cancel() }
            removeNotification()
        }
    }

    func remindLater() {
        guard phase == .ready, let package else { return }
        UpdatePolicy.snooze(build: package.build, defaults: defaults, now: Date())
        hidden = true
        removeNotification()
    }

    private func checkIfDue() {
        guard started, automatic, !suspended, operation == nil, !phase.busy else { return }
        let last = defaults.object(forKey: "dp.update.lastAttempt") as? Date
        guard resumeAutomatic || UpdatePolicy.due(last, now: Date()) else { return }
        resumeAutomatic = false
        defaults.set(Date(), forKey: "dp.update.lastAttempt")
        run(.background)
    }

    func check() { run(.manual) }
    func download() { run(.download) }

    func cancel() {
        guard phase.busy, phase != .installing, phase != .restoring else { return }
        generation += 1
        operation?.cancel()
        operation = nil
        automaticTask = false
        phase = package == nil ? .idle : (cachedBuild == package?.build ? .ready : .available)
    }

    func discard() {
        guard !phase.busy, operation == nil else { return }
        notice = nil
        package = nil
        cachedBuild = nil
        phase = .idle
        removeNotification()
        operation = Task { await storage.clear(); operation = nil }
    }

    func restart() {
        guard phase == .ready, operation == nil else { return }
        if ScreenSaverManager.shared.canRollbackInstall {
            let alert = NSAlert()
            alert.messageText = "重启后将无法撤回本次屏保安装"
            alert.informativeText = "已安装的屏保会保留。若要撤回，请先前往「锁屏与屏保」。"
            alert.addButton(withTitle: "稍后")
            alert.addButton(withTitle: "重启并更新")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        run(.install)
    }

    func showDetails() {
        PaperModel.shared.dismissQuickPanel?()
        StudioWindowController.shared.show(section: .general)
    }

    #if PANEL_TEST
    func preview(_ value: Phase, intro: Bool = false) {
        phase = value
        onboarding = intro
    }
    #endif

    private enum Action { case background, manual, download, install }
    private var cachedBuild: Int?

    private func run(_ action: Action) {
        guard started, configured, let key, operation == nil, !phase.busy else { return }
        let previous = package
        notice = nil
        generation += 1
        let token = generation
        automaticTask = action == .background
        phase = action == .install ? .preparing : .checking
        operation = Task {
            defer {
                if token == generation { operation = nil; automaticTask = false }
            }
            do {
                let (item, feed) = try await storage.check(key: key, identifier: identifier, automatic: action == .background)
                try Task.checkCancellation()
                lastSuccess = Date()
                defaults.set(lastSuccess, forKey: "dp.update.lastSuccess")
                if item.build <= current {
                    await storage.clear()
                    try Task.checkCancellation()
                    package = nil
                    cachedBuild = nil
                    removeNotification()
                    phase = .current
                    return
                }
                let same = item.build == previous?.build && item.signature == previous?.signature
                if !same {
                    cachedBuild = nil
                    removeNotification()
                    await storage.clear()
                    try Task.checkCancellation()
                }
                package = item
                if action == .install || action == .download {
                    guard same else { phase = .available; notice = UpdateIssue.withdrawn.message; return }
                }
                if cachedBuild == item.build {
                    let bytes = try await storage.validatedArchive(item, key: key)
                    try Task.checkCancellation()
                    if action == .install {
                        submit(item, feed: feed, bytes: bytes)
                    } else { showReady(item, notify: false) }
                    return
                }
                guard action == .download || ((action == .background || (action == .manual && automatic)) &&
                        defaults.integer(forKey: "dp.update.failedBuild") != item.build) else {
                    phase = .available
                    return
                }
                phase = .downloading(0)
                try await storage.download(item, feedData: feed, key: key, automatic: action == .background) { [weak self = self] amount in
                    Task { @MainActor in
                        guard let self, token == self.generation, case .downloading = self.phase else { return }
                        let next: Phase = amount == 100 ? .verifying : .downloading(amount)
                        if self.phase != next { self.phase = next }
                    }
                }
                try Task.checkCancellation()
                showReady(item, notify: action == .background)
            } catch {
                guard !Task.isCancelled, generation == token else { return }
                let issue = error as? UpdateIssue ?? .unavailable
                if issue == .invalid || issue == .incompatible {
                    cachedBuild = nil
                    package = nil
                    removeNotification()
                    await storage.clear()
                    guard !Task.isCancelled else { return }
                }
                if let previous, previous.build == cachedBuild, previous.build == package?.build {
                    phase = .ready
                    notice = issue.message
                } else {
                    phase = .failed(issue.message)
                }
            }
        }
    }

    private func submit(_ item: UpdatePackage, feed: Data, bytes: Data) {
        #if DOCKPAPER_SPARKLE
        let url = Bundle.main.bundleURL
        guard (try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == false,
              !url.path.contains("/AppTranslocation/") else {
            phase = .ready; notice = UpdateIssue.installation.message; return
        }
        phase = .installing
        removeNotification()
        defaults.set(item.build, forKey: "dp.update.installTarget")
        AppConfig.shared.flushDefaultsNow()
        installer.install(build: item.build, feed: feed, archive: bytes) { [weak self] in
            self?.defaults.removeObject(forKey: "dp.update.installTarget")
            self?.markFailed(item.build)
            self?.phase = .ready
        }
        #else
        phase = .failed(UpdateIssue.installation.message)
        #endif
    }

    private func markFailed(_ build: Int) {
        defaults.set(build, forKey: "dp.update.failedBuild")
        notice = "上次更新未完成，当前版本仍可使用。请确认应用已移到「应用程序」后重试。"
    }

    private func showReady(_ item: UpdatePackage, notify: Bool) {
        package = item
        cachedBuild = item.build
        hidden = UpdatePolicy.hidden(build: item.build, defaults: defaults, now: Date())
        phase = .ready
        if notify && !hidden { notifyIfNeeded(item) }
    }

    private func removeNotification(afterDelivery: Bool = false) {
        guard wantsNotifications || afterDelivery else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [notificationID])
        center.removeDeliveredNotifications(withIdentifiers: [notificationID])
    }

    func refreshPermission() {
        guard configured, wantsNotifications else { return }
        Task { permission = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus }
    }

    func setNotifications(_ enabled: Bool) {
        guard configured, enabled != wantsNotifications else { return }
        if !enabled { removeNotification() }
        wantsNotifications = enabled
        defaults.set(enabled, forKey: "dp.update.notifications")
        guard enabled else { return }
        UNUserNotificationCenter.current().delegate = self
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
            refreshPermission()
        }
    }

    private func notifyIfNeeded(_ item: UpdatePackage) {
        guard wantsNotifications, !panelVisible, defaults.integer(forKey: "dp.update.notified") != item.build else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            permission = await center.notificationSettings().authorizationStatus
            guard permission == .authorized, automatic, wantsNotifications, !panelVisible, !hidden,
                  package?.build == item.build, phase == .ready else { return }
            let content = UNMutableNotificationContent()
            content.title = "新版本已准备就绪"
            content.body = "重启 DockPaper 即可完成更新。"
            do {
                try await center.add(UNNotificationRequest(identifier: notificationID, content: content, trigger: nil))
                defaults.set(item.build, forKey: "dp.update.notified")
                if !automatic || !wantsNotifications || hidden || package?.build != item.build {
                    removeNotification(afterDelivery: true)
                }
            } catch { notice = "未能发送通知，可在这里完成更新。" }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier { await showDetails() }
    }
}
