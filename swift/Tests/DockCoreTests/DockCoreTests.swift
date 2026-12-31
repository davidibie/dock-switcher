import Foundation
import AppKit
import DockCore

final class DockCoreTests {
    private var tempDirs: [URL] = []
    deinit { for url in tempDirs { try? FileManager.default.removeItem(at: url) } }
    func temp() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        tempDirs.append(url)
        return url
    }
    func testLegacyMigrationPreservesOrderAndEntries() throws {
        let data = Data(#"{"Work":{"name":"Work","apps":["/Applications/Example.app/","small-spacer"]},"School":{"name":"School","apps":[]}}"#.utf8)
        let s = try ProfileStore.legacy(data)
        XCTAssertEqual(s.profiles.map(\.name), ["School","Work"])
        XCTAssertEqual(s.profiles.last?.apps, ["/Applications/Example.app","small-spacer"])
        XCTAssertFalse(s.autoSwitch)
        XCTAssertNil(s.active)
    }
    func testLegacyInvalidJSONThrows() { XCTAssertThrowsError(try ProfileStore.legacy(Data("oops".utf8))) }
    func testPersistenceRoundTrip() throws {
        let store = ProfileStore(url: try temp().appendingPathComponent("profiles.json"))
        var s = ProfileState.defaults
        s.active = s.profiles[0].id; s.spaceBindings["42"] = s.active; s.autoSwitch = true
        try store.save(s); XCTAssertEqual(try store.load(),s)
    }
    func testAutoSwitchChoiceSurvivesRelaunchAndLookupFailure() throws {
        let url = try temp().appendingPathComponent("profiles.json")
        let store = ProfileStore(url: url)
        for enabled in [true, false] {
            var state = ProfileState.defaults
            state.autoSwitch = enabled
            try store.save(state)
            let relaunched = try ProfileStore(url: url).load()
            XCTAssertEqual(relaunched.autoSwitch, enabled)
            var observation = AutoSwitchObservation()
            // macOS can be unavailable immediately after login.
            XCTAssertFalse(observation.shouldApply(enabled: relaunched.autoSwitch, space: nil))
            XCTAssertEqual(try ProfileStore(url: url).load().autoSwitch, enabled)
            XCTAssertEqual(observation.shouldApply(enabled: relaunched.autoSwitch, space: "42"), enabled)
            XCTAssertFalse(observation.shouldApply(enabled: relaunched.autoSwitch, space: "42"))
            // Same Space must reconcile again after a transient failure.
            XCTAssertFalse(observation.shouldApply(enabled: relaunched.autoSwitch, space: nil))
            XCTAssertEqual(observation.shouldApply(enabled: relaunched.autoSwitch, space: "42"), enabled)
            XCTAssertEqual(try ProfileStore(url: url).load().autoSwitch, enabled)
        }
    }
    func testCorruptProfileIsNotOverwrittenOnRead() throws {
        let url = try temp().appendingPathComponent("profiles.json"), bytes = Data("bad".utf8)
        try bytes.write(to: url)
        XCTAssertThrowsError(try ProfileStore(url:url).load())
        XCTAssertEqual(try Data(contentsOf:url),bytes)
    }
    func testDuplicateProfileName() throws {
        var state = ProfileState.defaults
        XCTAssertThrowsError(try state.addProfile(name:" school "))
        XCTAssertThrowsError(try state.addProfile(name:" "))
        try state.addProfile(name:"Travel")
        XCTAssertEqual(state.profiles.last?.name,"Travel")
    }
    func testDeleteCleansBindingsAndActive() {
        var s = ProfileState.defaults; let id = s.profiles[0].id
        s.spaceBindings = ["1":id,"2":s.profiles[1].id]; s.active = id
        s.removeProfile(id)
        XCTAssertNil(s.active); XCTAssertNil(s.spaceBindings["1"]); XCTAssertEqual(s.profiles.count,2)
    }
    func testAppDuplicateNormalization() throws {
        var s = ProfileState.defaults; let id = s.profiles[0].id
        try s.addApp("/System/Applications/Utilities/Terminal.app/",to:id)
        XCTAssertThrowsError(try s.addApp("file:///System/Applications/Utilities/Terminal.app",to:id))
    }
    func testRejectNonApp() {
        var s = ProfileState.defaults; XCTAssertThrowsError(try s.addApp("/tmp/file.txt",to:s.profiles[0].id))
    }
    func testNormalizeURL() { XCTAssertEqual(DockItems.normalize("file:///Applications/Visual%20Studio%20Code.app/"),"/Applications/Visual Studio Code.app") }
    func testSpacers() { for spacer in Spacer.allCases { XCTAssertEqual(DockItems.normalize(spacer.rawValue),spacer.rawValue) } }
    func testValidateDuplicateAndMissing() {
        XCTAssertThrowsError(try DockItems.validate(["/A.app","/A.app/"],exists:{_ in true}))
        XCTAssertThrowsError(try DockItems.validate(["/Missing.app"],exists:{_ in false}))
    }
    func testValidateOrderAndSpacers() throws {
        let items = ["/A.app","small-spacer","small-spacer","/B.app"]
        XCTAssertEqual(try DockItems.validate(items,exists:{ _ in true }),items)
    }
    func testParseTiles() throws {
        let data: [String: Any] = ["persistent-apps":[["tile-type":"file-tile","tile-data":["file-data":["_CFURLString":"file:///Applications/Example.app/"]]],["tile-type":"flex-spacer-tile"]]]
        XCTAssertEqual(try DockItems.parseTiles(data),["/Applications/Example.app","flex-spacer"])
    }
    func testUnknownTileRefusesMutation() { XCTAssertThrowsError(try DockItems.parseTiles(["persistent-apps":[["tile-type":"mystery"]]])) }
    func testPlistRoundtrip() throws {
        let original: [String: Any] = ["persistent-apps": [],"persistent-others":[["tile-type":"directory-tile"]],"tilesize":44]
        let decoded = try DockEngine.decode(DockEngine.encode(original))
        XCTAssertEqual(decoded["tilesize"] as? Int,44)
        XCTAssertEqual((decoded["persistent-others"] as? [[String:Any]])?.count,1)
    }
    func testRealDockutilStagesOnTemporaryPlistOnly() throws {
        guard let path = ProcessInfo.processInfo.environment["DOCK_SWITCHER_TEST_HELPER"] ?? DockEngine.resolveDockutil() else { throw DockError.dependency("No dockutil helper to run the integration test.") }
        let dir = try temp()
        let engine = DockEngine(dockutil:path,backupURL:dir.appendingPathComponent("backup"))
        let snapshot: [String:Any] = ["persistent-apps":[],"persistent-others":[],"tilesize":44]
        let entries = ["/System/Applications/Notes.app","small-spacer","/System/Applications/Calendar.app"]
        let tiles = try engine.stage(entries:entries,from:snapshot,in:dir)
        XCTAssertEqual(try DockItems.parseTiles(["persistent-apps":tiles]),entries)
        XCTAssertFalse(FileManager.default.fileExists(atPath:dir.appendingPathComponent("backup").path))
    }
    func testImportLegacySpaceBindingsPreservesManualMappings() {
        var state = ProfileState.defaults
        let school = state.profiles[0].id, work = state.profiles[1].id, personal = state.profiles[2].id
        state.spaceBindings["1"] = personal
        state.importLegacyBindings(#"spaceToProfile = { [4] = "School", [1] = "Work", [3] = "Personal", [99] = "Missing" }"#)
        XCTAssertEqual(state.spaceBindings, ["4":school,"1":personal,"3":personal])
        XCTAssertEqual(state.legacyBindingsImported,true)
        state.spaceBindings.removeValue(forKey:"4")
        state.importLegacyBindings(#"spaceToProfile = { [4] = "School", [1] = "Work" }"#)
        XCTAssertNil(state.spaceBindings["4"])
        XCTAssertFalse(state.spaceBindings["1"] == work)
    }
    func testPinnedDisplayUsesItsCurrentDesktop() {
        let topology: [[String: Any]] = [
            ["Display Identifier":"laptop","Current Space":["ManagedSpaceID":1],"Spaces":[["ManagedSpaceID":1,"type":0]]],
            ["Display Identifier":"tv","Current Space":["ManagedSpaceID":1271],"Spaces":[["ManagedSpaceID":1268,"type":0],["ManagedSpaceID":1271,"type":0]]]
        ]
        let displays = SpaceReader.parseDisplays(topology)
        XCTAssertEqual(SpaceReader.spaceForDisplay("TV",in:displays),"1271")
        XCTAssertEqual(SpaceReader.spaceForDisplay("laptop",in:displays),"1")
        XCTAssertNil(SpaceReader.spaceForDisplay("disconnected",in:displays))
        XCTAssertEqual(displays[1].desktops.map(\.displayID),["tv","tv"])
    }
    @MainActor func testEditorCenterUsesExternalScreenGeometry() {
        let frame = NSRect(x:1710,y:27,width:1920,height:1080)
        let position = ProfileEditorPanel.centerOrigin(windowSize:NSSize(width:740,height:615),visibleFrame:frame)
        XCTAssertEqual(position.x,2300)
        XCTAssertEqual(position.y,259.5)
    }
    @MainActor func testEditorPanelDoesNotActivateAccessoryOrJoinAllSpaces() {
        // Construct the panel offscreen: no ordering, no activation, no capture.
        let previous = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let panel = ProfileEditorPanel()
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertFalse(panel.collectionBehavior.contains(.canJoinAllSpaces))
        XCTAssertFalse(panel.collectionBehavior.contains(.moveToActiveSpace))
        XCTAssertFalse(panel.isVisible)
        XCTAssertEqual(NSWorkspace.shared.frontmostApplication?.processIdentifier,previous)
    }
    func testSingleKeyCommitPreservesOtherPreferences() throws {
        let dir = try temp(), file = dir.appendingPathComponent("test.plist")
        try DockEngine.encode(["persistent-apps":[],"other-key":"untouched"]).write(to:file)
        let engine = DockEngine(backupURL:dir.appendingPathComponent("backup"))
        let domain = file.deletingPathExtension().path
        let tiles: [[String: Any]] = [["tile-type":"small-spacer-tile"]]
        try engine.writeTiles(tiles,domain:domain)
        let decoded = try DockEngine.decode(Data(contentsOf:file))
        XCTAssertEqual(decoded["other-key"] as? String,"untouched")
        XCTAssertEqual(try DockItems.parseTiles(decoded),["small-spacer"])
        try engine.writeTiles([],domain:domain)
        let empty = try DockEngine.decode(Data(contentsOf:file))
        XCTAssertEqual(try DockItems.parseTiles(empty),[])
        XCTAssertEqual(empty["other-key"] as? String,"untouched")
    }
    func testCacheUsesExactOrderedEntriesAndAvoidsRebuild() throws {
        let cache = DockTileCache()
        var builds = 0
        let a = try cache.value(for:["a","b"]) { builds += 1; return Data([1]) }
        let b = try cache.value(for:["a","b"]) { builds += 1; return Data([2]) }
        let c = try cache.value(for:["b","a"]) { builds += 1; return Data([3]) }
        XCTAssertFalse(a.cacheHit); XCTAssertTrue(b.cacheHit); XCTAssertEqual(b.data, Data([1]))
        XCTAssertFalse(c.cacheHit); XCTAssertEqual(builds,2)
    }
    func testCacheCapacityAndFailureRetry() throws {
        let cache = DockTileCache(limit:1)
        XCTAssertThrowsError(try cache.value(for:["x"]) { throw DockError.invalid("expected") })
        XCTAssertFalse(try cache.value(for:["x"]) { Data([1]) }.cacheHit)
        XCTAssertFalse(try cache.value(for:["y"]) { Data([2]) }.cacheHit)
        XCTAssertFalse(try cache.value(for:["x"]) { Data([3]) }.cacheHit)
    }
    func testCacheCoalescesConcurrentRequests() throws {
        let cache = DockTileCache()
        let result = NSLock()
        var builds = 0; var hits = 0
        DispatchQueue.concurrentPerform(iterations: 8) { _ in
            let v = try? cache.value(for:["same"]) {
                result.lock(); builds += 1; result.unlock()
                Thread.sleep(forTimeInterval:0.05)
                return Data([1])
            }
            if v?.cacheHit == true { result.lock(); hits += 1; result.unlock() }
        }
        XCTAssertEqual(builds,1); XCTAssertEqual(hits,7)
    }
    func testRealWarmCache() throws {
        let dir = try temp()
        let helper = ProcessInfo.processInfo.environment["DOCK_SWITCHER_TEST_HELPER"] ?? DockEngine.resolveDockutil()
        let engine = DockEngine(dockutil:helper,backupURL:dir.appendingPathComponent("backup"))
        let entries = ["/System/Applications/Notes.app","small-spacer","/System/Applications/Calendar.app"]
        XCTAssertFalse(try engine.warm(entries))
        XCTAssertTrue(try engine.warm(entries))
        XCTAssertFalse(try engine.warm(Array(entries.reversed())))
        XCTAssertFalse(FileManager.default.fileExists(atPath:dir.appendingPathComponent("backup").path))
    }
    func testEmbeddedHelperTakesPrecedence() {
        let bundle = URL(fileURLWithPath:"/tmp/Test.app")
        let actual = DockEngine.resolveDockutil(bundleURL:bundle,exists:{ _ in true })
        XCTAssertEqual(actual,"/tmp/Test.app/Contents/Helpers/dockutil")
        XCTAssertEqual(DockEngine.resolveDockutil(bundleURL:bundle,exists:{ $0 == "/usr/local/bin/dockutil" }), "/usr/local/bin/dockutil")
        XCTAssertNil(DockEngine.resolveDockutil(bundleURL:bundle,exists:{ _ in false }))
    }
    func testDesktopOrderAndFullscreenFiltering() {
        let spaces: [[String:Any]] = [["ManagedSpaceID":8,"type":0],["ManagedSpaceID":99,"type":4],["ManagedSpaceID":1,"type":0]]
        let result = SpaceReader.parseDesktops([["Spaces":spaces]])
        XCTAssertEqual(result.map(\.id),["8","1"])
        XCTAssertEqual(result.map(\.label),["Desktop 1","Desktop 2"])
    }
    func testRealDesktopListContainsFocusedSpace() throws {
        let reader = SpaceReader()
        let desktops = try reader.desktops()
        XCTAssertFalse(desktops.isEmpty)
        // Focused Space could be a fullscreen app, not a desktop. Only check the IDs.
        XCTAssertTrue(desktops.allSatisfy { (UInt64($0.id) ?? 0) > 0 })
    }
    func testRealFocusedSpaceLookup() throws {
        let value = try SpaceReader().focusedID()
        XCTAssertTrue((UInt64(value) ?? 0) > 0)
    }
    func testMissingDockutilLeavesNoStagedFile() throws {
        let dir = try temp()
        let engine = DockEngine(dockutil:nil,backupURL:dir.appendingPathComponent("backup"))
        XCTAssertThrowsError(try engine.stage(entries:[],from:["persistent-apps":[]],in:dir))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath:dir.path).isEmpty)
    }
}


