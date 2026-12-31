import Foundation
import Darwin

public enum DockError: LocalizedError, Equatable {
    case invalid(String)
    case dependency(String)
    case command(String)
    public var errorDescription: String? {
        switch self { case .invalid(let s), .dependency(let s), .command(let s): return s }
    }
}

public enum Spacer: String, Codable, CaseIterable, Sendable {
    case regular = "spacer", small = "small-spacer", flexible = "flex-spacer"
    public var title: String {
        switch self { case .regular: return "Spacer"; case .small: return "Small spacer"; case .flexible: return "Flexible spacer" }
    }
}

public struct Profile: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var apps: [String]
    public init(id: UUID = UUID(), name: String, apps: [String] = []) {
        self.id = id; self.name = name; self.apps = apps
    }
}

public struct ProfileState: Codable, Equatable, Sendable {
    public var profiles: [Profile]
    public var active: UUID?
    public var spaceBindings: [String: UUID]
    public var autoSwitch: Bool
    public var legacyBindingsImported: Bool? = nil
    // nil follows the focused Space; otherwise track the chosen display's current Space.
    public var followDisplayID: String? = nil
    public init(profiles: [Profile], active: UUID? = nil, spaceBindings: [String: UUID] = [:], autoSwitch: Bool = false) {
        self.profiles = profiles; self.active = active; self.spaceBindings = spaceBindings; self.autoSwitch = autoSwitch
    }
    public static var defaults: Self {
        .init(profiles: [
            .init(name: "School", apps: ["/System/Applications/Notes.app", "/System/Applications/Calendar.app", "/System/Applications/Reminders.app"]),
            .init(name: "Work", apps: ["/System/Applications/Mail.app", "/System/Applications/Messages.app", "/System/Applications/FaceTime.app"]),
            .init(name: "Personal", apps: ["/System/Applications/Music.app", "/System/Applications/Photos.app", "/System/Applications/Maps.app"])
        ])
    }
    // Import existing numeric bindings once, without evaluating or changing Lua.
    public mutating func importLegacyBindings(_ source: String) {
        guard legacyBindingsImported != true else { return }
        defer { legacyBindingsImported = true }
        guard let table = source.range(of: #"spaceToProfile\s*=\s*\{[^}]*\}"#, options: .regularExpression) else { return }
        let contents = String(source[table])
        let pattern = #"\[(\d+)\]\s*=\s*["']([^"']+)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
        for match in regex.matches(in: contents, range: NSRange(contents.startIndex..., in: contents)) {
            guard let key = Range(match.range(at: 1), in: contents),
                  let name = Range(match.range(at: 2), in: contents),
                  let profile = profiles.first(where: { $0.name == contents[name] }),
                  spaceBindings[String(contents[key])] == nil else { continue }
            spaceBindings[String(contents[key])] = profile.id
        }
    }
    public mutating func addProfile(name: String) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw DockError.invalid("Enter a profile name.") }
        guard !profiles.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) else { throw DockError.invalid("That profile name already exists.") }
        profiles.append(.init(name: trimmed))
    }
    public mutating func removeProfile(_ id: UUID) {
        profiles.removeAll { $0.id == id }
        spaceBindings = spaceBindings.filter { $0.value != id }
        if active == id { active = nil }
    }
    public mutating func addApp(_ path: String, to id: UUID) throws {
        guard let i = profiles.firstIndex(where: { $0.id == id }) else { throw DockError.invalid("Profile no longer exists.") }
        let normalized = DockItems.normalize(path)
        _ = try DockItems.validate(profiles[i].apps + [normalized], validateExisting: false)
        _ = try DockItems.validate([normalized])
        profiles[i].apps.append(normalized)
    }
}

// Runtime observation state only. A missing Space never changes the persisted preference.
public struct AutoSwitchObservation: Sendable {
    private var lastSpace: String?
    public init() {}
    public mutating func reset() { lastSpace = nil }
    public mutating func shouldApply(enabled: Bool, space: String?) -> Bool {
        guard enabled, let space else { reset(); return false }
        guard space != lastSpace else { return false }
        lastSpace = space
        return true
    }
}

