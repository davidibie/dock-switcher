import Foundation
import CoreGraphics
import Darwin
import DockCore

final class AuditSpaces: SpaceReading, @unchecked Sendable {
    var focused = "1"
    var events = 0
    var available = true
    var desktops = [1,2,3]
    var fullscreen: [Int] = []
    func focusedID() throws -> String { events += 1; guard available else { throw DockError.invalid("Space unavailable") }; return focused }
    func displays() throws -> [SpaceReader.Display] {
        guard available else { throw DockError.invalid("Space unavailable") }
        return SpaceReader.parseDisplays([["Display Identifier":"Main","Current Space":["ManagedSpaceID":Int(focused)!],"Spaces":desktops.map{["ManagedSpaceID":$0,"type":0]} + fullscreen.map{["ManagedSpaceID":$0,"type":4]}]])
    }
}

// Only the bundled helper is invoked as a real process, strictly on a temporary plist.
// Every defaults and Dock-restart operation is simulated, with no real Dock access.
final class FakeDock: CommandRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var tiles: [[String:Any]] = []
    private var writes: [[String]] = []
    private var scriptedFailures = 0
    private var exports = 0
    private var delayExport = false
    private var failCommitsAfterFirst = false
    private var failRestart = false
    private var externalAfterRestart: [[String:Any]]?
    private var externalAfterExport: (Int,[[String:Any]])?
    private var restarts = 0
    func replaceLayout(_ entries: [String]) { lock.lock(); tiles = Self.synthetic(entries); lock.unlock() }
    func externallyChangeAfterRestart(_ entries: [String]) { lock.lock(); externalAfterRestart = Self.synthetic(entries); lock.unlock() }
    func externallyChangeAfterExport(_ n: Int, entries: [String]) { lock.lock(); externalAfterExport = (n,Self.synthetic(entries)); lock.unlock() }
    func clearFaults() { lock.lock(); failCommitsAfterFirst=false; failRestart=false; lock.unlock() }
    func snapshot() throws -> [String] { lock.lock(); defer { lock.unlock() }; return try DockItems.parseTiles(["persistent-apps":tiles]) }
    func restartCount() -> Int { lock.lock(); defer { lock.unlock() }; return restarts }
    static func synthetic(_ entries: [String]) -> [[String:Any]] {
        entries.map { ["tile-type":"file-tile","tile-data":["file-data":["_CFURLString":URL(fileURLWithPath:$0).absoluteString]]] }
    }
    func delayNextExport() { lock.lock(); delayExport = true; lock.unlock() }
    func simulateRollbackFailure() { lock.lock(); failCommitsAfterFirst = true; failRestart = true; lock.unlock() }
    private let helper: String
    var forceExportFailure: Bool = false
    init(helper: String) { self.helper = helper }
    func failNextExports(_ n: Int) { lock.lock(); scriptedFailures = n; lock.unlock() }
    func log() -> ([[String]],Int) { lock.lock(); defer { lock.unlock() }; return (writes, exports) }
    func run(_ exe: String, _ args: [String]) throws -> Data {
        if exe == helper {
            guard let p = args.last, p.contains("/dock-switcher-") && p.hasSuffix("/com.apple.dock.plist") else { fatalError("unsafe real helper command") }
            return try ProcessRunner().run(exe,args)
        }
        if exe == "/usr/bin/defaults", args.first == "export" {
            lock.lock(); let shouldDelay = delayExport; delayExport = false; lock.unlock()
            if shouldDelay { Thread.sleep(forTimeInterval: 3.5) }
        }
        lock.lock(); defer { lock.unlock() }
        if exe == "/usr/bin/defaults", args.first == "export" {
            exports += 1
            if scriptedFailures > 0 { scriptedFailures -= 1; throw DockError.command("simulated transient export failure") }
            let snapshot = try DockEngine.encode(["persistent-apps":tiles,"persistent-others":[]])
            if let (n,replacement) = externalAfterExport, exports == n { tiles = replacement; externalAfterExport = nil }
            return snapshot
        }
        if exe == "/usr/bin/defaults", args.first == "write", args.count == 4 {
            if failCommitsAfterFirst && !writes.isEmpty { throw DockError.command("simulated write failure") }
            let fragment = args[3]
            let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\">" + fragment + "</plist>"
            tiles = try PropertyListSerialization.propertyList(from:Data(xml.utf8),options:[],format:nil) as! [[String:Any]]
            writes.append(try DockItems.parseTiles(["persistent-apps":tiles]))
            return Data()
        }
        if exe == "/usr/bin/killall" {
            restarts += 1
            if failRestart { throw DockError.command("simulated restart failure") }
            if let replacement = externalAfterRestart { tiles = replacement; externalAfterRestart = nil }
            return Data()
        }
        throw DockError.command("unexpected command " + exe)
    }
}


