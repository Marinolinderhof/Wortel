import AppKit

/// Space held while a stroke is drawn carries the stroke instead of
/// drawing it on: the box keeps its size, the arrow its length and angle,
/// the pen's line its shape, and they go where the pointer goes. Let go
/// of Space and the drawing goes on from there, as in a design tool, where
/// a shape is put in place without starting it again.
///
/// The keyboard is the note's while marking up (`mouseDown` gives it
/// back), so Space is heard ahead of it: held during a press, it is not a
/// space in the note, nor a scroll of the page under the layer. It is
/// heard until it comes up, even past the mouse-up: a key held a moment
/// longer than the button repeats, and each repeat would type a space.
///
/// Only a Space that went down during the press carries. One still down
/// from the press before, or held before this press began, is the layer's
/// from its first repeat in the press until it comes up (its repeats are
/// not typed) but carries nothing: the press draws. Its first space, typed
/// before the press, stays in the note.
extension MarkupOverlayView {
    /// The press ended: nothing is carried, and the keys are not heard
    /// past the Space that is still down, if one is.
    func pressEnded() {
        carryingStroke = false
        carryBase = nil
        pressPointer = nil
        if !spaceDown { stopHearingSpace() }
    }

    /// From a press's start, and only from there: a window that lost the
    /// keyboard mid-press has let it go for good.
    func startHearingSpace() {
        guard spaceMonitor == nil else { return }
        spaceMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            self?.heard(event) ?? event
        }
        // The key comes up in whatever window has the keyboard then: a Space
        // that went down here and a window lost since would never be let go.
        spaceResign = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification,
                                                             object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stopHearingSpace() }
        }
    }

    func stopHearingSpace() {
        if let spaceMonitor { NSEvent.removeMonitor(spaceMonitor) }
        if let spaceResign { NotificationCenter.default.removeObserver(spaceResign) }
        spaceMonitor = nil
        spaceResign = nil
        spaceDown = false
        carryingStroke = false
        carryBase = nil
    }

    /// A key while a press is on, or while the Space that was held in one
    /// is still down: nil when it was Space and is taken here. Anything
    /// else goes on its way.
    func heard(_ event: NSEvent) -> NSEvent? { hear(event) }

    /// Whether the note is being handed a Space the layer took. Returning
    /// nil from the monitor keeps the key from the note's `keyDown`, but the
    /// text input system has the key too and inserts its space all the same
    /// (measured 2026-12-01: one space in the note per press and repeat,
    /// each with the taken Space as the current event), so the note asks.
    /// The monitor runs before the key is dispatched, so while a Space it
    /// took is down, a Space keyDown being handled is that one: no events
    /// are matched by their timestamps, which the input system's copy of
    /// the event rounds.
    func took(_ event: NSEvent) -> Bool {
        spaceDown && event.type == .keyDown && event.keyCode == Self.spaceKey
            && event.modifierFlags.isDisjoint(with: Self.systemsModifiers)
    }

    /// ⌘Space, ⌃Space, ⌥Space and Globe+Space are the system's.
    private static let systemsModifiers: NSEvent.ModifierFlags = [.command, .control, .option, .function]

    private func hear(_ event: NSEvent) -> NSEvent? {
        guard event.keyCode == Self.spaceKey, event.window === window else { return event }
        switch event.type {
        case .keyDown where event.isARepeat:
            guard event.modifierFlags.isDisjoint(with: Self.systemsModifiers) else { return event }
            // A Space held from before the press: taken from here, so the
            // press types no row of spaces, but it carries nothing.
            if !spaceDown, press != nil { spaceDown = true }
            return spaceDown ? nil : event
        case .keyDown:
            guard event.modifierFlags.isDisjoint(with: Self.systemsModifiers) else { return event }
            // A Space going down is a new key: one still thought down was
            // let go where this layer could not see it.
            spaceDown = false
            carryingStroke = false
            guard press != nil else { return event }
            spaceDown = true
            carryingStroke = true
            return nil
        case .keyUp:
            guard spaceDown else { return event }
            spaceDown = false
            carryingStroke = false
            carryBase = nil
            if press == nil { stopHearingSpace() }
            return nil
        default:
            return event
        }
    }

    /// The pointer moved with Space held: the stroke goes with it, kept
    /// inside the layer whole. Measured from where the carry began, and not
    /// step by step, so a stroke held at an edge is where the pointer would
    /// have it again the moment the pointer is back. Says whether it was
    /// carried.
    func carryStroke(to point: CGPoint) -> Bool {
        // A press that has not left its click is no stroke yet: moved, its
        // mouse-up would pick what is under the carried point.
        guard carryingStroke, let last = pressPointer, let points = press, !MarkStroke.isClick(points)
        else { return false }
        let base = carryBase ?? (points: points, pointer: last, ink: Self.ink(of: points))
        carryBase = base
        let dx = min(max(point.x - base.pointer.x, bounds.minX - base.ink.minX), bounds.maxX - base.ink.maxX)
        let dy = min(max(point.y - base.pointer.y, bounds.minY - base.ink.minY), bounds.maxY - base.ink.maxY)
        press = base.points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
        return true
    }

    private static func ink(of points: [CGPoint]) -> CGRect {
        let xs = points.map(\.x), ys = points.map(\.y)
        let x = xs.min() ?? 0, y = ys.min() ?? 0
        return CGRect(x: x, y: y, width: (xs.max() ?? 0) - x, height: (ys.max() ?? 0) - y)
    }

    /// The key code of Space, the same on every layout.
    static let spaceKey: UInt16 = 49
}