public enum DockItems {
    public static func normalize(_ path: String) -> String {
        if Spacer(rawValue: path) != nil { return path }
        if let url = URL(string: path), url.isFileURL { return url.standardizedFileURL.path }
        return URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL.path
    }
    public static func displayName(_ entry: String) -> String {
        if let s = Spacer(rawValue: entry) { return s.title }
        return URL(fileURLWithPath: entry).deletingPathExtension().lastPathComponent
    }
    public static func parseTiles(_ dictionary: [String: Any]) throws -> [String] {
        guard let tiles = dictionary["persistent-apps"] as? [[String: Any]] else { throw DockError.invalid("Dock preferences have no apps section.") }
        return try tiles.map { tile in
            guard let type = tile["tile-type"] as? String else { throw DockError.invalid("Unsupported Dock tile.") }
            if let spacer = Spacer(rawValue: type.replacingOccurrences(of: "-tile", with: "")) { return spacer.rawValue }
            if type == "file-tile", let data = tile["tile-data"] as? [String: Any], let file = data["file-data"] as? [String: Any], let raw = file["_CFURLString"] as? String {
                return normalize(raw)
            }
            throw DockError.invalid("Unsupported Dock tile (\(type)). No changes made.")
        }
    }
    // Structural validation, not code-signature/trust verification. Safari's
    // installed web apps are legitimate template bundles with no local executable.
    private static func isApplicationBundle(_ source: URL) -> Bool {
        let url = source.resolvingSymlinksInPath()
        let fm = FileManager.default
        var directory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &directory), directory.boolValue,
              let bundle = Bundle(url: url) else { return false }
        let contents = url.appendingPathComponent("Contents")
        let infoURL = contents.appendingPathComponent("Info.plist")
        let info = (try? Data(contentsOf: infoURL)).flatMap {
            (try? PropertyListSerialization.propertyList(from: $0, options: [], format: nil)) as? [String: Any]
        } ?? bundle.infoDictionary ?? [:]
        let type = info["CFBundlePackageType"] as? String
        if type == "AAPL", info["LSTemplateApplication"] as? Bool == true,
           let identifier = info["CFBundleIdentifier"] as? String, identifier.hasPrefix("com.apple.Safari.WebApp."),
           let parameters = info["LSTemplateApplicationParameters"] as? [String: Any],
           parameters["CFBundleIdentifier"] as? String == "com.apple.Safari.WebApp",
           let uuid = parameters["TemplateAppUUID"] as? String, !uuid.isEmpty,
           fm.fileExists(atPath: contents.appendingPathComponent("_CodeSignature/CodeResources").path) {
            return true
        }
        guard type == "APPL" else { return false }
        // Some installed native apps omit CFBundleExecutable but have the
        // conventional Contents/MacOS/<bundle basename> executable.
        let name = info["CFBundleExecutable"] as? String ?? url.deletingPathExtension().lastPathComponent
        guard !name.isEmpty, URL(fileURLWithPath: name).lastPathComponent == name, !name.contains("/") else { return false }
        let candidates = [bundle.executableURL, contents.appendingPathComponent("MacOS").appendingPathComponent(name)].compactMap { $0 }
        return candidates.contains { executable in
            var isDirectory: ObjCBool = false
            return fm.fileExists(atPath: executable.path, isDirectory: &isDirectory) && !isDirectory.boolValue && fm.isExecutableFile(atPath: executable.path)
        }
    }
    public static func validate(_ entries: [String], exists: ((String) -> Bool)? = nil, validateExisting: Bool = true) throws -> [String] {
        var seen = Set<String>()
        return try entries.map { entry in
            if Spacer(rawValue: entry) != nil { return entry }
            let path = normalize(entry)
            let url = URL(fileURLWithPath: path)
            guard path.hasPrefix("/"), url.pathExtension.lowercased() == "app" else {
                throw DockError.invalid("Not an application bundle: \(displayName(entry)).")
            }
            if validateExisting {
                if let exists {
                    guard exists(path) else { throw DockError.invalid("App not found: \(displayName(entry)).") }
                } else {
                    guard isApplicationBundle(url) else {
                        throw DockError.invalid("Invalid or missing app: \(displayName(entry)). Edit this profile before applying.")
                    }
                }
            }
            let identity = url.resolvingSymlinksInPath().standardizedFileURL.path
            guard seen.insert(identity).inserted else { throw DockError.invalid("Duplicate app: \(displayName(entry)).") }
            return path
        }
    }

}

public struct ProfileStore: Sendable {
    public let url: URL
    public init(url: URL) { self.url = url }
    public func load() throws -> ProfileState {
        let data = try Data(contentsOf: url)
        return try Self.decode(data)
    }
    public static func decode(_ data: Data) throws -> ProfileState {
        let state = try JSONDecoder().decode(ProfileState.self, from: data)
        try validate(state)
        return state
    }
    public static func validate(_ state: ProfileState) throws {
        let ids = Set(state.profiles.map(\.id))
        let names = state.profiles.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        guard ids.count == state.profiles.count, Set(names).count == names.count, !names.contains("") else {
            throw DockError.invalid("Duplicate profile IDs or names, or empty name.")
        }
        guard state.active.map(ids.contains) ?? true, state.spaceBindings.values.allSatisfy(ids.contains) else {
            throw DockError.invalid("Saved profiles have a reference to a missing profile.")
        }
    }
    public func currentBytes() throws -> Data? {
        if !FileManager.default.fileExists(atPath: url.path) { return nil }
        return try Data(contentsOf: url)
    }
    @discardableResult public func saveChecked(_ state: ProfileState, expected: Data?) throws -> Data {
        try write(state, check: true, expected: expected)
    }
    public func save(_ state: ProfileState) throws { _ = try write(state, check: false, expected: nil) }
    private func write(_ state: ProfileState, check: Bool, expected: Data?) throws -> Data {
        try Self.validate(state)
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let lockPath = url.path + ".lock"
        let fd = open(lockPath, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw DockError.command("Cannot lock saved profiles.") }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw DockError.command("Another instance is saving profiles. Try again.") }
        defer { flock(fd, LOCK_UN) }
        if check, try currentBytes() != expected { throw DockError.command("Profiles changed in another instance. Reopen Dock Switcher before editing.") }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let bytes = try encoder.encode(state)
        try bytes.write(to: url, options: .atomic)
        return bytes
    }
    public static func legacy(_ data: Data) throws -> ProfileState {
        struct Legacy: Codable { let name: String; let apps: [String] }
        let old = try JSONDecoder().decode([String: Legacy].self, from: data)
        let order = ["School", "Work", "Personal"]
        let keys = order.filter { old[$0] != nil } + old.keys.filter { !order.contains($0) }.sorted()
        let state = ProfileState(profiles: keys.compactMap { old[$0] }.map { Profile(name: $0.name, apps: $0.apps.map(DockItems.normalize)) })
        try validate(state)
        return state
    }
}
