import Foundation
import CryptoKit

enum UpdateIssue: Error {
    case invalid, incompatible, unavailable, storage, withdrawn, installation
    var message: String {
        switch self {
        case .invalid: "无法验证更新，当前版本可继续使用。"
        case .incompatible: "此更新暂不适用于这台 Mac。"
        case .unavailable: "暂时无法检查更新，请稍后重试。"
        case .storage: "无法保存更新，请检查可用空间。"
        case .withdrawn: "此版本已变更，请重新检查更新。"
        case .installation: "未能完成更新，请从「应用程序」打开 DockPaper 后重试。"
        }
    }
}

/// Accept only the project's single, stable, universal release format. Sparkle
/// independently verifies the same signed bytes when installation is requested.
struct UpdatePackage: Sendable, Equatable {
    static let source = "https://github.com/lyqqqq66666/DockPaper/releases/"
    static let feedURL = URL(string: source + "latest/download/appcast.xml")!
    static let feedLimit = 1_048_576
    static let fileLimit = 256 * 1_048_576
    let build: Int
    let version: String
    let notes: String
    let url: URL
    let length: Int
    let signature: Data

    static func parse(_ data: Data, key: Data, identifier: String, system: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) throws -> Self {
        let publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: key)
        guard data.count <= feedLimit,
              let mark = data.range(of: Data("<!-- sparkle-signatures:\n".utf8), options: .backwards)
        else { throw UpdateIssue.invalid }
        let xml = data[..<mark.lowerBound]
        let trailer = String(decoding: data[mark.upperBound...], as: UTF8.self).components(separatedBy: "\n")
        guard trailer.count == 4, trailer[0].hasPrefix("edSignature: "),
              let sig = Data(base64Encoded: String(trailer[0].dropFirst("edSignature: ".count))),
              trailer[1] == "length: \(xml.count)", trailer[2] == "-->", trailer[3].isEmpty,
              publicKey.isValidSignature(sig, for: xml),
              let text = String(data: xml, encoding: .utf8), !text.contains("<!DOCTYPE"),
              let root = try XMLDocument(data: xml, options: .nodeLoadExternalEntitiesNever).rootElement(),
              root.name == "rss", let channel = root.elements(forName: "channel").first,
              root.elements(forName: "channel").count == 1,
              channel.elements(forName: "sparkle:bundleIdentifier").first?.stringValue == identifier,
              channel.elements(forName: "item").count == 1, let item = channel.elements(forName: "item").first
        else { throw UpdateIssue.invalid }
        func value(_ name: String) -> String? {
            let nodes = item.elements(forName: name)
            return nodes.count == 1 ? nodes[0].stringValue : nil
        }
        guard let build = Int(value("sparkle:version") ?? ""), build > 0,
              let version = value("sparkle:shortVersionString"),
              version.wholeMatch(of: /[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}/) != nil,
              item.elements(forName: "sparkle:channel").isEmpty,
              item.elements(forName: "sparkle:deltas").isEmpty,
              item.elements(forName: "enclosure").count == 1, let file = item.elements(forName: "enclosure").first,
              let path = file.attribute(forName: "url")?.stringValue,
              path == source + "download/v\(version)/DockPaper-\(version)-universal.dmg",
              let url = URL(string: path),
              let length = Int(file.attribute(forName: "length")?.stringValue ?? ""), (1...fileLimit).contains(length),
              let signature = Data(base64Encoded: file.attribute(forName: "sparkle:edSignature")?.stringValue ?? ""),
              signature.count == 64 else { throw UpdateIssue.invalid }
        guard let minimum = value("sparkle:minimumSystemVersion"),
              minimum.wholeMatch(of: /[0-9]{1,3}\.[0-9]{1,3}(\.[0-9]{1,3})?/) != nil,
              minimum.compare("\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)", options: .numeric) != .orderedDescending
        else { throw UpdateIssue.incompatible }
        let notes = (value("description") ?? "").split(whereSeparator: \.isNewline)
            .filter { !$0.contains("<") && !$0.contains("://") && !$0.lowercased().contains("github") }
            .prefix(3).map { String($0.prefix(120)) }.joined(separator: "\n")
        return Self(build: build, version: version, notes: notes, url: url, length: length, signature: signature)
    }

    func verify(_ bytes: Data, key: Data) throws {
        guard bytes.count == length,
              try Curve25519.Signing.PublicKey(rawRepresentation: key).isValidSignature(signature, for: bytes)
        else { throw UpdateIssue.invalid }
    }
}

struct UpdatePolicy {
    static let day: TimeInterval = 86_400

    static func due(_ last: Date?, now: Date) -> Bool {
        guard let last else { return true }
        let elapsed = now.timeIntervalSince(last)
        return elapsed >= day || elapsed < -day
    }

    static func hidden(build: Int, defaults: UserDefaults, now: Date) -> Bool {
        defaults.integer(forKey: "dp.update.snoozedBuild") == build &&
        !due(defaults.object(forKey: "dp.update.snoozedAt") as? Date, now: now)
    }

    static func snooze(build: Int, defaults: UserDefaults, now: Date) {
        defaults.set(build, forKey: "dp.update.snoozedBuild")
        defaults.set(now, forKey: "dp.update.snoozedAt")
    }
}

