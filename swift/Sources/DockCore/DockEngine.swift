import Foundation
import CoreFoundation
import Darwin

public protocol CommandRunning: Sendable {
    func run(_ executable: String, _ arguments: [String]) throws -> Data
}
public struct ProcessRunner: CommandRunning {
    public init() {}
    public func run(_ executable: String, _ arguments: [String]) throws -> Data {
        let p = Process()
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("dock-command-" + UUID().uuidString)
        guard FileManager.default.createFile(atPath: output.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw DockError.command("Could not create command output.")
        }
        defer { try? FileManager.default.removeItem(at: output) }
        let handle = try FileHandle(forWritingTo: output)
        defer { try? handle.close() }
        let finished = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in finished.signal() }
        p.executableURL = URL(fileURLWithPath: executable); p.arguments = arguments
        p.standardOutput = handle; p.standardError = handle; p.standardInput = FileHandle.nullDevice
        try p.run()
        if finished.wait(timeout: .now() + 15) == .timedOut {
            if p.isRunning { p.terminate() }
            if finished.wait(timeout: .now() + 1) == .timedOut, p.isRunning { kill(p.processIdentifier, SIGKILL) }
            throw DockError.command("\(URL(fileURLWithPath: executable).lastPathComponent) timed out.")
        }
        let data = try Data(contentsOf: output)
        guard p.terminationStatus == 0 else {
            throw DockError.command("\(URL(fileURLWithPath: executable).lastPathComponent): \(String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        return data
    }
}

public protocol DockOperating: Sendable {
    func capture() throws -> [String]
    func apply(_ entries: [String]) throws
}

// A bounded, process-local cache of validated staged tile data. A condition
// variable coalesces simultaneous requests for the same exact ordered profile.
public final class DockTileCache: @unchecked Sendable {
    private let condition = NSCondition()
    private var cache: [[String]: Data] = [:]
    private var order: [[String]] = []
    private var inFlight = Set<[String]>()
    private let limit: Int
    public init(limit: Int = 24) { self.limit = max(1, limit) }
    public func value(for entries: [String], build: () throws -> Data) throws -> (data: Data, cacheHit: Bool) {
        condition.lock()
        while inFlight.contains(entries) { condition.wait() }
        if let value = cache[entries] {
            order.removeAll { $0 == entries }; order.append(entries)
            condition.unlock()
            return (value, true)
        }
        inFlight.insert(entries); condition.unlock()
        do {
            let data = try build()
            condition.lock()
            cache[entries] = data; order.append(entries)
            while order.count > limit { cache.removeValue(forKey: order.removeFirst()) }
            inFlight.remove(entries); condition.broadcast(); condition.unlock()
            return (data, false)
        } catch {
            condition.lock(); inFlight.remove(entries); condition.broadcast(); condition.unlock()
            throw error
        }
    }
}

public struct DockEngine: DockOperating {
    public let runner: any CommandRunning
    public let dockutil: String?
    public let backupURL: URL
    private let cache: DockTileCache
    public init(runner: any CommandRunning = ProcessRunner(), dockutil: String? = DockEngine.resolveDockutil(), backupURL: URL, cache: DockTileCache = DockTileCache()) {
        self.runner = runner; self.dockutil = dockutil; self.backupURL = backupURL; self.cache = cache
    }
    public static func resolveDockutil(bundleURL: URL = Bundle.main.bundleURL, exists: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }) -> String? {
        let embedded = bundleURL.appendingPathComponent("Contents/Helpers/dockutil").path
        return [embedded, "/opt/homebrew/bin/dockutil", "/usr/local/bin/dockutil"].first(where: exists)
    }
    public func capture() throws -> [String] { try DockItems.parseTiles(readLive()) }
    public func captureProfile() throws -> [String] {
        try withTransaction {
            guard !recoveryPending else { throw DockError.command("Resolve recovery before capturing the Dock.") }
            return try DockItems.validate(capture())
        }
    }
    private func readLive() throws -> [String: Any] {
        let bytes = try runner.run("/usr/bin/defaults", ["export", "com.apple.dock", "-"])
        return try Self.decode(bytes)
    }
    public static func decode(_ data: Data) throws -> [String: Any] {
        guard let p = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else { throw DockError.invalid("Invalid Dock preferences.") }
        return p
    }
    public static func encode(_ dictionary: [String: Any]) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: dictionary, format: .xml, options: 0)
    }
    public func stage(entries: [String], from snapshot: [String: Any], in directory: URL) throws -> [[String: Any]] {
        guard let dockutil else { throw DockError.dependency("The dockutil helper is missing. Reinstall the full Dock Switcher package, or install dockutil with Homebrew for source builds.") }
        let url = directory.appendingPathComponent("com.apple.dock.plist")
        try Self.encode(snapshot).write(to: url, options: .atomic)
        _ = try runner.run(dockutil, ["--remove", "all", "--no-restart", url.path])
        for entry in entries {
            if Spacer(rawValue: entry) != nil {
                _ = try runner.run(dockutil, ["--add", "", "--type", entry, "--section", "apps", "--no-restart", url.path])
            } else {
                _ = try runner.run(dockutil, ["--add", entry, "--section", "apps", "--position", "end", "--no-restart", url.path])
            }
        }
        let staged = try Self.decode(Data(contentsOf: url))
        guard try DockItems.parseTiles(staged) == entries,
              let tiles = staged["persistent-apps"] as? [[String: Any]] else {
            throw DockError.command("Staged layout did not match the profile. Live Dock untouched.")
        }
        return tiles
    }
    private func preparedTiles(_ entries: [String]) throws -> (tiles: [[String: Any]], cacheHit: Bool) {
        let result = try cache.value(for: entries) {
            let temp = FileManager.default.temporaryDirectory.appendingPathComponent("dock-switcher-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: temp) }
            // dockutil generates the tile records on an isolated empty fixture.
            // We then commit only the apps array to fresh live preferences.
            let snapshot: [String: Any] = ["persistent-apps": [], "persistent-others": [], "tilesize": 44]
            let tiles = try stage(entries: entries, from: snapshot, in: temp)
            return try Self.encode(["persistent-apps": tiles])
        }
        guard let tiles = try Self.decode(result.data)["persistent-apps"] as? [[String: Any]],
              try DockItems.parseTiles(["persistent-apps":tiles]) == entries else {
            throw DockError.invalid("Prepared profile did not match requested items.")
        }
        return (tiles, result.cacheHit)
    }
    // Public prewarm operation has no live preference access or Dock restart.
    @discardableResult public func warm(_ entries: [String]) throws -> Bool {
        try preparedTiles(DockItems.validate(entries)).cacheHit
    }
    public func apply(_ entries: [String]) throws { try apply(entries, forceRefresh: false) }
    private var journalURL: URL { backupURL.appendingPathExtension("pending") }
    public var originalURL: URL { backupURL.deletingLastPathComponent().appendingPathComponent("original-dock.plist") }
    public var hasOriginal: Bool { FileManager.default.fileExists(atPath: originalURL.path) }
    public var hasPrevious: Bool { FileManager.default.fileExists(atPath: backupURL.path) }
    // This snapshot is independent of the rolling transaction backup and is never
    // replaced by subsequent switches. Existing installs must choose their baseline.
    public func saveOriginal() throws {
        try withTransaction {
            guard !recoveryPending else { throw DockError.command("Resolve recovery before saving the Original Dock.") }
            guard !hasOriginal else { return }
            let snapshot = try readLive()
            _ = try DockItems.parseTiles(snapshot)
            try writeOriginal(snapshot)
        }
    }
    private func writeOriginal(_ snapshot: [String: Any]) throws {
        let temporary = originalURL.deletingLastPathComponent().appendingPathComponent(".original-\(UUID()).tmp")
        defer { try? FileManager.default.removeItem(at: temporary) }
        try Self.encode(snapshot).write(to: temporary, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
        // An atomic hard link publishes the complete snapshot without replacing
        // an existing original, even if a separate process wrote one.
        guard link(temporary.path, originalURL.path) == 0 else {
            throw DockError.command("Could not safely preserve the Original Dock. Nothing changed.")
        }
    }
    public func restoreOriginal(safe: @Sendable () -> Bool = { true }) throws {
        try withTransaction {
            guard hasOriginal else { throw DockError.invalid("No Original Dock saved. Save your desired layout first.") }
            let snapshot = try Self.decode(Data(contentsOf: originalURL))
            try applyLocked(try DockItems.parseTiles(snapshot), exact: snapshot["persistent-apps"] as? [[String: Any]], forceRefresh: false, allowMissingOriginal: true, safe: safe)
        }
    }
    public func restorePrevious(safe: @Sendable () -> Bool = { true }) throws {
        try withTransaction {
            guard hasPrevious, !recoveryPending else { throw DockError.invalid("No completed-switch backup available. Resolve any interrupted switch first.") }
            let snapshot = try Self.decode(Data(contentsOf: backupURL))
            let entries = try DockItems.parseTiles(snapshot)
            guard safe() else { throw DockSwitchDeferred() }
            let archived = backupURL.deletingLastPathComponent().appendingPathComponent("previous-recovery-\(UUID()).plist")
            try FileManager.default.copyItem(at: backupURL, to: archived)
            try applyLocked(entries, exact: snapshot["persistent-apps"] as? [[String: Any]], forceRefresh: false, allowMissingOriginal: true, safe: safe)
        }
    }
    public var recoveryPending: Bool { FileManager.default.fileExists(atPath: journalURL.path) }
    private func withTransaction<T>(_ body: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: backupURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fd = open(backupURL.path + ".lock", O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw DockError.command("Could not lock Dock transaction.") }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw DockError.command("Another Dock transaction is running. Try again.") }
        defer { flock(fd, LOCK_UN) }
        return try body()
    }
    private func requireLayout(_ allowed: [[String]]) throws -> [String] {
        let actual = try capture()
        guard allowed.contains(actual) else {
            throw DockError.command("Dock changed outside Dock Switcher. External changes preserved; recovery backup retained.")
        }
        return actual
    }
    private func restartAndVerify(_ expected: [String], safe: @Sendable () -> Bool = { true }) throws {
        _ = try requireLayout([expected])
        guard safe() else { throw DockSwitchDeferred() }
        _ = try runner.run("/usr/bin/killall", ["-KILL", "Dock"])
        Thread.sleep(forTimeInterval: 1.6)
        _ = try requireLayout([expected])
        Thread.sleep(forTimeInterval: 0.15)
        _ = try requireLayout([expected])
    }
    public func apply(_ entries: [String], forceRefresh: Bool, safe: @Sendable () -> Bool = { true }) throws {
        try withTransaction {
            try applyLocked(try DockItems.validate(entries), exact: nil, forceRefresh: forceRefresh, allowMissingOriginal: false, safe: safe)
        }
    }
    private func applyLocked(_ entries: [String], exact: [[String: Any]]?, forceRefresh: Bool, allowMissingOriginal: Bool, safe: @Sendable () -> Bool) throws {
            guard !recoveryPending else { throw DockError.command("An earlier switch needs recovery. Use the recovery controls before switching again.") }
            guard safe() else { throw DockSwitchDeferred() }
            let snapshot = try readLive()
            let original = try DockItems.parseTiles(snapshot)
            if !forceRefresh, original == entries { return }
            if hasOriginal {
                _ = try DockItems.parseTiles(Self.decode(Data(contentsOf: originalURL)))
            }
            if !hasOriginal && hasPrevious && !allowMissingOriginal {
                throw DockError.command("Save an Original Dock before switching. Restore the previous Dock first if needed.")
            }
            let tiles = try exact ?? preparedTiles(entries).tiles
            let latest = try readLive()
            guard try DockItems.parseTiles(latest) == original,
                  let previous = latest["persistent-apps"] as? [[String: Any]] else {
                throw DockError.command("Dock changed while staging. No changes made.")
            }
            // Check again immediately before recording and committing; defaults has
            // no compare-and-swap API, so a tiny unavoidable OS-level race remains.
            _ = try requireLayout([original])
            guard safe() else { throw DockSwitchDeferred() }
            // Record the first untouched layout before any live preference mutation.
            // Never treat an upgraded user's rolling backup as their original.
            if !hasOriginal && !hasPrevious {
                try writeOriginal(latest)
            }
            try Self.encode(latest).write(to: backupURL, options: .atomic)
            try JSONEncoder().encode(entries).write(to: journalURL, options: .atomic)
            do {
                _ = try requireLayout([original])
                guard safe() else { throw DockSwitchDeferred() }
                try writeTiles(tiles, domain: "com.apple.dock")
                try restartAndVerify(entries, safe: safe)
                try FileManager.default.removeItem(at: journalURL)
            } catch is DockSwitchDeferred {
                // No restart has occurred: if preferences were staged, undo only
                // our write. A new Dock kill during Mission Control is worse.
                do {
                    let actual = try requireLayout([original, entries])
                    if actual != original {
                        _ = try requireLayout([entries])
                        try writeTiles(previous, domain: "com.apple.dock")
                    }
                    _ = try requireLayout([original])
                    try FileManager.default.removeItem(at: journalURL)
                } catch {
                    throw DockError.command("Refresh deferred but preferences could not be restored safely. Backup retained. " + error.localizedDescription)
                }
                throw DockSwitchDeferred()
            } catch {
                let initial = error
                do {
                    let actual = try requireLayout([original, entries])
                    if actual != original {
                        _ = try requireLayout([entries])
                        try writeTiles(previous, domain: "com.apple.dock")
                        try restartAndVerify(original, safe: safe)
                    } else {
                        // A failed attempt may have changed the visual Dock even
                        // when preferences reverted. Verify after a restart.
                        try restartAndVerify(original, safe: safe)
                    }
                    try FileManager.default.removeItem(at: journalURL)
                } catch {
                    throw DockError.command("Switch failed; recovery is not verified. Backup retained. \(error.localizedDescription)")
                }
                throw DockError.command("Switch failed; previous Dock restored. \(initial.localizedDescription)")
            }
    }
    // Explicit recovery only. Never overwrite a layout that differs from both
    // the saved original and the interrupted target.
    public func restoreRecovery(safe: @Sendable () -> Bool = { true }) throws {
        try withTransaction {
            guard recoveryPending else { return }
            guard safe() else { throw DockSwitchDeferred() }
            let original = try Self.decode(Data(contentsOf: backupURL))
            let entries = try DockItems.parseTiles(original)
            let target = try JSONDecoder().decode([String].self, from: Data(contentsOf: journalURL))
            guard let tiles = original["persistent-apps"] as? [[String: Any]] else { throw DockError.invalid("Recovery backup invalid.") }
            let actual = try requireLayout([entries, target])
            if actual != entries {
                _ = try requireLayout([target])
                try writeTiles(tiles, domain: "com.apple.dock")
            }
            try restartAndVerify(entries, safe: safe)
            try FileManager.default.removeItem(at: journalURL)
        }
    }
    public func keepCurrentDock() throws {
        try withTransaction {
            guard recoveryPending else { return }
            guard try readLive()["persistent-apps"] is [[String: Any]] else { throw DockError.invalid("Current Dock preferences are unavailable.") }
            // Preserve the recovery snapshot separately before allowing a new
            // transaction to replace the ordinary backup.
            let archived = backupURL.deletingLastPathComponent().appendingPathComponent("recovery-\(UUID()).plist")
            try FileManager.default.copyItem(at: backupURL, to: archived)
            try FileManager.default.removeItem(at: journalURL)
        }
    }

    public func writeTiles(_ tiles: [[String: Any]], domain: String) throws {
        // A property-list value is passed as a single process argument, not shell code.
        let value = try PropertyListSerialization.data(fromPropertyList: tiles, format: .xml, options: 0)
        guard let xml = String(data: value, encoding: .utf8),
              let first = xml.range(of: "<array"), let last = xml.range(of: "</array>", options: .backwards) else {
            // Empty arrays serialize as a self-closing tag.
            if tiles.isEmpty { _ = try runner.run("/usr/bin/defaults", ["write", domain, "persistent-apps", "<array/>"]); return }
            throw DockError.invalid("Could not encode Dock tiles.")
        }
        let array = String(xml[first.lowerBound..<last.upperBound])
        _ = try runner.run("/usr/bin/defaults", ["write", domain, "persistent-apps", array])
    }


}