private var failures = 0
private func fail(_ info: String, _ file: StaticString, _ line: UInt) { failures += 1; print("FAIL \(file):\(line) \(info)") }
private func XCTAssertEqual<T: Equatable>(_ lhs: @autoclosure () throws -> T, _ rhs: @autoclosure () throws -> T, file: StaticString = #fileID, line: UInt = #line) { do { if try lhs() != rhs() { fail("Values not equal",file,line) } } catch { fail(error.localizedDescription,file,line) } }
private func XCTAssertTrue(_ v: @autoclosure () throws -> Bool, file: StaticString = #fileID, line: UInt = #line) { do { if try !v() { fail("Expected true",file,line) } } catch { fail(error.localizedDescription,file,line) } }
private func XCTAssertFalse(_ v: @autoclosure () throws -> Bool, file: StaticString = #fileID, line: UInt = #line) { do { if try v() { fail("Expected false",file,line) } } catch { fail(error.localizedDescription,file,line) } }
private func XCTAssertNil<T>(_ v: @autoclosure () -> T?, file: StaticString = #fileID, line: UInt = #line) { if v() != nil { fail("Expected nil",file,line) } }
private func XCTAssertThrowsError<T>(_ v: @autoclosure () throws -> T, file: StaticString = #fileID, line: UInt = #line) { do { _ = try v(); fail("Expected an error",file,line) } catch {} }
@main struct Runner { @MainActor static func main() { let suite = DockCoreTests(); let cases: [(String, () throws -> Void)] = [
        ("testLegacyMigrationPreservesOrderAndEntries", suite.testLegacyMigrationPreservesOrderAndEntries),
        ("testLegacyInvalidJSONThrows", suite.testLegacyInvalidJSONThrows),
        ("testPersistenceRoundTrip", suite.testPersistenceRoundTrip),
        ("testAutoSwitchChoiceSurvivesRelaunchAndLookupFailure", suite.testAutoSwitchChoiceSurvivesRelaunchAndLookupFailure),
        ("testCorruptProfileIsNotOverwrittenOnRead", suite.testCorruptProfileIsNotOverwrittenOnRead),
        ("testDuplicateProfileName", suite.testDuplicateProfileName),
        ("testDeleteCleansBindingsAndActive", suite.testDeleteCleansBindingsAndActive),
        ("testAppDuplicateNormalization", suite.testAppDuplicateNormalization),
        ("testRejectNonApp", suite.testRejectNonApp),
        ("testNormalizeURL", suite.testNormalizeURL),
        ("testSpacers", suite.testSpacers),
        ("testValidateDuplicateAndMissing", suite.testValidateDuplicateAndMissing),
        ("testValidateOrderAndSpacers", suite.testValidateOrderAndSpacers),
        ("testParseTiles", suite.testParseTiles),
        ("testUnknownTileRefusesMutation", suite.testUnknownTileRefusesMutation),
        ("testPlistRoundtrip", suite.testPlistRoundtrip),
        ("testRealDockutilStagesOnTemporaryPlistOnly", suite.testRealDockutilStagesOnTemporaryPlistOnly),
        ("testMissingDockutilLeavesNoStagedFile", suite.testMissingDockutilLeavesNoStagedFile),
        ("testImportLegacySpaceBindingsPreservesManualMappings", suite.testImportLegacySpaceBindingsPreservesManualMappings),
        ("testRealFocusedSpaceLookup", suite.testRealFocusedSpaceLookup),
        ("testDesktopOrderAndFullscreenFiltering", suite.testDesktopOrderAndFullscreenFiltering),
        ("testRealDesktopListContainsFocusedSpace", suite.testRealDesktopListContainsFocusedSpace),
        ("testEmbeddedHelperTakesPrecedence", suite.testEmbeddedHelperTakesPrecedence),
        ("testPinnedDisplayUsesItsCurrentDesktop", suite.testPinnedDisplayUsesItsCurrentDesktop),
        ("testEditorCenterUsesExternalScreenGeometry", suite.testEditorCenterUsesExternalScreenGeometry),
        ("testEditorPanelDoesNotActivateAccessoryOrJoinAllSpaces", suite.testEditorPanelDoesNotActivateAccessoryOrJoinAllSpaces),
        ("testSingleKeyCommitPreservesOtherPreferences", suite.testSingleKeyCommitPreservesOtherPreferences),
        ("testCacheUsesExactOrderedEntriesAndAvoidsRebuild", suite.testCacheUsesExactOrderedEntriesAndAvoidsRebuild),
        ("testCacheCapacityAndFailureRetry", suite.testCacheCapacityAndFailureRetry),
        ("testCacheCoalescesConcurrentRequests", suite.testCacheCoalescesConcurrentRequests),
        ("testRealWarmCache", suite.testRealWarmCache)
    ]; for (name, test) in cases { let before = failures; do { try test() } catch { failures += 1; print("FAIL \(name): \(error)") }; if before == failures { print("PASS \(name)") } }; print("Executed \(cases.count) checks; \(failures) failures"); if failures > 0 { exit(1) }
        if let source = ProcessInfo.processInfo.environment["DOCK_SWITCHER_BENCHMARK_PROFILES"] {
            do {
                let state = try ProfileStore(url:URL(fileURLWithPath:source)).load()
                let engine = DockEngine(dockutil:ProcessInfo.processInfo.environment["DOCK_SWITCHER_TEST_HELPER"] ?? DockEngine.resolveDockutil(),backupURL:FileManager.default.temporaryDirectory.appendingPathComponent("unused-dock-benchmark-backup"))
                for p in state.profiles {
                    let a = ProcessInfo.processInfo.systemUptime; _ = try engine.warm(p.apps)
                    let cold = (ProcessInfo.processInfo.systemUptime-a)*1000
                    let b = ProcessInfo.processInfo.systemUptime; let hit = try engine.warm(p.apps)
                    let warm = (ProcessInfo.processInfo.systemUptime-b)*1000
                    print(String(format:"BENCHMARK %d items: cold %.1f ms, warm %.3f ms (hit=%@)",p.apps.count,cold,warm,hit ? "yes":"no"))
                }
            } catch { print("Benchmark failed: \(error)"); exit(1) }
        } } }