/// Foundation serializes callbacks on this session's private delegate queue.
/// Limit actual bytes even if the server omits or misstates Content-Length.
private final class ReleaseTransfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    let chunks: AsyncThrowingStream<Data, Error>
    private let writer: AsyncThrowingStream<Data, Error>.Continuation
    private var remaining: Int

    init(limit: Int) {
        (chunks, writer) = AsyncThrowingStream<Data, Error>.makeStream()
        remaining = limit
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            writer.finish(throwing: UpdateIssue.unavailable)
            completionHandler(.cancel)
            return
        }
        guard response.expectedContentLength <= remaining else {
            writer.finish(throwing: UpdateIssue.invalid)
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard data.count <= remaining else {
            writer.finish(throwing: UpdateIssue.invalid)
            dataTask.cancel()
            return
        }
        remaining -= data.count
        writer.yield(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        writer.finish(throwing: error)
    }


    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        let hosts = ["github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"]
        guard let url = request.url, url.scheme == "https", hosts.contains(url.host ?? ""),
              url.port == nil, url.user == nil, url.password == nil else { completionHandler(nil); return }
        completionHandler(request)
    }
}

actor UpdateStorage {
    #if UPDATE_TEST
    static let shared = UpdateStorage(directory: Bundle.main.bundleURL.deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("cache"))
    #else
    static let shared = UpdateStorage()
    #endif
    let directory: URL
    #if UPDATE_TEST
    private var fixtureBase: String?
    func useFixtures(_ base: String) { fixtureBase = base }
    #endif
    private var feed: URL { directory.appendingPathComponent("appcast.xml") }
    private var archive: URL { directory.appendingPathComponent("update.dmg") }

    init(directory: URL = URL.cachesDirectory.appendingPathComponent("dev.dockpaper.app/updates")) {
        self.directory = directory
    }

    func clear() {
        try? FileManager.default.removeItem(at: feed)
        try? FileManager.default.removeItem(at: archive)
    }

    func restore(key: Data, identifier: String, current: Int) -> UpdatePackage? {
        do {
            let package = try UpdatePackage.parse(read(feed, limit: UpdatePackage.feedLimit), key: key, identifier: identifier)
            guard package.build > current else { throw UpdateIssue.withdrawn }
            try package.verify(read(archive, limit: package.length), key: key)
            return package
        } catch { clear(); return nil }
    }

    private func read(_ url: URL, limit: Int) throws -> Data {
        let info = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true, let size = info.fileSize,
              size <= limit else { throw UpdateIssue.invalid }
        return try Data(contentsOf: url)
    }

    private func fetch(_ url: URL, limit: Int, automatic: Bool, progress: (@Sendable (Int) -> Void)? = nil) async throws -> Data {
        #if UPDATE_TEST
        guard let fixtureBase, fixtureBase.hasPrefix("http://127.0.0.1:"),
              let url = URL(string: fixtureBase + (url == UpdatePackage.feedURL ? "/appcast.xml" : "/update.dmg"))
        else { throw UpdateIssue.unavailable }
        #endif
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.allowsExpensiveNetworkAccess = !automatic
        config.allowsConstrainedNetworkAccess = !automatic
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = progress == nil ? 45 : 900
        let transfer = ReleaseTransfer(limit: limit)
        let session = URLSession(configuration: config, delegate: transfer, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        session.dataTask(with: url).resume()
        var data = Data()
        data.reserveCapacity(min(limit, 1024 * 1024))
        var last = ContinuousClock.now
        for try await chunk in transfer.chunks {
            try Task.checkCancellation()
            data.append(chunk)
            if let progress, last.duration(to: .now) >= .milliseconds(250) {
                progress(min(99, data.count * 100 / limit))
                last = .now
            }
        }
        try Task.checkCancellation()
        return data
    }

    func check(key: Data, identifier: String, automatic: Bool) async throws -> (UpdatePackage, Data) {
        let data = try await fetch(UpdatePackage.feedURL, limit: UpdatePackage.feedLimit, automatic: automatic)
        do { return (try UpdatePackage.parse(data, key: key, identifier: identifier), data) }
        catch let issue as UpdateIssue { throw issue }
        catch { throw UpdateIssue.invalid }
    }

    private func checkSpace(_ length: Int) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let capacity = try directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let free = capacity.volumeAvailableCapacityForImportantUsage, free > length * 4 else { throw UpdateIssue.storage }
    }

    func download(_ package: UpdatePackage, feedData: Data, key: Data, automatic: Bool,
                  progress: @escaping @Sendable (Int) -> Void) async throws {
        try checkSpace(package.length)
        try Task.checkCancellation()
        let data = try await fetch(package.url, limit: package.length, automatic: automatic, progress: progress)
        progress(100)
        try package.verify(data, key: key)
        try Task.checkCancellation()
        do {
            try data.write(to: archive, options: .atomic)
            try feedData.write(to: feed, options: .atomic)
        } catch { clear(); throw UpdateIssue.storage }
    }

    func validatedArchive(_ package: UpdatePackage, key: Data) throws -> Data {
        try checkSpace(package.length)
        do {
            let data = try read(archive, limit: package.length)
            try package.verify(data, key: key)
            return data
        } catch { clear(); throw UpdateIssue.invalid }
    }
}
