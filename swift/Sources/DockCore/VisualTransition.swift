import AppKit
import CoreGraphics
import Foundation

// Read system overlay geometry only. No screen capture, window titles, event
// taps, accessibility permissions, synthetic input, or private gesture APIs.
public enum VisualTransitionState: Equatable, Sendable { case clear, busy, unavailable }
public protocol VisualTransitionReading: Sendable {
    func currentState() -> VisualTransitionState
}
public struct ClearVisualTransition: VisualTransitionReading {
    public init() {}
    public func currentState() -> VisualTransitionState { .clear }
}
public struct SystemOverlay: Sendable {
    public let owner: String
    public let layer: Int
    public let bounds: CGRect
    public init(owner: String, layer: Int, bounds: CGRect) {
        self.owner = owner; self.layer = layer; self.bounds = bounds
    }
}
public struct SystemVisualTransition: VisualTransitionReading {
    public init() {}
    public func currentState() -> VisualTransitionState {
        guard let raw = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return .unavailable }
        var displayCount: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &displayCount) == .success, displayCount > 0 else { return .unavailable }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        guard CGGetActiveDisplayList(displayCount, &ids, &displayCount) == .success else { return .unavailable }
        let displays = ids.prefix(Int(displayCount)).map(CGDisplayBounds)
        var marks:[SystemOverlay] = []
        var ownerCache:[pid_t: String] = [:]
        for entry in raw {
            guard let pid = (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value else { continue }
            let owner = ownerCache[pid] ?? (NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? "")
            ownerCache[pid] = owner
            guard owner == "com.apple.dock" || owner == "com.apple.WindowManager",
                let layer = (entry[kCGWindowLayer as String] as? NSNumber)?.intValue,
                let bounds = entry[kCGWindowBounds as String] as? [String: Any],
                let x = (bounds["X"] as? NSNumber)?.doubleValue, let y = (bounds["Y"] as? NSNumber)?.doubleValue,
                let width = (bounds["Width"] as? NSNumber)?.doubleValue, let height = (bounds["Height"] as? NSNumber)?.doubleValue,
                width > 0, height > 0 else { continue }
            marks.append(SystemOverlay(owner: owner, layer: layer, bounds: CGRect(x:x,y:y,width:width,height:height)))
        }
        return Self.classify(marks, displays: displays, modern: ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27)
    }
    // Conservative heuristics, calibrated on macOS 27: the spaces strip (14)
    // appears before the full-screen overview (19). Earlier systems use Dock.
    // Unknown geometry pauses switching rather than assuming safety.
    public static func classify(_ marks: [SystemOverlay], displays: [CGRect], modern: Bool) -> VisualTransitionState {
        guard !marks.isEmpty, !displays.isEmpty else { return .unavailable }
        func covers(_ rect: CGRect, _ screen: CGRect) -> Bool {
            let part = rect.intersection(screen)
            return !part.isNull && part.width >= screen.width*0.85 && part.height >= screen.height*0.85
        }
        func isTopStrip(_ rect: CGRect, _ screen: CGRect) -> Bool {
            let part = rect.intersection(screen)
            return !part.isNull && part.width >= screen.width*0.7 && part.height >= 20 && part.height <= screen.height*0.45 && abs(rect.minY-screen.minY) <= 50
        }
        let wm = marks.filter { $0.owner == "com.apple.WindowManager" }
        if wm.contains(where: { mark in displays.contains { screen in
            (mark.layer == 19 && covers(mark.bounds,screen)) || (mark.layer == 14 && isTopStrip(mark.bounds,screen))
        } }) { return .busy }
        let dock = marks.filter { $0.owner == "com.apple.dock" }
        if dock.contains(where: { mark in (27...29).contains(mark.layer) && displays.contains { covers(mark.bounds,$0) } }) { return .busy }
        if !modern {
            if dock.contains(where: { mark in mark.layer == 18 && displays.contains { covers(mark.bounds,$0) } }) { return .busy }
            if dock.contains(where: { mark in mark.layer == 20 && displays.contains { covers(mark.bounds,$0) } }) &&
               dock.contains(where: { $0.layer <= 18 }) { return .busy }
        }
        return .clear
    }
}
// A generation invalidates a prepared transaction while the controller observes
// a new desktop, overlay, topology or toggle. Detached work checks it again.
public final class TransitionGeneration: @unchecked Sendable {
    private let lock = NSLock()
    private var value: UInt64 = 0
    public init() {}
    @discardableResult public func invalidate() -> UInt64 { lock.lock(); defer { lock.unlock() }; value &+= 1; return value }
    public func current() -> UInt64 { lock.lock(); defer { lock.unlock() }; return value }
    public func matches(_ token: UInt64) -> Bool { current() == token }
}
public struct DesktopSettling: Sendable {
    private var key: String?
    private var since: TimeInterval = 0
    public init() {}
    public mutating func reset() { key = nil; since = 0 }
    public mutating func observe(_ space: String, now: TimeInterval, interval: TimeInterval) -> (changed: Bool, ready: Bool) {
        if key != space { key = space; since = now; return (true, interval <= 0) }
        return (false, now-since >= interval)
    }
}
public struct DockSwitchDeferred: LocalizedError, Sendable {
    public init() {}
    public var errorDescription: String? { "Dock refresh deferred while the desktop is moving." }
}