@MainActor final class FakeLoginItem: LoginItemService {
    var state: LoginItemState = .off
    var registerCalls = 0, unregisterCalls = 0, settingsCalls = 0
    var result: LoginItemState = .on
    var fail = false
    func register() throws { registerCalls += 1; if fail { throw DockError.invalid("test registration denied") }; state = result }
    func unregister() throws { unregisterCalls += 1; if fail { throw DockError.invalid("test unregistration denied") }; state = .off }
    func openSettings() { settingsCalls += 1 }
}

final class FakeVisualTransition: VisualTransitionReading, @unchecked Sendable {
    private let lock = NSLock()
    private var value: VisualTransitionState = .clear
    func set(_ state: VisualTransitionState) { lock.lock(); value=state; lock.unlock() }
    func currentState() -> VisualTransitionState { lock.lock(); defer { lock.unlock() }; return value }
}
@main struct Audit {
    static let helper = ProcessInfo.processInfo.environment["AUDIT_HELPER"]!
    @MainActor static func make(auto: Bool = false, bindings: Bool = true, visual: any VisualTransitionReading = ClearVisualTransition(), settleInterval: TimeInterval = 0) throws -> (Controller, FakeDock, AuditSpaces, ProfileStore, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dock-audit-"+UUID().uuidString)
        let store = ProfileStore(url:dir.appendingPathComponent("profiles.json"))
        var s = ProfileState(profiles:[Profile(name:"A",apps:["/System/Applications/Notes.app"]),Profile(name:"B",apps:["/System/Applications/Calendar.app"]),Profile(name:"C",apps:["/System/Applications/Reminders.app"])],autoSwitch:auto)
        s.legacyBindingsImported = true
        if bindings { s.spaceBindings = ["1":s.profiles[0].id,"2":s.profiles[1].id,"3":s.profiles[2].id] }
        try store.save(s)
        let fake = FakeDock(helper:helper), space = AuditSpaces()
        let e = DockEngine(runner:fake,dockutil:helper,backupURL:dir.appendingPathComponent("backup.plist"))
        return (Controller(folder:dir,engine:e,spaces:space,visual:visual,settleInterval:settleInterval),fake,space,store,dir)
    }
    @MainActor static func waitIdle(_ c: Controller) async {
        for _ in 0..<300 { if !c.busy { return }; try? await Task.sleep(for:.milliseconds(100)) }; fatalError("Controller did not become idle")
    }
    @MainActor static var checked = 0
    @MainActor static var failures: [String] = []
    @MainActor static func check(_ name: String, _ condition: @autoclosure () throws -> Bool) {
        checked += 1
        do { if try condition() { print("PASS " + name) } else { failures.append(name); print("FAIL " + name) } }
        catch { failures.append(name); print("FAIL " + name + ": " + error.localizedDescription) }
    }
    static func rejects(_ operation: () throws -> Void) -> Bool { do { try operation(); return false } catch { return true } }
    @MainActor static func main() async throws {
        setbuf(stdout, nil)
        do {
            let a=CGRect(x:0,y:0,width:1710,height:1107), b=CGRect(x:1710,y:-120,width:1920,height:1080)
            let dock=SystemOverlay(owner:"com.apple.dock",layer:20,bounds:a)
            let cursor=SystemOverlay(owner:"com.apple.WindowManager",layer:0,bounds:CGRect(x:848,y:498,width:12,height:52))
            let strip=SystemOverlay(owner:"com.apple.WindowManager",layer:14,bounds:CGRect(x:0,y:0,width:1710,height:130))
            let overlay=SystemOverlay(owner:"com.apple.WindowManager",layer:19,bounds:a)
            let second=SystemOverlay(owner:"com.apple.WindowManager",layer:19,bounds:b)
            let small=SystemOverlay(owner:"com.apple.WindowManager",layer:19,bounds:CGRect(x:0,y:0,width:100,height:100))
            let legacyBar=SystemOverlay(owner:"com.apple.dock",layer:18,bounds:CGRect(x:400,y:1030,width:900,height:77))
            let launchpad=SystemOverlay(owner:"com.apple.dock",layer:28,bounds:a)
            check("normal macOS 27 overlay is not Mission Control",SystemVisualTransition.classify([dock,cursor],displays:[a],modern:true) == .clear)
            check("macOS 27 opening spaces strip pauses refresh",SystemVisualTransition.classify([dock,cursor,strip],displays:[a],modern:true) == .busy)
            check("macOS 27 full overview pauses refresh",SystemVisualTransition.classify([dock,overlay],displays:[a],modern:true) == .busy)
            check("secondary display overview pauses refresh",SystemVisualTransition.classify([dock,second],displays:[a,b],modern:true) == .busy)
            check("tiny window-manager overlay does not block",SystemVisualTransition.classify([dock,small],displays:[a],modern:true) == .clear)
            check("legacy Dock full-screen overlay and bar pause",SystemVisualTransition.classify([dock,legacyBar],displays:[a],modern:false) == .busy)
            check("launchpad overlay pauses refresh",SystemVisualTransition.classify([dock,launchpad],displays:[a],modern:false) == .busy)
            check("unavailable metadata is not assumed clear",SystemVisualTransition.classify([],displays:[a],modern:true) == .unavailable)
            var settle=DesktopSettling()
            check("first sample not stable",!settle.observe("1",now:0,interval:0.65).ready)
            check("same Space within cooldown is not stable",!settle.observe("1",now:0.4,interval:0.65).ready)
            check("same Space after cooldown is stable",settle.observe("1",now:0.7,interval:0.65).ready)
            check("new Space resets cooldown",!settle.observe("2",now:0.8,interval:0.65).ready)
            settle.reset()
            check("overlay exit resets cooldown even for same Space",!settle.observe("2",now:1.8,interval:0.65).ready)
            let gen=TransitionGeneration(), token=gen.current(); gen.invalidate()
            check("new transition cancels captured transaction token",!gen.matches(token))
        }
        do {
            let visual=FakeVisualTransition(); visual.set(.busy)
            let (c,r,s,store,_)=try make(visual:visual)
            c.setAuto(true); s.focused="2"; c.refreshSpace()
            check("Mission Control blocks automatic writes and preserves preference",try !c.busy && r.log().0.isEmpty && r.restartCount()==0 && store.load().autoSwitch)
            s.focused="3"; c.refreshSpace(); visual.set(.clear); c.refreshSpace(); await waitIdle(c)
            check("overview exit applies only final mapped Space",try r.snapshot()==c.state.profiles[2].apps && r.restartCount()==1)
            c.setAuto(false)
        }
        do {
            let visual=FakeVisualTransition(), (c,r,space,store,_)=try make(visual:visual)
            r.delayNextExport(); c.setAuto(true); c.refreshSpace()
            try? await Task.sleep(for:.milliseconds(250))
            space.focused="2"; visual.set(.busy); c.refreshSpace(); await waitIdle(c)
            check("automatic in-flight stale target is cancelled during staging",try r.log().0.isEmpty && r.restartCount()==0 && store.load().autoSwitch)
            space.focused="3"; visual.set(.clear); c.refreshSpace(); await waitIdle(c); c.setAuto(false)
            check("deferred automatic request resumes only final desktop",try r.snapshot()==c.state.profiles[2].apps && r.restartCount()==1)
        }
        do {
            let visual=FakeVisualTransition(), (c,r,_,_,_)=try make(visual:visual)
            r.delayNextExport(); c.apply(c.state.profiles[0]); try? await Task.sleep(for:.milliseconds(250)); visual.set(.busy); await waitIdle(c)
            check("Mission Control beginning during staging cancels manual refresh",r.log().0.isEmpty && r.restartCount()==0 && !c.recoveryPending)
        }
        do {
            let (c,r,_,_,dir)=try make()
            let original=c.state.profiles[0].apps, target=c.state.profiles[1].apps
            r.replaceLayout(original)
            let engine=DockEngine(runner:r,dockutil:helper,backupURL:dir.appendingPathComponent("safety-backup.plist"))
            do { try engine.apply(target,forceRefresh:true,safe:{ r.log().0.isEmpty }); check("deferral expected",false) }
            catch is DockSwitchDeferred { check("transition after write restores preferences without restarting",try r.snapshot()==original && r.restartCount()==0 && !engine.recoveryPending) }
            catch { check("expected a safe deferral",false) }
        }
        do {
            let visual=FakeVisualTransition(); let (c,r,s,_,_)=try make(visual:visual)
            let a=c.state.profiles[0], target=c.state.profiles[2]
            r.simulateRollbackFailure(); c.apply(a); await waitIdle(c)
            r.clearFaults(); c.setAuto(true); s.focused="2"; c.refreshSpace()
            let before=r.restartCount()
            c.recover(keep:true); await waitIdle(c); c.refreshSpace()
            check("explicit recovery keep does not auto-switch same desktop",try r.snapshot()==a.apps && r.restartCount()==before && !c.recoveryPending)
            visual.set(.busy); c.refreshSpace(); visual.set(.clear); c.refreshSpace(); await waitIdle(c)
            check("overview on same desktop does not override recovery keep",try r.snapshot()==a.apps && r.restartCount()==before)
            s.focused="3"; c.refreshSpace(); await waitIdle(c); c.setAuto(false)
            check("automatic switching resumes on different desktop after keep",try r.snapshot()==target.apps && r.restartCount()==before+1)
        }
        do {
            let visual=FakeVisualTransition(); let (c,r,s,_,_)=try make(visual:visual,settleInterval:0.15)
            c.setAuto(true); c.refreshSpace(); s.focused="2"; c.refreshSpace()
            check("rapid reversal holds automatic restart until settled",!c.busy && r.restartCount()==0)
            s.focused="3";c.refreshSpace();try? await Task.sleep(for:.milliseconds(220));c.refreshSpace()
            await waitIdle(c);c.setAuto(false)
            check("settled destination receives one restart",try r.snapshot()==c.state.profiles[2].apps && r.restartCount()==1)
        }
        do {
            let service = FakeLoginItem(), model = LaunchAtLoginModel(service: service)
            check("login startup reads status without registering", model.state == .off && service.registerCalls == 0 && service.unregisterCalls == 0)
            model.setEnabled(true)
            check("login opt-in registers and reflects enabled", model.state == .on && model.requested && service.registerCalls == 1)
            model.setEnabled(true)
            check("login enable is idempotent", service.registerCalls == 1)
            model.setEnabled(false)
            check("login opt-out unregisters", model.state == .off && !model.requested && service.unregisterCalls == 1)
            model.setEnabled(false)
            check("login disable is idempotent", service.unregisterCalls == 1)
            service.result = .approvalNeeded; model.setEnabled(true)
            check("login requires approval does not claim enabled", model.state == .approvalNeeded && model.requested)
            model.openSettings()
            check("login settings only opens on explicit action", service.settingsCalls == 1)
            model.setEnabled(false)
            check("login pending approval can be cancelled", model.state == .off && service.unregisterCalls == 2)
            service.state = .on; model.refresh()
            check("login refresh detects externally changed setting", model.state == .on && service.registerCalls == 2)
            service.fail = true; model.setEnabled(false)
            check("failed unregister remains on and shows error", model.state == .on && model.error != nil)
            service.state = .off; model.refresh(); model.setEnabled(true)
            check("failed registration remains off and shows error", model.state == .off && model.error != nil)
            service.fail = false; service.result = .on; model.setEnabled(true)
            check("successful retry clears prior error",model.state == .on && model.error == nil)
            service.state = .unavailable; model.refresh()
            check("unavailable login status remains off",model.state == .unavailable && !model.requested)
        }
        do {
            let (c,r,_,_,_) = try make()
            let a=c.state.profiles[0], b=c.state.profiles[1]
            c.apply(a); c.apply(b); c.delete(b.id)
            await waitIdle(c)
            check("queued deleted profile cannot apply", try r.snapshot() == a.apps && !r.log().0.contains(b.apps))
        }
        do {
            let (c,r,_,_,dir)=try make()
            let a=c.state.profiles[0],b=c.state.profiles[1]
            c.apply(a)
            let journal=dir.appendingPathComponent("backup.plist.pending")
            for _ in 0..<100 {
                if FileManager.default.fileExists(atPath:journal.path) { break }
                try? await Task.sleep(for:.milliseconds(30))
            }
            check("transaction journal exists during in-flight switch",c.busy && FileManager.default.fileExists(atPath:journal.path))
            c.apply(b); await waitIdle(c)
            check("manual request arriving during active journal is queued",try r.snapshot()==b.apps && !c.recoveryPending)
        }
        do {
            let (c,r,_,_,_) = try make()
            let a=c.state.profiles[0], b=c.state.profiles[1], updated=["/System/Applications/Mail.app"]
            c.apply(a); c.apply(b); c.edit(b.id){$0.apps=updated}
            await waitIdle(c)
            check("queued edited profile resolves latest content",try r.snapshot()==updated && c.state.active == b.id)
        }
        do {
            let (c,r,s,_,_) = try make()
            let a=c.state.profiles[0],b=c.state.profiles[1]
            c.apply(a); c.setAuto(true); s.focused="2"; c.refreshSpace(); c.unbind("2"); await waitIdle(c); c.setAuto(false)
            check("unbound queued automatic intent cancelled and original restored",try r.snapshot().isEmpty && !r.log().0.contains(b.apps))
        }
        do {
            let (c,r,_,_,_) = try make()
            r.failNextExports(1); c.setAuto(true); c.refreshSpace(); await waitIdle(c)
            for _ in 0..<100 {
                if (try r.snapshot()) == c.state.profiles[0].apps && !c.busy { break }
                try? await Task.sleep(for:.milliseconds(100))
            }
            c.setAuto(false)
            check("same Space retries transient failure",try r.snapshot()==c.state.profiles[0].apps)
        }
        do {
            let (c,_,_,store,dir) = try make()
            try FileManager.default.removeItem(at:dir); try Data("blocked".utf8).write(to:dir)
            let b=c.state.profiles[1],target=c.state.profiles[2]; c.refreshDesktops(); c.bind("2",to:target.id)
            check("failed save retains binding and shows error",c.message?.hasPrefix("Mapped") != true && c.state.spaceBindings["2"]==b.id && !FileManager.default.fileExists(atPath:store.url.path))
            try FileManager.default.removeItem(at:dir)
        }
        do {
            let (_,_,_,store,_) = try make()
            let id=UUID(), p=Profile(id:id,name:"Same"), duplicate=Profile(id:id,name:"Other")
            for (name,state) in [
                ("duplicate ID",ProfileState(profiles:[p,duplicate])),
                ("duplicate name",ProfileState(profiles:[p,Profile(name:" same ")])),
                ("dangling active",ProfileState(profiles:[p],active:UUID())),
                ("dangling binding",ProfileState(profiles:[p],spaceBindings:["2":UUID()]))
            ] {
                check("reject save "+name,rejects{try store.save(state)})
                check("reject import "+name,rejects{_ = try ProfileStore.decode(JSONEncoder().encode(state))})
            }
        }
        do {
            let (c,r,_,_,_) = try make()
            let a=c.state.profiles[0],b=c.state.profiles[1], original=c.state.profiles[2]
            c.apply(a); await waitIdle(c); r.delayNextExport(); c.capture(original)
            check("capture locks switch queue",c.busy)
            c.apply(b); await waitIdle(c)
            check("capture preserved previous Dock then applied pending",try r.snapshot()==b.apps && c.state.profiles.first{$0.id==original.id}?.apps==a.apps)
        }
        do {
            let (c,r,_,_,dir) = try make()
            let a=c.state.profiles[0],b=c.state.profiles[1]
            r.simulateRollbackFailure(); c.apply(a); await waitIdle(c)
            let backup=dir.appendingPathComponent("backup.plist")
            let before=try Data(contentsOf:backup)
            check("failed rollback explicit recovery required",c.recoveryPending && c.message?.contains("recovery") == true)
            r.clearFaults(); c.apply(b); await waitIdle(c)
            check("unresolved recovery backup not overwritten",try Data(contentsOf:backup)==before && r.snapshot()==a.apps)
            let relaunched=Controller(folder:dir,engine:DockEngine(runner:r,dockutil:helper,backupURL:backup),spaces:AuditSpaces())
            check("relaunch recognizes durable interrupted transaction",relaunched.recoveryPending)
            relaunched.recover(keep:false); await waitIdle(relaunched)
            check("explicit restore verifies original layout",try r.snapshot().isEmpty && !relaunched.recoveryPending)
        }
        do {
            let (c,r,_,_,_) = try make()
            let a=c.state.profiles[0]
            r.replaceLayout(["/tmp/shortcut.webloc"])
            c.capture(a); await waitIdle(c)
            check("unsupported capture leaves profile intact",c.state.profiles[0].apps==a.apps && c.message?.hasPrefix("Saved") != true)
        }
        do {
            let (c,r,_,_,_) = try make()
            let a=c.state.profiles[0],b=c.state.profiles[1],third=c.state.profiles[2]
            c.apply(a); await waitIdle(c); r.externallyChangeAfterRestart(third.apps); c.apply(b); await waitIdle(c)
            check("external change after restart preserved",try r.snapshot()==third.apps && c.recoveryPending)
            c.recover(keep:false); await waitIdle(c)
            check("unsafe restore refuses external layout",try r.snapshot()==third.apps && c.recoveryPending)
            c.recover(keep:true); await waitIdle(c)
            check("explicit keep archives backup without writing Dock",try r.snapshot()==third.apps && !c.recoveryPending)
        }
        do {
            let (c,r,_,_,_) = try make()
            let a=c.state.profiles[0],third=c.state.profiles[2]
            r.externallyChangeAfterExport(2,entries:third.apps); c.apply(a); await waitIdle(c)
            check("external change during staging preserved",try r.snapshot()==third.apps && r.log().0.isEmpty)
        }
        do {
            let (c,r,_,store,dir)=try make()
            let second=Controller(folder:dir,engine:DockEngine(runner:r,dockutil:helper,backupURL:dir.appendingPathComponent("backup.plist")),spaces:AuditSpaces())
            c.rename(c.state.profiles[0].id,"Renamed A"); second.rename(second.state.profiles[1].id,"Renamed B")
            let onDisk=try store.load()
            check("stale second instance cannot overwrite first rename",onDisk.profiles[0].name=="Renamed A" && onDisk.profiles[1].name=="B" && second.message?.contains("another instance")==true)
        }
        do {
            let (c,_,s,_,_)=try make()
            c.refreshDesktops(); s.desktops=[1,3]; c.bind("2",to:c.state.profiles[2].id)
            check("fresh topology rejects stale picker",c.state.spaceBindings["2"]==c.state.profiles[1].id && c.message?.contains("no longer exists")==true)
            s.focused="77"; s.fullscreen=[77]; c.refreshSpace(bind:c.state.profiles[0].id)
            check("fullscreen transient Space cannot be bound",c.state.spaceBindings["77"]==nil)
        }
        do {
            let (c,r,_,_,_)=try make()
            let a=c.state.profiles[0]
            c.apply(a); await waitIdle(c); c.edit(a.id){$0.apps=["/System/Applications/Mail.app"]}
            check("editing active layout clears checkmark without applying",try c.state.active==nil && r.snapshot()==a.apps)
        }
        do {
            let (c,r,_,_,_)=try make()
            let a=c.state.profiles[0]; c.apply(a); await waitIdle(c); let before=r.restartCount()
            c.setAuto(true); c.refreshSpace(); c.apply(a); await waitIdle(c); c.setAuto(false)
            check("manual refresh retained after automatic no-op",r.restartCount()>before)
        }
        do {
            let (c,r,s,store,_)=try make()
            s.available=false; c.setAuto(true); c.refreshSpace()
            check("Space lookup pause preserves enabled preference",try c.autoSwitchPauseReason != nil && store.load().autoSwitch && r.log().0.isEmpty)
            s.available=true; s.focused="2"; c.refreshSpace(); await waitIdle(c)
            check("Space recovery follows mapping",try r.snapshot()==c.state.profiles[1].apps)
            c.setAuto(false)
        }
        do {
            let (c,r,s,_,_)=try make()
            let a=c.state.profiles[0],b=c.state.profiles[1]
            c.apply(a); c.setAuto(true); s.focused="2"; c.refreshSpace(); c.setAuto(false); await waitIdle(c)
            check("explicit off cancels pending auto",try r.snapshot()==a.apps && !r.log().0.contains(b.apps))
        }
        do {
            let (c,r,s,_,_)=try make(); c.setAuto(true); c.refreshSpace()
            for _ in 0..<50 { s.focused="2"; c.refreshSpace(); s.focused="3"; c.refreshSpace(); s.focused="1"; c.refreshSpace() }
            s.focused="3"; c.refreshSpace(); await waitIdle(c); c.setAuto(false)
            check("150 rapid changes coalesce to final layout",try r.snapshot()==c.state.profiles[2].apps && r.restartCount() <= 2)
        }
        do {
            let dir=FileManager.default.temporaryDirectory.appendingPathComponent("dock-regression-path-"+UUID().uuidString)
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            defer { try? FileManager.default.removeItem(at:dir) }
            let engine=DockEngine(dockutil:helper,backupURL:dir.appendingPathComponent("unused"))
            func bundle(_ name:String) throws -> URL {
                let url=dir.appendingPathComponent(name), contents=url.appendingPathComponent("Contents")
                try FileManager.default.createDirectory(at:contents.appendingPathComponent("MacOS"),withIntermediateDirectories:true)
                try DockEngine.encode(["CFBundleName":name,"CFBundlePackageType":"APPL","CFBundleIdentifier":"test.fixture."+UUID().uuidString,"CFBundleExecutable":"stub"]).write(to:contents.appendingPathComponent("Info.plist"))
                let stub=contents.appendingPathComponent("MacOS/stub")
                try Data("#!/bin/sh\nexit 0\n".utf8).write(to:stub)
                try FileManager.default.setAttributes([.posixPermissions:0o755],ofItemAtPath:stub.path)
                return url
            }
            let normal=try bundle("Café & Space #50% 🧪.app"), upper=try bundle("UPPER.APP"), alias=dir.appendingPathComponent("Alias.app")
            try FileManager.default.createSymbolicLink(at:alias,withDestinationURL:normal)
            for path in [normal.path,upper.path,alias.path] {
                let items=try DockItems.validate([path])
                let tiles=try engine.stage(entries:items,from:["persistent-apps":[],"persistent-others":[]],in:dir)
                check("real helper stages "+URL(fileURLWithPath:path).lastPathComponent,try DockItems.parseTiles(["persistent-apps":tiles])==items)
            }
            let implicit=try bundle("Implicit.app")
            let infoURL=implicit.appendingPathComponent("Contents/Info.plist")
            var info=try DockEngine.decode(Data(contentsOf:infoURL)); info.removeValue(forKey:"CFBundleExecutable")
            try DockEngine.encode(info).write(to:infoURL)
            try FileManager.default.moveItem(at:implicit.appendingPathComponent("Contents/MacOS/stub"),to:implicit.appendingPathComponent("Contents/MacOS/Implicit"))
            check("native app with conventional implicit executable accepted",try DockItems.validate([implicit.path]) == [implicit.path])
            let template=dir.appendingPathComponent("Web Fixture.app"), templateContents=template.appendingPathComponent("Contents")
            try FileManager.default.createDirectory(at:templateContents.appendingPathComponent("_CodeSignature"),withIntermediateDirectories:true)
            try DockEngine.encode(["CFBundlePackageType":"AAPL","CFBundleIdentifier":"com.apple.Safari.WebApp."+UUID().uuidString,"LSTemplateApplication":true,"LSTemplateApplicationParameters":["CFBundleIdentifier":"com.apple.Safari.WebApp","TemplateAppUUID":UUID().uuidString]]).write(to:templateContents.appendingPathComponent("Info.plist"))
            try Data("test fixture only".utf8).write(to:templateContents.appendingPathComponent("_CodeSignature/CodeResources"))
            check("Safari template web app structurally accepted",try DockItems.validate([template.path]) == [template.path])
            let staged=try engine.stage(entries:[template.path,implicit.path],from:["persistent-apps":[],"persistent-others":[]],in:dir)
            check("real helper stages template and implicit executable",try DockItems.parseTiles(["persistent-apps":staged]) == [template.path,implicit.path])
            try FileManager.default.removeItem(at:templateContents.appendingPathComponent("_CodeSignature/CodeResources"))
            check("incomplete template rejected",rejects{_ = try DockItems.validate([template.path])})
            let file=dir.appendingPathComponent("NotAnApp.app"), empty=dir.appendingPathComponent("Empty.app")
            try Data("not an app".utf8).write(to:file); try FileManager.default.createDirectory(at:empty,withIntermediateDirectories:true)
            check("regular .app file rejected",rejects{_ = try DockItems.validate([file.path])})
            check("empty .app directory rejected",rejects{_ = try DockItems.validate([empty.path])})
            check("symlink and original treated as duplicate",rejects{_ = try DockItems.validate([normal.path,alias.path])})
            for entries in [[],["spacer","spacer"],["/System/Applications/Notes.app","spacer","small-spacer","flex-spacer","/System/Applications/Mail.app"]] {
                let tiles=try engine.stage(entries:entries,from:["persistent-apps":[],"persistent-others":[]],in:dir)
                check("real helper stages mixed/empty layout "+String(entries.count),try DockItems.parseTiles(["persistent-apps":tiles])==entries)
            }
        }
        check("read-only installer launch requires copying to Applications",InstallationPolicy.requiresInstallation(path:"/Volumes/Dock Switcher/Dock Switcher Swift.app",readOnly:true))
        check("writable Applications copy allowed",!InstallationPolicy.requiresInstallation(path:"/Applications/Dock Switcher Swift.app",readOnly:false))
        check("writable development build allowed",!InstallationPolicy.requiresInstallation(path:"/tmp/dist/Dock Switcher Swift.app",readOnly:false))
        check("translocated installer launch requires installation",InstallationPolicy.requiresInstallation(path:"/private/var/folders/test/AppTranslocation/id/d/Dock Switcher Swift.app",readOnly:nil))
        // A tester left Desktop 1 unassigned, switched to Desktop 2, then
        // returned. Original and rolling previous snapshots must be distinct.
        do {
            let (c,r,space,_,dir)=try make()
            let original=["/System/Applications/Mail.app","/System/Applications/Messages.app"]
            r.replaceLayout(original); c.unbind("1")
            c.setAuto(true); c.refreshSpace()
            check("unassigned initial desktop stays unchanged",try r.snapshot()==original && r.restartCount()==0)
            space.focused="2"; c.refreshSpace(); await waitIdle(c)
            let baseline=dir.appendingPathComponent("original-dock.plist")
            let saved=try Data(contentsOf:baseline)
            check("first switch preserves immutable original",try DockItems.parseTiles(DockEngine.decode(saved))==original)
            check("assigned desktop applies intended profile",try r.snapshot()==c.state.profiles[1].apps)
            space.focused="1"; c.refreshSpace(); await waitIdle(c)
            check("return to unassigned desktop restores original",try r.snapshot()==original && c.state.active==nil)
            space.focused="3"; c.refreshSpace(); await waitIdle(c)
            space.focused="1"; c.refreshSpace(); await waitIdle(c)
            check("multiple switches cannot overwrite original",try Data(contentsOf:baseline)==saved && r.snapshot()==original)
            c.setAuto(false); c.apply(c.state.profiles[1]); await waitIdle(c)
            c.restoreSavedDock(); await waitIdle(c)
            check("one-click original restoration after successful switch",try r.snapshot()==original && !c.state.autoSwitch)
        }
        do {
            let (c,r,_,_,dir)=try make()
            let prior=["/System/Applications/Mail.app"]
            let current=["/System/Applications/Calendar.app"]
            let backup=dir.appendingPathComponent("backup.plist")
            let bytes=try DockEngine.encode(["persistent-apps":FakeDock.synthetic(prior)])
            try bytes.write(to:backup); r.replaceLayout(current)
            c.apply(c.state.profiles[0]); await waitIdle(c)
            check("older installation pauses switches without confirmed original",try r.snapshot()==current && Data(contentsOf:backup)==bytes && !FileManager.default.fileExists(atPath:dir.appendingPathComponent("original-dock.plist").path))
            c.restoreSavedDock(previous:true); await waitIdle(c)
            check("explicit previous restore after completed switch",try r.snapshot()==prior && !c.state.autoSwitch)
            let archives=try FileManager.default.contentsOfDirectory(atPath:dir.path).filter{$0.hasPrefix("previous-recovery-")}
            check("previous restoration preserves old backup",archives.count==1 && (try? Data(contentsOf:dir.appendingPathComponent(archives.first ?? "missing")))==bytes)
            c.saveOriginalDock(); await waitIdle(c)
            check("explicit upgrade baseline saved from restored current Dock",c.originalAvailable)
            c.apply(c.state.profiles[0]); await waitIdle(c)
            c.restoreSavedDock(); await waitIdle(c)
            check("upgraded installation can restore chosen baseline",try r.snapshot()==prior)
        }
        do {
            let (c,r,_,_,dir)=try make()
            let original=dir.appendingPathComponent("original-dock.plist")
            try Data("bad backup".utf8).write(to:original)
            c.apply(c.state.profiles[0]); await waitIdle(c)
            check("corrupt original snapshot never permits preference write",try r.log().0.isEmpty && Data(contentsOf:original)==Data("bad backup".utf8))
        }
        print("Executed \(checked) regression checks; \(failures.count) failures")
        if !failures.isEmpty { exit(1) }
    }
}
