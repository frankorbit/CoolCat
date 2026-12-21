import Foundation
import CryptoKit
import Security

/// Use the immutable version URL and hash from the same GitHub release response.
struct ReleaseUpdate {
    static let endpoint = URL(string: "https://api.github.com/repos/frankorbit/CoolCat/releases/latest")!
    static let releases = "https://github.com/frankorbit/CoolCat/releases"
    let tag: String
    let url: URL
    let bytes: Int
    let sha256: String

    init?(_ data: Data) {
        struct Release: Decodable {
            struct Asset: Decodable {
                let name, browser_download_url, state: String
                let digest: String?
                let size: Int
            }
            let tag_name: String
            let draft, prerelease: Bool
            let assets: [Asset]
        }
        guard let release = try? JSONDecoder().decode(Release.self, from: data),
              !release.draft, !release.prerelease,
              release.tag_name.range(of: #"^v[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}\z"#, options: .regularExpression) != nil else { return nil }
        let version = release.tag_name.dropFirst()
        let name = "CoolCat-\(version)-macOS.zip"
        let matches = release.assets.filter { $0.name == name }
        guard matches.count == 1, let asset = matches.first, asset.state == "uploaded",
              (50_000...536_870_912).contains(asset.size),
              asset.browser_download_url == "\(Self.releases)/download/\(release.tag_name)/\(name)",
              let url = URL(string: asset.browser_download_url), let digest = asset.digest,
              digest.range(of: #"^sha256:[a-f0-9]{64}\z"#, options: .regularExpression) != nil else { return nil }
        self.tag = release.tag_name
        self.url = url
        bytes = asset.size
        sha256 = String(digest.dropFirst(7))
    }

    func verifyArchive(_ file: URL) throws {
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        guard data.count == bytes, SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == sha256
        else { throw Failure.invalidPackage }
    }

    enum Failure: Error { case invalidPackage, replacementFailed }

    func verifyApp(_ app: URL, installed: URL, currentBuild: Int) throws {
        var original, candidate: SecStaticCode?
        var requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(installed as CFURL, [], &original) == errSecSuccess,
              let original, SecCodeCopyDesignatedRequirement(original, [], &requirement) == errSecSuccess,
              let requirement, SecStaticCodeCreateWithPath(app as CFURL, [], &candidate) == errSecSuccess,
              let candidate, SecStaticCodeCheckValidity(candidate, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode), requirement) == errSecSuccess,
              let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              info["CFBundleIdentifier"] as? String == "ai.today.coolcat",
              info["CFBundleExecutable"] as? String == "CoolCat",
              info["CFBundleShortVersionString"] as? String == String(tag.dropFirst()),
              let build = info["CFBundleVersion"] as? String, (Int(build) ?? 0) > currentBuild
        else { throw Failure.invalidPackage }
    }

    static func swap(_ first: URL, _ second: URL) throws {
        guard renamex_np(first.path, second.path, UInt32(RENAME_SWAP)) == 0 else { throw Failure.replacementFailed }
    }
}
