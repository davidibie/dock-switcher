import SwiftUI
import AppKit
import DockCore
import OSLog
import ServiceManagement

@MainActor final class Controller: ObservableObject {
    @Published private(set) var state: ProfileState
    @Published private(set) var busy = false
    @Published var message: String?
    @Published var editorSelection: UUID?
    @Published private(set) var focusedSpace: String?
    @Published private(set) var desktops: [SpaceReader.Desktop] = []
    @Published private(set) var displays: [SpaceReader.Display] = []
    @Published var draftName = ""
    @Published var newName = ""
    @Published var creating = false
    @Published var confirmCapture = false
    @Published var confirmDelete = false
    @Published var confirmImport = false
    private let store: ProfileStore
    private let engine: DockEngine
    private let spaces: any SpaceReading
    private let visual: any VisualTransitionReading
    private let settleInterval: TimeInterval
    private let transitionGeneration = TransitionGeneration()
    private let manualTransitionGeneration = TransitionGeneration()
    private var settling = DesktopSettling()
    private var storeBytes: Data?
    private struct SwitchIntent {
        let id: UUID?
        let automatic: Bool
        let space: String?
        var previous = false
    }
    private var pending: SwitchIntent?
    private var suppressedAutomaticSpace: String?
    private var failedSpace: String?
    private var failureCount = 0
    private var retryAfter = 0.0
    @Published private(set) var recoveryPending = false
    @Published var confirmKeepDock = false
    @Published private(set) var originalAvailable = false
    @Published private(set) var previousAvailable = false
    @Published var confirmOriginalCapture = false
    @Published var confirmPreviousRestore = false
    @Published var confirmOriginalRestore = false
    private var pendingEdits: Bool = false
    private var notification: NSObjectProtocol?
    private var debounce: Task<Void, Never>?
    private var observation = AutoSwitchObservation()
    private var polling: Timer?
    @Published private(set) var autoSwitchPauseReason: String?
    private var editorPanel: ProfileEditorPanel?
    private let log = Logger(subsystem: "local.dockswitcher.swift", category: "profiles")

