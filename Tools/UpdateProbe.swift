import AppKit

/// Disposable application using the production state machine and installer.
@main @MainActor
final class UpdateProbe: NSObject, NSApplicationDelegate {
    private var updates: UpdateCoordinator!
    private var fixture: UpdateHandoff?
    static func main() {
        let probe = UpdateProbe()
        NSApplication.shared.delegate = probe
        withExtendedLifetime(probe) { NSApp.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let root = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
        let defaults = UserDefaults.standard
        let storage = UpdateStorage.shared
        updates = AppConfig.shared.updates
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { exit(3) }
        if Bundle.main.infoDictionary?["CFBundleVersion"] as? String == "2" {
            updates.start()
            precondition(updates.notice == "更新已完成")
            precondition(defaults.string(forKey: "probe.preference") == "preserved")
            Task {
                while updates.phase.busy { try? await Task.sleep(for: .milliseconds(20)) }
                await UpdateScreens.capture("06-complete", panel: false)
                try! Data().write(to: root.appendingPathComponent("relaunched"))
                NSApp.terminate(nil)
            }
            return
        }
        let feed = try! Data(contentsOf: root.appendingPathComponent("appcast.xml"))
        let archive = try? Data(contentsOf: root.appendingPathComponent("DockPaper-2.0.0-universal.dmg"))
        let service = try! UpdateHandoff(feed: feed, archive: archive ?? Data())
        fixture = service
        service.start(ready: { [self] in
            Task {
                await storage.useFixtures(service.base)
                await runTest(defaults: defaults)
            }
        }, failed: { exit(9) })
    }

    private func runTest(defaults: UserDefaults) async {
        updates.start()
        precondition(updates.configured)
        while updates.phase.busy { try? await Task.sleep(for: .milliseconds(20)) }
        if CommandLine.arguments.contains("--later") {
            precondition(updates.phase == .idle && !updates.automatic)
            updates.panelOpened()
            precondition(updates.onboarding)
            await UpdateScreens.capture("01-intro")
            // Exercise the actual environment callbacks without changing system power settings.
            AppConfig.shared.updateEnvironment { $0.isScreenSleeping = true }
            updates.setAutomatic(true)
            updates.panelClosed()
            AppConfig.shared.updateEnvironment { $0.isScreenSleeping = false; $0.thermalState = .serious }
            precondition(updates.phase == .idle && defaults.object(forKey: "dp.update.lastAttempt") == nil)
            AppConfig.shared.updateEnvironment { $0.thermalState = .nominal }
            while updates.phase.busy { try? await Task.sleep(for: .milliseconds(20)) }
            guard updates.phase == .ready else { print(updates.phase); exit(4) }
            let attempt = defaults.object(forKey: "dp.update.lastAttempt") as? Date
            AppConfig.shared.updateEnvironment { $0.isSessionInactive = true }
            AppConfig.shared.updateEnvironment { $0.isSessionInactive = false }
            precondition(attempt != nil && updates.phase == .ready &&
                         defaults.object(forKey: "dp.update.lastAttempt") as? Date == attempt)
            print("Power deferral, resume and duplicate check suppression passed")
            if FileManager.default.fileExists(atPath: UpdateScreens.directory.path) {
                updates.preview(.downloading(68))
                await UpdateScreens.capture("02-downloading")
                updates.preview(.verifying)
                await UpdateScreens.capture("03-verifying", settings: false)
                updates.preview(.ready)
            }
            await UpdateScreens.capture("04-ready")
            updates.remindLater()
            precondition(updates.hidden)
            await UpdateScreens.capture("05-later")
            defaults.set("preserved", forKey: "probe.preference")
            NSApp.terminate(nil)
            return
        }
        precondition(updates.phase == .ready && updates.hidden)
        updates.restart()
    }

    func applicationWillTerminate(_ notification: Notification) { fixture?.stop(); updates.stop() }
}
