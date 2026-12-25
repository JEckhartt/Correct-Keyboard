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

/// Finds the App Group(s) this install is really signed with. Re-signing tools replace
/// the group from project.yml, so we look at what the signature and profile actually say.
public enum AppGroup {
    public static let projectDefault = "group.nl.correct.keyboard"

    /// Every group this install might have, most trustworthy first: the entitlements in our own
    /// code signature, the embedded provisioning profile, AltStore's ALTAppGroups, the project default.
    public static func candidates(bundle: Bundle = .main) -> [String] {
        var list = groups(inExecutableOf: bundle) + groups(inProfileOf: bundle)
        if let alt = bundle.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] { list += alt }
        list.append(projectDefault)
        var seen = Set<String>()
        return list.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    public static func identifier(bundle: Bundle = .main) -> String {
        candidates(bundle: bundle).first ?? projectDefault
    }

    /// The groups in our own executable's code signature: exactly what the system grants us.
    static func groups(inExecutableOf bundle: Bundle) -> [String] {
        guard let url = bundle.executableURL,
              let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return [] }
        return groups(inExecutable: data)
    }

    /// The code signature holds the entitlements as an XML plist with the groups at the top level.
    public static func groups(inExecutable data: Data) -> [String] {
        let key = "com.apple.security.application-groups"
        var from = data.startIndex
        while let start = data.range(of: Data("<?xml".utf8), in: from..<data.endIndex),
              let end = data.range(of: Data("</plist>".utf8), in: start.upperBound..<data.endIndex) {
            if let plist = try? PropertyListSerialization.propertyList(from: data.subdata(in: start.lowerBound..<end.upperBound), format: nil) as? [String: Any],
               let groups = plist[key] as? [String] {
                return groups
            }
            // Not it (our own string literals also contain "<?xml"): try the next one.
            from = start.upperBound
        }
        return []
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
              let plist = try? PropertyListSerialization.propertyList(from: data.subdata(in: start.lowerBound..<end.upperBound), format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String]
        else { return [] }
        return groups
    }
}

/// Where app and keyboard meet: our settings file in every App Group container we can reach.
/// Writing to all of them means it still works when the app and the keyboard were signed with
/// different group lists. Only our own `nl.correct.keyboard/` folder is touched in each.
public struct SharedSettings {
    public struct Place {
        public let group: String
        public let file: SettingsFile
    }

    /// Groups this install might have (see `AppGroup.candidates`).
    public let candidates: [String]
    /// The candidates the system gave us a container for.
    public let places: [Place]

    public var files: [SettingsFile] { places.map(\.file) }

    public init(candidates: [String], containerURL: (String) -> URL?) {
        self.candidates = candidates
        places = candidates.compactMap { group in
            containerURL(group).map { Place(group: group, file: SettingsFile(container: $0)) }
        }
    }

    /// The real thing: our own bundle's groups and `FileManager`.
    public static func current(bundle: Bundle = .main) -> SharedSettings {
        SharedSettings(candidates: AppGroup.candidates(bundle: bundle)) { group in
            #if canImport(Darwin)
            return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
            #else
            return nil
            #endif
        }
    }

    /// Groups whose settings file exists and can be read, after a sync.
    public var readableGroups: [String] {
        places.filter { $0.file.load() != nil }.map(\.group)
    }
}

/// What the app may conclude from the keyboard's last sign of life.
public enum KeyboardContact: Equatable {
    case never, recent
    /// Long ago: it may have lost Full Access or its App Group since.
    case stale

    static let staleAfter: Double = 24 * 60 * 60

    public init(seenAt: Double?, now: Double = Date().timeIntervalSince1970) {
        guard let seenAt, seenAt > 0 else { self = .never; return }
        self = now - seenAt > KeyboardContact.staleAfter ? .stale : .recent
    }
}