    convenience init() {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Dock Switcher Swift")
        self.init(folder: folder, engine: DockEngine(backupURL: folder.appendingPathComponent("last-dock-backup.plist")),
                  spaces: SpaceReader(), visual: SystemVisualTransition(), settleInterval: Self.productionSettleInterval, legacyFolder: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/Projects/dock-switcher"))
    }
    private static var productionSettleInterval: TimeInterval {
        #if arch(x86_64)
        return 1.0
        #else
        return 0.65
        #endif
    }
    init(folder: URL, engine: DockEngine, spaces: any SpaceReading, visual: any VisualTransitionReading = ClearVisualTransition(), settleInterval: TimeInterval = 0, legacyFolder: URL? = nil) {
        store = ProfileStore(url: folder.appendingPathComponent("profiles.json"))
        self.engine = engine
        self.spaces = spaces; self.visual = visual; self.settleInterval = settleInterval
        recoveryPending = engine.recoveryPending
        originalAvailable = engine.hasOriginal; previousAvailable = engine.hasPrevious
        if FileManager.default.fileExists(atPath: store.url.path) {
            do {
                storeBytes = try store.currentBytes()
                guard let storeBytes else { throw DockError.invalid("Profile file disappeared.") }
                state = try ProfileStore.decode(storeBytes)
            } catch { state = .defaults; message = "Could not read saved profiles. The original file was preserved; import a valid file before saving."; pendingEdits = true }
        } else {
            state = legacyFolder.flatMap { try? ProfileStore.legacy(Data(contentsOf: $0.appendingPathComponent("profiles.json"))) } ?? .defaults
            do { storeBytes = try store.saveChecked(state, expected: nil) } catch { message = error.localizedDescription; pendingEdits = true }
        }
        if !pendingEdits, state.legacyBindingsImported != true {
            var migrated = state
            if let legacyFolder, let source = try? String(contentsOf: legacyFolder.appendingPathComponent("init.lua"), encoding: .utf8) { migrated.importLegacyBindings(source) }
            else { migrated.legacyBindingsImported = true }
            do { storeBytes = try store.saveChecked(migrated, expected: storeBytes); state = migrated } catch { message = error.localizedDescription; pendingEdits = true }
        }
        editorSelection = state.profiles.first?.id
        notification = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.manualTransitionGeneration.invalidate()
                self?.scheduleSpaceCheck()
            }
        }
        prewarmProfiles()
        if state.autoSwitch { startPolling() }
    }
    deinit {
        if let notification { NSWorkspace.shared.notificationCenter.removeObserver(notification) }
        debounce?.cancel()
        polling?.invalidate()
    }
    private func prewarmProfiles() {
        let profiles = state.profiles; let engine = self.engine
        Task.detached(priority: .utility) { for profile in profiles { _ = try? engine.warm(profile.apps) } }
    }
    @discardableResult func persist(_ proposed: ProfileState, replaceBroken: Bool = false) -> Bool {
        guard !pendingEdits || replaceBroken else { message = "Saved profiles are unreadable or changed elsewhere. Reopen or import a valid backup first."; return false }
        var next = proposed
        if let active = next.active, let old = state.profiles.first(where: { $0.id == active }),
           next.profiles.first(where: { $0.id == active })?.apps != old.apps { next.active = nil }
        do {
            let changed = state.profiles.map(\.apps) != next.profiles.map(\.apps)
            let mappingChanged = state.spaceBindings != next.spaceBindings || state.followDisplayID != next.followDisplayID || changed
            storeBytes = try store.saveChecked(next, expected: storeBytes)
            state = next; pendingEdits = false
            if mappingChanged {
                if pending?.automatic == true { pending = nil }
                transitionGeneration.invalidate(); settling.reset(); suppressedAutomaticSpace = nil
                observation.reset(); failedSpace = nil; failureCount = 0; retryAfter = 0
                if state.autoSwitch { scheduleSpaceCheck() }
            }
            if changed { prewarmProfiles() }
            return true
        } catch { message = error.localizedDescription; return false }
    }
    func edit(_ id: UUID, _ block: (inout Profile) -> Void) {
        var next = state
        guard let index = next.profiles.firstIndex(where: { $0.id == id }) else { return }
        block(&next.profiles[index]); persist(next)
    }
    func create(_ name: String) {
        var next = state
        do { try next.addProfile(name: name); if persist(next) { editorSelection = next.profiles.last?.id } }
        catch { message = error.localizedDescription }
    }
    func rename(_ id: UUID, _ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !state.profiles.contains(where: { $0.id != id && $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) else { message = "Use a unique, nonempty profile name."; return }
        edit(id) { $0.name = trimmed }
    }
    func delete(_ id: UUID) {
        var next = state; next.removeProfile(id); if persist(next) { editorSelection = state.profiles.first?.id }
    }
    private func displayUUID(_ screen: NSScreen) -> String? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }
    private func mouseScreen() -> NSScreen? {
        NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
    }
    func displayName(_ id: String) -> String {
        if let screen = NSScreen.screens.first(where: { displayUUID($0)?.caseInsensitiveCompare(id) == .orderedSame }) { return screen.localizedName }
        if id == "Main", let first = NSScreen.screens.first { return first.localizedName }
        return displays.first(where: { $0.id == id })?.label ?? "Disconnected display"
    }
    func showManageProfiles() {
        let targetScreen = mouseScreen()
        if let panel = editorPanel, panel.isVisible, panel.isOnActiveSpace, panel.screen == targetScreen {
            panel.makeKeyAndOrderFront(nil)
            return
        }
        editorPanel?.close()
        let panel = ProfileEditorPanel()
        panel.contentViewController = NSHostingController(rootView: ProfileEditor(controller: self))
        if let screen = targetScreen {
            panel.setFrameOrigin(ProfileEditorPanel.centerOrigin(windowSize: panel.frame.size, visibleFrame: screen.visibleFrame))
        } else { panel.center() }
        editorPanel = panel
        panel.makeKeyAndOrderFront(nil)
    }
    private func presentPicker(_ picker: NSSavePanel, completion: @escaping (NSApplication.ModalResponse) -> Void) {
        // A sheet keeps keyboard/file-picker focus attached to the editor.
        // Never activate this accessory app or reorder Spaces.
        if let panel = editorPanel, panel.isVisible {
            picker.beginSheetModal(for: panel, completionHandler: completion)
        } else {
            picker.begin(completionHandler: completion)
        }
    }
    func addApp(_ id: UUID) {
        let picker = NSOpenPanel(); picker.canChooseFiles = true; picker.canChooseDirectories = false
        picker.allowsMultipleSelection = true; picker.treatsFilePackagesAsDirectories = false
        picker.directoryURL = URL(fileURLWithPath: "/Applications")
        presentPicker(picker) { [weak self] response in
            guard let self, response == .OK else { return }
            var next = self.state
            for url in picker.urls {
                do { try next.addApp(url.path, to: id) } catch { self.message = error.localizedDescription }
            }
            self.persist(next)
        }
    }
    func addSpacer(_ spacer: DockCore.Spacer, _ id: UUID) { edit(id) { $0.apps.append(spacer.rawValue) } }
    func move(_ index: Int, by delta: Int, in id: UUID) {
        edit(id) { p in
            guard p.apps.indices.contains(index), p.apps.indices.contains(index + delta) else { return }
            p.apps.swapAt(index, index + delta)
        }
    }
    func remove(_ index: Int, from id: UUID) { edit(id) { if $0.apps.indices.contains(index) { $0.apps.remove(at: index) } } }
    func apply(_ profile: Profile, automatic: Bool = false) {
        let space = automatic ? (try? currentOrdinarySpace()) : nil
        submit(SwitchIntent(id: profile.id, automatic: automatic, space: space))
    }
    private func submit(_ intent: SwitchIntent) {
        guard !pendingEdits else { message = "Import or repair the unreadable saved profiles before applying."; return }
        let profile = state.profiles.first(where: { $0.id == intent.id })
        guard intent.id == nil || profile != nil else { return }
        let name = profile?.name ?? (intent.previous ? "previous Dock" : "Original Dock")
        if intent.automatic {
            guard state.autoSwitch, let space = intent.space,
                  (try? currentOrdinarySpace()) == space, state.spaceBindings[space] == intent.id else { return }
        }
        if busy {
            if intent.automatic { return }
            pending = intent; message = "Queued \(name)."; return
        }
        guard visual.currentState() == .clear else {
            if intent.automatic { pauseAutoSwitch("Waiting for Mission Control or desktop animation to finish.") }
            else { message = "Wait until Mission Control and desktop animations finish, then try again." }
            return
        }
        guard !engine.recoveryPending else { recoveryPending = true; message = "Resolve the interrupted switch before applying another profile."; return }
        do {
            guard try store.currentBytes() == storeBytes else { message = "Profiles changed in another instance. Reopen Dock Switcher before switching."; return }
        } catch { message = error.localizedDescription; return }
        if profile != nil && !engine.hasOriginal && engine.hasPrevious {
            message = "Save an Original Dock before switching. Restore the previous Dock first if needed."
            return
        }
        busy = true; message = "Applying \(name)…"; let start = ProcessInfo.processInfo.systemUptime
        let engine = self.engine
        let visual = self.visual, generation = intent.automatic ? transitionGeneration : manualTransitionGeneration, token = generation.current()
        let spaces = self.spaces, display = state.followDisplayID, expected = intent.space
        let safe: @Sendable () -> Bool = {
            guard generation.matches(token), visual.currentState() == .clear else { return false }
            if let expected {
                guard let topology = try? spaces.displays(),
                      topology.flatMap(\.desktops).contains(where: { $0.id == expected }) else { return false }
                let actual = display.flatMap { SpaceReader.spaceForDisplay($0, in: topology) } ?? (display == nil ? try? spaces.focusedID() : nil)
                guard actual == expected else { return false }
            }
            return generation.matches(token)
        }
        Task {
            let outcome = await Task.detached(priority: .userInitiated) { Result {
                if let profile { try engine.apply(profile.apps, forceRefresh: !intent.automatic, safe: safe) }
                else if intent.previous { try engine.restorePrevious(safe: safe) }
                else { try engine.restoreOriginal(safe: safe) }
            } }.value
            recoveryPending = engine.recoveryPending
            originalAvailable = engine.hasOriginal; previousAvailable = engine.hasPrevious
            switch outcome {
            case .success:
                failedSpace = nil; failureCount = 0; retryAfter = 0
                var next = state
                next.active = profile.flatMap { p in state.profiles.first(where: { $0.id == p.id })?.apps == p.apps ? p.id : nil }
                if persist(next) {
                    let elapsed = ProcessInfo.processInfo.systemUptime - start
                    message = "Applied \(name) in \(String(format: "%.2f", elapsed)) s."
                    log.info("Profile applied in \(elapsed, privacy: .public) seconds")
                } else { state.active = nil }
            case .failure(let error) where error is DockSwitchDeferred:
                observation.reset()
                settling.reset()
                message = intent.automatic ? "Dock refresh postponed until desktop movement stops." : "Dock refresh cancelled during desktop movement. Try again when settled."
            case .failure(let error):
                var next = state; next.active = nil
                if persist(next) { message = error.localizedDescription } else { state.active = nil }
                log.error("Dock update failed: \(error.localizedDescription, privacy: .public)")
                if intent.automatic, let space = intent.space {
                    if failedSpace != space { failedSpace = space; failureCount = 0 }
                    failureCount += 1
                    retryAfter = ProcessInfo.processInfo.systemUptime + Double(failureCount * 2)
                    if error.localizedDescription.contains("outside Dock Switcher") || error.localizedDescription.contains("Dock changed") { failureCount = 3 }
                }
            }
            finishOperation()
        }
    }
    private func finishOperation() {
        busy = false
        let next = pending; pending = nil
        if let next { submit(next) }
        if !busy && state.autoSwitch { refreshSpace() }
    }
    func saveOriginalDock() {
        guard !busy, !recoveryPending, !originalAvailable else { return }
        if state.autoSwitch { setAuto(false); guard !state.autoSwitch else { return } }
        busy = true
        let engine = self.engine
        Task {
            let result = await Task.detached { Result { try engine.saveOriginal() } }.value
            originalAvailable = engine.hasOriginal; previousAvailable = engine.hasPrevious
            switch result {
            case .success: message = "Original Dock saved permanently."
            case .failure(let error): message = error.localizedDescription
            }
            observation.reset(); finishOperation()
        }
    }
    func restoreSavedDock(previous: Bool = false) {
        guard !busy, !recoveryPending else { return }
        if state.autoSwitch { setAuto(false); guard !state.autoSwitch else { return } }
        submit(SwitchIntent(id: nil, automatic: false, space: nil, previous: previous))
    }
    func capture(_ profile: Profile) {
        guard !busy else { message = "Wait for the current switch to finish."; return }
        guard !pendingEdits, !recoveryPending else { message = "Resolve saved-profile or recovery issues first."; return }
        busy = true
        let engine = self.engine
        Task {
            let result = await Task.detached { Result { try engine.captureProfile() } }.value
            switch result {
            case .success(let items):
                var next = state
                if let index = next.profiles.firstIndex(where: { $0.id == profile.id }), next.profiles[index].apps == profile.apps {
                    next.profiles[index].apps = items
                    if persist(next) { message = "Saved the current Dock to \(profile.name)." }
                } else { message = "Profile changed during capture. No capture saved." }
            case .failure(let error): message = error.localizedDescription
            }
            finishOperation()
        }
    }
    func recover(keep: Bool) {
        guard !busy else { return }
        busy = true
        let engine = self.engine, visual = self.visual
        let generation = manualTransitionGeneration, token = generation.current()
        Task {
            let result = await Task.detached { Result {
                if keep { try engine.keepCurrentDock() }
                else { try engine.restoreRecovery(safe: { generation.matches(token) && visual.currentState() == .clear }) }
            } }.value
            recoveryPending = engine.recoveryPending
            switch result {
            case .success:
                var next = state; next.active = nil
                if persist(next) { message = keep ? "Current Dock kept. Recovery backup archived." : "Previous Dock restored and verified." }
                failedSpace = nil; failureCount = 0; retryAfter = 0
                observation.reset()
                // Respect the explicit recovery choice on this desktop even
                // when Mission Control opens/closes or a polling tick follows.
                suppressedAutomaticSpace = try? currentOrdinarySpace()
                _ = observation.shouldApply(enabled: state.autoSwitch, space: suppressedAutomaticSpace)
            case .failure(let error): message = error.localizedDescription
            }
            pending = nil; finishOperation()
        }
    }
    func importLegacy() {
        guard !busy else { message = "Wait for the current Dock operation."; return }
        let picker = NSOpenPanel(); picker.canChooseFiles = true; picker.canChooseDirectories = false
        picker.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/Projects/dock-switcher")
        presentPicker(picker) { [weak self] response in
            guard let self, response == .OK, let url = picker.url else { return }
            guard !self.busy else { self.message = "Wait for the current Dock operation."; return }
            do {
                let data = try Data(contentsOf: url)
                var next = try (try? ProfileStore.decode(data)) ?? ProfileStore.legacy(data)
                next.active = nil
                next.autoSwitch = false; next.legacyBindingsImported = true
                if FileManager.default.fileExists(atPath: self.store.url.path) {
                    let backup = self.store.url.deletingLastPathComponent().appendingPathComponent("profiles-before-import-\(UUID()).json")
                    try FileManager.default.copyItem(at: self.store.url, to: backup)
                }
                guard self.persist(next, replaceBroken: true) else { return }
                if !self.state.autoSwitch { self.stopAutoSwitch() }
                self.editorSelection = self.state.profiles.first?.id; self.message = "Imported profiles."
            } catch { self.message = error.localizedDescription }
        }
    }
    func exportProfiles() {
        let panel = NSSavePanel(); panel.nameFieldStringValue = "dock-profiles.json"
        presentPicker(panel) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            do { try ProfileStore(url: url).save(self.state); self.message = "Exported profiles." } catch { self.message = error.localizedDescription }
        }
    }
    private func currentOrdinarySpace(editor: Bool = false) throws -> String {
        let topology = try spaces.displays()
        let key: String
        if editor, let screen = editorPanel?.screen {
            let display = displayUUID(screen)
            let found = topology.first { $0.id.caseInsensitiveCompare(display ?? "") == .orderedSame }
                ?? (topology.count == 1 && topology.first?.id == "Main" ? topology.first : nil)
            guard let id = found?.currentSpace else { throw DockError.invalid("Editor display is unavailable. Refresh desktop list.") }
            key = id
        } else if !editor, let display = state.followDisplayID {
            guard let id = SpaceReader.spaceForDisplay(display, in: topology) else { throw DockError.invalid("Selected display unavailable.") }
            key = id
        } else { key = try spaces.focusedID() }
        guard topology.flatMap(\.desktops).contains(where: { $0.id == key }) else {
            throw DockError.invalid("Current Space is not an ordinary desktop.")
        }
        return key
    }
    func refreshSpace(bind profileID: UUID? = nil) {
        do {
            let space = try currentOrdinarySpace(editor: profileID != nil)
            if focusedSpace != space { focusedSpace = space }
            if let profileID {
                var next = state; next.spaceBindings[space] = profileID
                if persist(next) { message = "Mapped Space \(space)." }
                return
            }
            guard state.autoSwitch, !recoveryPending else { return }
            if !engine.hasOriginal && engine.hasPrevious {
                if autoSwitchPauseReason != "Save your Original Dock to resume automatic switching." {
                    autoSwitchPauseReason = "Save your Original Dock to resume automatic switching."
                }
                return
            }
            if let suppressed = suppressedAutomaticSpace {
                if space == suppressed { return }
                suppressedAutomaticSpace = nil
            }
            guard visual.currentState() == .clear else {
                pauseAutoSwitch("Waiting for Mission Control or desktop animation to finish.")
                return
            }
            let stable = settling.observe(space, now: ProcessInfo.processInfo.systemUptime, interval: settleInterval)
            if stable.changed { transitionGeneration.invalidate(); observation.reset(); if pending?.automatic == true { pending = nil } }
            guard stable.ready else {
                if autoSwitchPauseReason != "Waiting for desktop to settle." { autoSwitchPauseReason = "Waiting for desktop to settle." }
                return
            }
            if autoSwitchPauseReason != nil { autoSwitchPauseReason = nil }
            guard !busy else { return }
            if failedSpace != space { failedSpace = nil; failureCount = 0; retryAfter = 0 }
            let changed = observation.shouldApply(enabled: true, space: space)
            let retry = failedSpace == space && failureCount > 0 && failureCount < 3 && !busy && ProcessInfo.processInfo.systemUptime >= retryAfter
            guard changed || retry else { return }
            if let id = state.spaceBindings[space] {
                submit(SwitchIntent(id: id, automatic: true, space: space))
            } else {
                if pending?.automatic == true { pending = nil }
                if engine.hasOriginal {
                    submit(SwitchIntent(id: nil, automatic: true, space: space))
                } else {
                    message = "Unassigned desktop: current Dock unchanged until your Original Dock is saved."
                }
            }
        } catch {
            if profileID != nil || !state.autoSwitch { message = error.localizedDescription }
            else { pauseAutoSwitch("Auto-switch paused: \(error.localizedDescription) It will resume on a valid desktop.") }
        }
    }
    // A transient failure during login, wake, display changes or OS initialization
    // pauses automatic work without modifying the user's persisted choice.
    private func pauseAutoSwitch(_ reason: String) {
        guard state.autoSwitch else { return }
        _ = observation.shouldApply(enabled: true, space: nil)
        settling.reset(); transitionGeneration.invalidate(); manualTransitionGeneration.invalidate()
        if pending?.automatic == true { pending = nil }
        if autoSwitchPauseReason != reason { autoSwitchPauseReason = reason }
    }
    private func stopAutoSwitch() {
        polling?.invalidate(); polling = nil; debounce?.cancel()
        observation.reset(); autoSwitchPauseReason = nil
        settling.reset(); transitionGeneration.invalidate(); suppressedAutomaticSpace = nil
        failedSpace = nil; failureCount = 0; retryAfter = 0
        if pending?.automatic == true { pending = nil }
    }
    private func startPolling() {
        polling?.invalidate()
        observation.reset(); settling.reset(); transitionGeneration.invalidate(); suppressedAutomaticSpace = nil
        polling = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.state.autoSwitch else { return }
                self.refreshSpace()
            }
        }
        polling?.tolerance = 0.05
    }
    func setAuto(_ enabled: Bool) {
        var next = state; next.autoSwitch = enabled; guard persist(next) else { return }
        // Only a successfully saved selection changes runtime observation.
        if state.autoSwitch == enabled {
            if enabled { startPolling(); scheduleSpaceCheck() }
            else { stopAutoSwitch() }
        }
    }
    func refreshDesktops() {
        do {
            displays = try spaces.displays()
            desktops = displays.flatMap { display in
                display.desktops.enumerated().map { index, desktop in
                    SpaceReader.Desktop(id: desktop.id, label: displays.count == 1 ? "Desktop \(index + 1)" : "\(displayName(display.id)) · Desktop \(index + 1)", displayID: display.id)
                }
            }
        } catch { message = error.localizedDescription }
    }
    func setFollowDisplay(_ id: String?) {
        var next = state; next.followDisplayID = id; guard persist(next) else { return }
        observation.reset(); autoSwitchPauseReason = nil
        if state.autoSwitch { scheduleSpaceCheck() }
    }
    func bind(_ key: String, to id: UUID) {
        do {
            let fresh = try spaces.displays()
            guard fresh.flatMap(\.desktops).contains(where: { $0.id == key }) else {
                message = "Desktop no longer exists. Refresh desktop list."; return
            }
            var next = state; next.spaceBindings[key] = id
            if persist(next) {
                message = "Mapped \(desktops.first(where: { $0.id == key })?.label ?? "Desktop")."
            }
        } catch { message = error.localizedDescription }
    }
    func unbind(_ key: String) { var next = state; next.spaceBindings.removeValue(forKey: key); persist(next) }
    private func scheduleSpaceCheck() {
        // Any automatic remapping or notification invalidates auto work.
        // Manual work is invalidated only by a real desktop/overlay transition.
        transitionGeneration.invalidate(); settling.reset(); observation.reset()
        guard state.autoSwitch else { return }
        debounce?.cancel()
        debounce = Task {
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled, state.autoSwitch else { return }
            refreshSpace()
        }
    }
}