// The public NSWorkspace notification does not expose a stable Space ID.
 // Read-only SkyLight compatibility adapter; never moves or creates Spaces.
 // Symbols are resolved at runtime so unsupported macOS versions fail safely.
public protocol SpaceReading: Sendable {
    func focusedID() throws -> String
    func displays() throws -> [SpaceReader.Display]
}
public struct SpaceReader: SpaceReading {
    public init() {}
    public struct Desktop: Identifiable, Equatable, Sendable {
        public let id: String
        public let label: String
        public let displayID: String
        public init(id: String, label: String, displayID: String) { self.id = id; self.label = label; self.displayID = displayID }
    }
    public struct Display: Identifiable, Equatable, Sendable {
        public let id: String
        public let label: String
        public let currentSpace: String?
        public let desktops: [Desktop]
    }
    public func displays() throws -> [Display] {
        typealias Connection = @convention(c) () -> Int32
        typealias Spaces = @convention(c) (Int32) -> Unmanaged<CFArray>?
        guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_LOCAL) else { throw DockError.dependency("Desktop list unavailable.") }
        defer { dlclose(library) }
        guard let connection = dlsym(library, "SLSMainConnectionID"), let managed = dlsym(library, "SLSCopyManagedDisplaySpaces") else { throw DockError.dependency("Desktop list unavailable.") }
        let cid = unsafeBitCast(connection, to: Connection.self)()
        guard let result = unsafeBitCast(managed, to: Spaces.self)(cid)?.takeRetainedValue() as? [[String: Any]] else { throw DockError.invalid("Desktop list unavailable.") }
        return Self.parseDisplays(result)
    }
    public func desktops() throws -> [Desktop] { try displays().flatMap(\.desktops) }
    public static func parseDesktops(_ displays: [[String: Any]]) -> [Desktop] { parseDisplays(displays).flatMap(\.desktops) }
    public static func parseDisplays(_ displays: [[String: Any]]) -> [Display] {
        func spaceID(_ data: [String: Any]) -> String? {
            guard let id = (data["ManagedSpaceID"] ?? data["id64"]) as? NSNumber, id.uint64Value > 0 else { return nil }
            return id.stringValue
        }
        return displays.enumerated().map { displayIndex, display in
            let displayID = (display["Display Identifier"] as? String) ?? "display-\(displayIndex + 1)"
            let displayLabel = "Display \(displayIndex + 1)"
            var desktops: [Desktop] = []
            for data in display["Spaces"] as? [[String: Any]] ?? [] {
                guard let type = data["type"] as? NSNumber, type.intValue == 0, let id = spaceID(data) else { continue }
                let label = displays.count == 1 ? "Desktop \(desktops.count + 1)" : "\(displayLabel) · Desktop \(desktops.count + 1)"
                desktops.append(.init(id: id, label: label, displayID: displayID))
            }
            return .init(id: displayID, label: displayLabel, currentSpace: (display["Current Space"] as? [String: Any]).flatMap(spaceID), desktops: desktops)
        }
    }
    public static func spaceForDisplay(_ id: String, in displays: [Display]) -> String? {
        displays.first(where: { $0.id.caseInsensitiveCompare(id) == .orderedSame })?.currentSpace
    }
    public func focusedID() throws -> String {
        typealias Connection = @convention(c) () -> Int32
        typealias ActiveSpace = @convention(c) (Int32) -> UInt64
        guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_LOCAL) else {
            throw DockError.dependency("Space identity is unavailable on this version of macOS. Manual profiles still work.")
        }
        defer { dlclose(library) }
        guard let connection = dlsym(library, "SLSMainConnectionID"),
              let active = dlsym(library, "SLSGetActiveSpace") else {
            throw DockError.dependency("Space identity is unavailable on this version of macOS. Manual profiles still work.")
        }
        let cid = unsafeBitCast(connection, to: Connection.self)()
        let id = unsafeBitCast(active, to: ActiveSpace.self)(cid)
        guard id > 0 else { throw DockError.invalid("Focused Space is not available.") }
        return String(id)
    }
}
