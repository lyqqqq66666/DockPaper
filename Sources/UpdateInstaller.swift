#if DOCKPAPER_SPARKLE
import AppKit
import Network
import Sparkle

/// Sparkle accepts HTTP(S), not file URLs. Only expose already-verified bytes
/// to its downloader on loopback for the lifetime of a confirmed installation.
@MainActor
final class UpdateHandoff {
    private let listener: NWListener
    private let token = UUID().uuidString
    private let feed: Data
    private let archive: Data
    private var clients = [ObjectIdentifier: NWConnection]()
    private var timeout: DispatchWorkItem?

    init(feed: Data, archive: Data) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        self.feed = feed
        self.archive = archive
    }

    var base: String { "http://127.0.0.1:\(listener.port?.rawValue ?? 0)/\(token)" }

    func start(ready: @escaping @MainActor () -> Void, failed: @escaping @MainActor () -> Void) {
        listener.stateUpdateHandler = { state in
            MainActor.assumeIsolated {
                switch state {
                case .ready: ready()
                case .failed: failed()
                default: break
                }
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated {
                guard let self, self.clients.count < 4 else { connection.cancel(); return }
                self.clients[ObjectIdentifier(connection)] = connection
                connection.start(queue: .main)
                self.read(connection, Data())
            }
        }
        let deadline = DispatchWorkItem { failed() }
        timeout = deadline
        DispatchQueue.main.asyncAfter(deadline: .now() + 90, execute: deadline)
        listener.start(queue: .main)
    }

    func stop() {
        timeout?.cancel()
        listener.cancel()
        clients.values.forEach { $0.cancel() }
        clients.removeAll()
    }

    private func read(_ client: NWConnection, _ prefix: Data) {
        client.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, done, error in
            MainActor.assumeIsolated {
                guard let self else { client.cancel(); return }
                let input = prefix + (data ?? Data())
                guard input.count <= 8192, error == nil else { self.close(client); return }
                guard input.range(of: Data("\r\n\r\n".utf8)) != nil else {
                    if done { self.close(client) } else { self.read(client, input) }
                    return
                }
                let request = String(decoding: input, as: UTF8.self)
                let bytes: Data
                let type: String
                if request.hasPrefix("GET /\(self.token)/appcast.xml HTTP/") {
                    bytes = self.feed
                    type = "application/xml"
                } else if request.hasPrefix("GET /\(self.token)/update.dmg HTTP/") {
                    bytes = self.archive
                    type = "application/octet-stream"
                } else {
                    self.close(client)
                    return
                }
                let header = "HTTP/1.1 200 OK\r\nContent-Type: \(type)\r\nContent-Length: \(bytes.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
                client.send(content: Data(header.utf8), completion: .idempotent)
                client.send(content: bytes, completion: .contentProcessed { [weak self] _ in
                    MainActor.assumeIsolated { self?.close(client) }
                })
            }
        }
    }

    private func close(_ client: NWConnection) {
        client.cancel()
        clients.removeValue(forKey: ObjectIdentifier(client))
    }
}

@MainActor
final class UpdateInstaller: NSObject, SPUUserDriver, SPUUpdaterDelegate {
    private var updater: SPUUpdater!
    private var handoff: UpdateHandoff?
    private var target = ""
    private var failure: (() -> Void)?

    override init() {
        super.init()
        updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: self)
    }

    func install(build: Int, feed: Data, archive: Data, onFailure: @escaping () -> Void) {
        guard handoff == nil, !updater.sessionInProgress else { onFailure(); return }
        failure = onFailure
        target = String(build)
        do {
            let bridge = try UpdateHandoff(feed: feed, archive: archive)
            handoff = bridge
            bridge.start(ready: { [weak self] in
                guard let self else { return }
                do {
                    try self.updater.start()
                    self.updater.checkForUpdates()
                } catch { self.abort() }
            }, failed: { [weak self] in self?.abort() })
        } catch { abort() }
    }

    private func abort() {
        handoff?.stop()
        handoff = nil
        target = ""
        let callback = failure
        failure = nil
        callback?()
    }

    func feedURLString(for updater: SPUUpdater) -> String? { handoff.map { $0.base + "/appcast.xml" } }
    func updater(_ updater: SPUUpdater, willDownloadUpdate item: SUAppcastItem, with request: NSMutableURLRequest) {
        request.url = handoff.flatMap { URL(string: $0.base + "/update.dmg") }
    }
    func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState,
                         reply: @escaping (SPUUserUpdateChoice) -> Void) {
        guard appcastItem.versionString == target, appcastItem.signingValidationStatus == .succeeded,
              handoff != nil else { reply(.dismiss); abort(); return }
        reply(.install)
    }
    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        reply(target.isEmpty ? .skip : .install)
    }
    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        reply(.init(automaticUpdateChecks: false, sendSystemProfile: false))
    }
    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {}
    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {}
    func showDownloadInitiated(cancellation: @escaping () -> Void) {}
    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {}
    func showDownloadDidReceiveData(ofLength length: UInt64) {}
    func showDownloadDidStartExtractingUpdate() { handoff?.stop(); handoff = nil }
    func showExtractionReceivedProgress(_ progress: Double) {}
    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) {}
    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) { acknowledgement() }
    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) { abort(); acknowledgement() }
    func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        #if UPDATE_TEST
        print(error as NSError)
        #endif
        abort()
        acknowledgement()
    }
    func dismissUpdateInstallation() { handoff?.stop(); handoff = nil }
}
#endif