// A native, opt-in macOS login item. The system is the source of truth;
// reading or rendering the menu never registers or unregisters the app.
enum LoginItemState: Equatable { case off, on, approvalNeeded, unavailable }
@MainActor protocol LoginItemService {
    var state: LoginItemState { get }
    func register() throws
    func unregister() throws
    func openSettings()
}
@MainActor struct SystemLoginItem: LoginItemService {
    var state: LoginItemState {
        switch SMAppService.mainApp.status {
        case .notRegistered: return .off
        case .enabled: return .on
        case .requiresApproval: return .approvalNeeded
        case .notFound: return .unavailable
        @unknown default: return .unavailable
        }
    }
    func register() throws { try SMAppService.mainApp.register() }
    func unregister() throws { try SMAppService.mainApp.unregister() }
    func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}
@MainActor final class LaunchAtLoginModel: ObservableObject {
    @Published private(set) var state: LoginItemState = .off
    @Published private(set) var error: String?
    private let service: any LoginItemService
    init(service: any LoginItemService) { self.service = service; refresh() }
    var requested: Bool { state == .on || state == .approvalNeeded }
    func refresh() { let updated = service.state; if updated != state { state = updated } }
    func setEnabled(_ enabled: Bool) {
        error = nil
        refresh()
        // Treat approval-needed as registered but not eligible to launch yet.
        guard enabled != requested else { return }
        defer { refresh() }
        do {
            if enabled { try service.register() } else { try service.unregister() }
        } catch {
            self.error = "Could not change Launch at Login. " + error.localizedDescription
        }
    }
    func openSettings() { service.openSettings() }
}

