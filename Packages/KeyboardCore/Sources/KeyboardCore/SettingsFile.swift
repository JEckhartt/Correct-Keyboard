import Foundation

/// The one file app and keyboard use to exchange settings.
///
/// It lives in the App Group container, which sideloading tools may give to *every*
/// app they sign. So this app only ever touches its own folder there
/// (`nl.correct.keyboard/`) and never reads, writes or deletes anything else in the group.
public struct SettingsFile {
    public static let folderName = "nl.correct.keyboard"
    public static let fileName = "settings.plist"

    public let url: URL

    /// `container` is the App Group container (from `FileManager.containerURL(forSecurityApplicationGroupIdentifier:)`).
    public init(container: URL) {
        url = container
            .appendingPathComponent(SettingsFile.folderName, isDirectory: true)
            .appendingPathComponent(SettingsFile.fileName)
    }

    public init(url: URL) {
        self.url = url
    }

    public func load() -> [String: Any]? {
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return plist
    }

    public func save(_ contents: [String: Any]) {
        do {
            // Creates only our own folder; nothing else in the container is touched.
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try PropertyListSerialization.data(fromPropertyList: contents, format: .binary, options: 0)
            try data.write(to: url, options: .atomic)
        } catch {
            // No shared container (no Full Access, or not entitled): settings stay local.
        }
    }
}

/// Finds the App Group this install is really signed with. Re-signing tools replace
/// the group from project.yml, so it is read from the embedded provisioning profile.
public enum AppGroup {
    public static let projectDefault = "group.nl.correct.keyboard"

    public static func identifier(bundle: Bundle = .main) -> String {
        if let fromProfile = groups(inProfileOf: bundle).first { return fromProfile }
        if let alt = bundle.object(forInfoDictionaryKey: "ALTAppGroups") as? [String], let first = alt.first { return first }
        return projectDefault
    }

    /// Groups listed in `embedded.mobileprovision` of the bundle, or of the containing
    /// app when the bundle is an extension (….app/PlugIns/X.appex).
    static func groups(inProfileOf bundle: Bundle) -> [String] {
        let here = bundle.bundleURL.appendingPathComponent("embedded.mobileprovision")
        let app = bundle.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("embedded.mobileprovision")
        for url in [here, app] {
            if let data = try? Data(contentsOf: url) {
                let found = groups(inProfile: data)
                if !found.isEmpty { return found }
            }
        }
        return []
    }

    /// The profile is a signed CMS blob with an XML plist inside: cut the plist out.
    public static func groups(inProfile data: Data) -> [String] {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: data[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String]
        else { return [] }
        return groups
    }
}
