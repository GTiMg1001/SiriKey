import Foundation
import CoreGraphics

// Sample modifier flags and event counters, never a keyboard event or typed character.
struct Snapshot {
    let time: Double
    let side: UInt8     // 0: up, 1: left, 2: right, 3: both, 4: no device-side bit
    let interrupted: Bool
    let count: UInt32
    static func current() -> Self {
        let session = CGEventSourceStateID.combinedSessionState
        let state = CGEventSource.flagsState(session)
        let command = state.contains(.maskCommand)
        let code = UInt8((state.rawValue & 0x18) >> 3) // NX_DEVICELCMDKEYMASK / NX_DEVICERCMDKEYMASK
        let conflict = !state.intersection([.maskControl, .maskShift, .maskAlternate, .maskSecondaryFn, .maskHelp]).isEmpty
        let count = CGEventSource.counterForEventType(session, eventType:.keyDown)
            &+ CGEventSource.counterForEventType(session, eventType:.leftMouseDown)
            &+ CGEventSource.counterForEventType(session, eventType:.rightMouseDown)
            &+ CGEventSource.counterForEventType(session, eventType:.otherMouseDown)
            &+ CGEventSource.counterForEventType(session, eventType:.scrollWheel)
        return Self(time: ProcessInfo.processInfo.systemUptime, side: command ? (code == 0 ? 4 : code) : 0,
                    interrupted: conflict, count: count)
    }
}
struct DoubleTap {
    var gap = 0.42
    private var last: Snapshot?
    private var start: Double?
    private var tap: (time: Double, side: UInt8)?
    private var blockedUntil: Double = 0
    init(gap: Double = 0.42) { self.gap = gap }
    mutating func sample(_ s: Snapshot) -> Bool {
        defer { last = s }
        guard let p = last else { return false }
        guard s.time >= p.time, s.time - p.time <= 0.85, s.time >= blockedUntil,
              !s.interrupted, !p.interrupted, p.count == s.count, s.side != 3 else {
            tap = nil
            start = nil
            return false
        }
        if p.side == s.side { return false }
        if s.side != 0 {
            guard p.side == 0 else { tap = nil; start = nil; return false }
            start = s.time
            return false
        }
        defer { start = nil }
        guard let down = start, s.time - down <= 0.33 else { tap = nil; return false }
        if let prev = tap, down - prev.time <= gap, prev.side == p.side {
            tap = nil
            blockedUntil = s.time + 0.32
            return true
        }
        tap = (s.time, p.side)
        return false
    }
}