struct MenuView: View {
    @ObservedObject var controller: Controller
    @StateObject private var login = LaunchAtLoginModel(service: SystemLoginItem())
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "dock.rectangle").font(.title2).foregroundStyle(.tint)
                VStack(alignment: .leading) {
                    Text("Dock Switcher").font(.headline)
                    Text(controller.focusedSpace.map { "Space \($0) • Native Swift" } ?? "Native Swift edition").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if controller.busy { ProgressView().controlSize(.small) }
            }
            Divider()
            ForEach(controller.state.profiles) { profile in
                Button { controller.apply(profile) } label: {
                    HStack {
                        Image(systemName: !controller.recoveryPending && controller.state.active == profile.id ? "checkmark.circle.fill" : "rectangle.stack")
                            .foregroundStyle(!controller.recoveryPending && controller.state.active == profile.id ? Color.accentColor : Color.secondary)
                        Text(profile.name)
                        Spacer()
                        Text("\(profile.apps.count)").font(.caption).foregroundStyle(.secondary)
                    }.padding(.vertical, 3)
                }.buttonStyle(.plain).disabled(controller.recoveryPending)
            }
            Divider()
            Toggle("Auto-switch with Spaces", isOn: Binding(get: { controller.state.autoSwitch }, set: { controller.setAuto($0) }))
                .toggleStyle(.switch).controlSize(.small)
            if let reason = controller.autoSwitchPauseReason { Text(reason).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            Toggle("Launch at Login", isOn: Binding(get: { login.requested }, set: { login.setEnabled($0) }))
                .toggleStyle(.switch).controlSize(.small)
            if login.state == .approvalNeeded {
                Text("Awaiting macOS approval; the app will not launch at login until enabled in System Settings.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Open Login Items Settings…") { login.openSettings() }
            }
            if login.state == .unavailable {
                Text("Login item unavailable. Move the app to Applications and reopen it if needed.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let error = login.error {
                Text(error).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if !controller.recoveryPending {
                if controller.originalAvailable {
                    Button("Restore Original Dock…") { controller.confirmOriginalRestore = true }.disabled(controller.busy)
                } else {
                    Button("Save Current Dock as Original…") { controller.confirmOriginalCapture = true }.disabled(controller.busy)
                }
                if controller.previousAvailable {
                    Button("Restore Previous Dock…") { controller.confirmPreviousRestore = true }.disabled(controller.busy)
                }
            }
            Button("Manage profiles…") { controller.showManageProfiles() }
                .keyboardShortcut(",", modifiers: .command)
            if let text = controller.message { Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            Divider()
            if controller.recoveryPending {
                Button("Restore previous Dock") { controller.recover(keep: false) }.disabled(controller.busy)
                Button("Keep current Dock…") { controller.confirmKeepDock = true }.disabled(controller.busy)
            }
            Button("Quit Dock Switcher") { NSApp.terminate(nil) }.keyboardShortcut("q").disabled(controller.busy)
        }.padding(16).frame(width: 290)
        .onAppear { login.refresh() }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { login.refresh() }
            }
        }
        .alert("Save your current Dock as Original?", isPresented: $controller.confirmOriginalCapture) {
            Button("Save Original Dock") { controller.saveOriginalDock() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Check that this is the layout you want on every unassigned desktop. Automatic switching will turn off until you re-enable it. The saved original is kept separately from switching backups.") }
        .alert("Restore your Original Dock?", isPresented: $controller.confirmOriginalRestore) {
            Button("Restore Original Dock") { controller.restoreSavedDock() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Automatic switching will turn off and your saved Original Dock will replace the apps section.") }
        .alert("Restore the previous Dock?", isPresented: $controller.confirmPreviousRestore) {
            Button("Restore Previous Dock") { controller.restoreSavedDock(previous: true) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This restores the layout immediately before the last switch, not necessarily your original layout. Automatic switching will turn off.") }
        .alert("Keep the current Dock?", isPresented: $controller.confirmKeepDock) {
            Button("Keep current Dock") { controller.recover(keep: true) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The previous recovery backup will be archived. Automatic switching can resume on a later desktop change.") }
    }
}

struct ProfileEditor: View {
    @ObservedObject var controller: Controller
    var selected: Profile? { controller.state.profiles.first(where: { $0.id == controller.editorSelection }) }
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                Text("PROFILES").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 10)
                List(selection: $controller.editorSelection) {
                    ForEach(controller.state.profiles) { profile in
                        Label(profile.name, systemImage: !controller.recoveryPending && controller.state.active == profile.id ? "checkmark.circle.fill" : "rectangle.stack")
                            .tag(profile.id)
                    }
                }.listStyle(.sidebar)
                Button { controller.newName = ""; controller.creating = true } label: { Label("New profile", systemImage: "plus") }.padding(.horizontal, 10)
                Button { controller.confirmImport = true } label: { Label("Import profiles", systemImage: "square.and.arrow.down") }.padding(.horizontal, 10)
                Button { controller.exportProfiles() } label: { Label("Export profiles", systemImage: "square.and.arrow.up") }.padding(.horizontal, 10)
            }.frame(width: 185).padding(.vertical, 12)
            Divider()
            if let profile = selected {
                VStack(alignment: .leading, spacing: 13) {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(profile.name).font(.largeTitle.weight(.semibold))
                            Text("\(profile.apps.count) Dock items").foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Apply Profile") { controller.apply(profile) }.buttonStyle(.borderedProminent).disabled(controller.recoveryPending)
                    }
                    HStack {
                        TextField("Name", text: $controller.draftName).onSubmit { controller.rename(profile.id, controller.draftName) }
                        Button("Rename") { controller.rename(profile.id, controller.draftName) }
                    }
                    List {
                        ForEach(Array(profile.apps.enumerated()), id: \.offset) { index, entry in
                            HStack {
                                if DockCore.Spacer(rawValue: entry) != nil { Image(systemName: "rectangle.dashed").frame(width: 26) }
                                else { Image(nsImage: NSWorkspace.shared.icon(forFile: entry)).resizable().frame(width: 26, height: 26) }
                                Text(DockItems.displayName(entry))
                                Spacer()
                                Button { controller.move(index, by: -1, in: profile.id) } label: { Image(systemName: "chevron.up") }.disabled(index == 0)
                                Button { controller.move(index, by: 1, in: profile.id) } label: { Image(systemName: "chevron.down") }.disabled(index == profile.apps.count - 1)
                                Button(role: .destructive) { controller.remove(index, from: profile.id) } label: { Image(systemName: "minus.circle") }
                            }.buttonStyle(.borderless)
                        }
                    }.frame(minHeight: 190)
                    HStack {
                        Button { controller.addApp(profile.id) } label: { Label("Add app", systemImage: "plus") }
                        Menu("Add spacer") { ForEach(DockCore.Spacer.allCases, id: \.self) { spacer in Button(spacer.title) { controller.addSpacer(spacer, profile.id) } } }
                        Spacer()
                        Button("Capture current Dock") { controller.confirmCapture = true }.disabled(controller.busy || controller.recoveryPending)
                    }
                    GroupBox("Space assignment (optional)") {
                        VStack(alignment: .leading, spacing: 7) {
                            Text("Choose a desktop by display and Mission Control order. macOS shares one system Dock across displays.").font(.caption).foregroundStyle(.secondary)
                            if controller.displays.count > 1 || controller.state.followDisplayID != nil {
                                Menu(controller.state.followDisplayID.map { "Auto-switch: \(controller.displayName($0))" } ?? "Auto-switch: Follow focused desktop") {
                                    Button("Follow focused desktop") { controller.setFollowDisplay(nil) }
                                    ForEach(controller.displays) { screen in
                                        Button("Follow \(controller.displayName(screen.id))") { controller.setFollowDisplay(screen.id) }
                                    }
                                }
                                Text("Pin a display to track its current desktop even when another monitor has focus. macOS controls where the one system Dock is visible.").font(.caption2).foregroundStyle(.secondary)
                            }
                            HStack {
                                Button("Bind current Space") { controller.refreshSpace(bind: profile.id) }
                                Menu("Assign desktop…") {
                                    ForEach(controller.desktops) { desktop in
                                        let existing = controller.state.profiles.first(where: { $0.id == controller.state.spaceBindings[desktop.id] })?.name
                                        Button(desktop.label + (existing.map { " (\($0))" } ?? "")) { controller.bind(desktop.id, to: profile.id) }
                                    }
                                }
                                Button("Refresh") { controller.refreshDesktops() }
                            }
                            ForEach(controller.state.spaceBindings.filter { $0.value == profile.id }.keys.sorted(), id: \.self) { key in
                                HStack {
                                    Text(controller.desktops.first(where: { $0.id == key })?.label ?? "Stale Space \(key)")
                                        .foregroundStyle(controller.desktops.contains(where: { $0.id == key }) ? Color.primary : Color.orange)
                                    Spacer(); Button("Remove") { controller.unbind(key) }
                                }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    HStack {
                        if let text = controller.message { Text(text).font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        Button("Delete profile", role: .destructive) { controller.confirmDelete = true }
                    }
                }.padding(20).onAppear { controller.draftName = profile.name; controller.refreshDesktops() }.onChange(of: profile.id) { _ in controller.draftName = profile.name }
            } else {
                VStack { Image(systemName: "dock.rectangle").font(.largeTitle); Text("Select or create a profile") }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }.frame(minWidth: 680, minHeight: 565)
        .alert("New profile", isPresented: $controller.creating) {
            TextField("Profile name", text: $controller.newName)
            Button("Create") { controller.create(controller.newName) }; Button("Cancel", role: .cancel) {}
        }
        .alert("Replace profile with the current Dock?", isPresented: $controller.confirmCapture) {
            Button("Capture") { if let selected { controller.capture(selected) } }; Button("Cancel", role: .cancel) {}
        }
        .alert("Delete this profile?", isPresented: $controller.confirmDelete) {
            Button("Delete", role: .destructive) { if let selected { controller.delete(selected.id) } }; Button("Cancel", role: .cancel) {}
        }
        .alert("Import and replace native profiles?", isPresented: $controller.confirmImport) {
            Button("Continue") { controller.importLegacy() }; Button("Cancel", role: .cancel) {}
        } message: { Text("A backup of the current native profiles will be kept. The original Lua version will not be changed.") }
    }
}

@main struct DockSwitcherApp: App {
    @StateObject private var controller = Controller()
    init() {
        if InstallationPolicy.requiresInstallation(bundle: Bundle.main.bundleURL) {
            let alert = NSAlert()
            alert.messageText = "Install Dock Switcher first"
            alert.informativeText = "You're opening an installer or read-only copy. Drag Dock Switcher Swift.app into Applications in Finder, then open the Applications copy. You can eject the disk image afterward. Your saved profiles stay on your Mac."
            alert.addButton(withTitle: "Quit")
            NSApplication.shared.activate(ignoringOtherApps: true)
            alert.runModal()
            exit(0)
        }
    }
    var body: some Scene {
        MenuBarExtra("Dock Switcher", systemImage: "dock.rectangle") { MenuView(controller: controller) }.menuBarExtraStyle(.window)
    }
}
