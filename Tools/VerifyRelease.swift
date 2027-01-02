import Foundation

@main
enum VerifyRelease {
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 6, let key = Data(base64Encoded: args[3]) else { throw UpdateIssue.invalid }
        let feed = try Data(contentsOf: URL(fileURLWithPath: args[1]))
        let package = try UpdatePackage.parse(feed, key: key, identifier: args[4])
        guard package.build == Int(args[5]) else { throw UpdateIssue.invalid }
        try package.verify(Data(contentsOf: URL(fileURLWithPath: args[2]), options: .mappedIfSafe), key: key)
    }
}
