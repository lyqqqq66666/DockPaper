import Foundation
import CryptoKit

@main
enum UpdateChecks {
    static func main() async throws {
        let name = "dev.dockpaper.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        precondition(UpdatePolicy.due(nil, now: start))
        precondition(!UpdatePolicy.due(start, now: start.addingTimeInterval(86399)))
        precondition(UpdatePolicy.due(start, now: start.addingTimeInterval(86400)))
        UpdatePolicy.snooze(build: 17, defaults: defaults, now: start)
        precondition(UpdatePolicy.hidden(build: 17, defaults: defaults, now: start.addingTimeInterval(86399)))
        precondition(!UpdatePolicy.hidden(build: 17, defaults: defaults, now: start.addingTimeInterval(86400)))
        precondition(!UpdatePolicy.hidden(build: 18, defaults: defaults, now: start))
        precondition(!UpdatePolicy.hidden(build: 17, defaults: defaults, now: start.addingTimeInterval(-90000)))

        let signer = Curve25519.Signing.PrivateKey()
        let key = signer.publicKey.rawRepresentation
        let archive = Data("test archive".utf8)
        let signature = try signer.signature(for: archive).base64EncodedString()
        let id = "dev.dockpaper.app"
        let xml = """
        <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel>
        <sparkle:bundleIdentifier>\(id)</sparkle:bundleIdentifier>
        <item><sparkle:version>17</sparkle:version>
        <sparkle:shortVersionString>0.7.0</sparkle:shortVersionString>
        <sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
        <description>新增自由布局</description>
        <enclosure url="\(UpdatePackage.source)download/v0.7.0/DockPaper-0.7.0-universal.dmg" length="\(archive.count)" sparkle:edSignature="\(signature)"/>
        </item></channel></rss>
        """
        func signed(_ text: String) throws -> Data {
            let data = Data(text.utf8)
            let signature = try signer.signature(for: data).base64EncodedString()
            return data + Data("<!-- sparkle-signatures:\nedSignature: \(signature)\nlength: \(data.count)\n-->\n".utf8)
        }
        let good = try signed(xml)
        let item = try UpdatePackage.parse(good, key: key, identifier: id)
        precondition(item.build == 17 && item.notes == "新增自由布局")
        try item.verify(archive, key: key)
        precondition((try? item.verify(Data(repeating: 1, count: archive.count), key: key)) == nil)
        var corrupt = good
        corrupt[6] ^= 1
        precondition((try? UpdatePackage.parse(corrupt, key: key, identifier: id)) == nil)
        precondition((try? UpdatePackage.parse(good, key: key, identifier: "other")) == nil)
        for (from, to) in [("26.0", "98.0"), ("26.0", ""), ("universal", "arm64"),
                           ("github.com", "example.com"), ("0.7.0", "0.7.0-beta"),
                           ("</item>", "<sparkle:channel>beta</sparkle:channel></item>"),
                           ("</channel>", "<item/></channel>"), ("length=\"12\"", "length=\"9999999999\"")] {
            let invalid = try signed(xml.replacingOccurrences(of: from, with: to))
            precondition((try? UpdatePackage.parse(invalid, key: key, identifier: id)) == nil, "Accepted \(to)")
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = UpdateStorage(directory: dir)
        try good.write(to: dir.appendingPathComponent("appcast.xml"))
        try archive.write(to: dir.appendingPathComponent("update.dmg"))
        let cached = await store.restore(key: key, identifier: id, current: 16)
        precondition(cached == item)
        let old = await store.restore(key: key, identifier: id, current: 17)
        precondition(old == nil && !FileManager.default.fileExists(atPath: dir.appendingPathComponent("update.dmg").path))
        print("Update signatures, compatibility, cache and 24-hour reminder checks passed")
    }
}
