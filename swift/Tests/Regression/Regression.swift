import Foundation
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

@main struct Audit {
    static let helper = ProcessInfo.processInfo.environment["AUDIT_HELPER"]!
    @MainActor static func make(auto: Bool = false, bindings: Bool = true) throws -> (Controller, FakeDock, AuditSpaces, ProfileStore, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dock-audit-"+UUID().uuidString)
        let store = ProfileStore(url:dir.appendingPathComponent("profiles.json"))
        var s = ProfileState(profiles:[Profile(name:"A",apps:["/System/Applications/Notes.app"]),Profile(name:"B",apps:["/System/Applications/Calendar.app"]),Profile(name:"C",apps:["/System/Applications/Reminders.app"])],autoSwitch:auto)
        s.legacyBindingsImported = true
        if bindings { s.spaceBindings = ["1":s.profiles[0].id,"2":s.profiles[1].id,"3":s.profiles[2].id] }
        try store.save(s)
        let fake = FakeDock(helper:helper), space = AuditSpaces()
        let e = DockEngine(runner:fake,dockutil:helper,backupURL:dir.appendingPathComponent("backup.plist"))
        return (Controller(folder:dir,engine:e,spaces:space),fake,space,store,dir)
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
            check("unbound queued automatic intent cancelled",try r.snapshot()==a.apps && !r.log().0.contains(b.apps))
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
        print("Executed \(checked) regression checks; \(failures.count) failures")
        if !failures.isEmpty { exit(1) }
    }
}
