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
/// Only a Space that went down during the press carries. One already held
/// when the press began is a key for the note, as it was: the press draws.
extension MarkupOverlayView {
    /// A press began or ended (`press`'s `didSet`).
    func pressChanged() {
        if press != nil {
            startHearingSpace()
        } else {
            carryingStroke = false
            pressPointer = nil
            if !spaceDown { stopHearingSpace() }
        }
    }

    private func startHearingSpace() {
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
    }

    /// A key while a press is on, or while the Space that was held in one
    /// is still down: nil when it was Space and is taken here. Anything
    /// else goes on its way.
    func heard(_ event: NSEvent) -> NSEvent? {
        guard event.keyCode == Self.spaceKey, event.window === window else { return event }
        switch event.type {
        case .keyDown where event.isARepeat:
            return spaceDown ? nil : event
        case .keyDown:
            // ⌘Space and the like are the system's.
            guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return event }
            guard press != nil else { return event }
            spaceDown = true
            carryingStroke = true
            return nil
        case .keyUp:
            guard spaceDown else { return event }
            spaceDown = false
            carryingStroke = false
            if press == nil { stopHearingSpace() }
            return nil
        default:
            return event
        }
    }

    /// The pointer moved with Space held: the stroke goes with it, kept
    /// inside the layer whole. Says whether it was carried.
    func carryStroke(to point: CGPoint) -> Bool {
        // A press that has not left its click is no stroke yet: moved, its
        // mouse-up would pick what is under the carried point.
        guard carryingStroke, let from = pressPointer, let points = press, !MarkStroke.isClick(points)
        else { return false }
        let xs = points.map(\.x), ys = points.map(\.y)
        let dx = min(max(point.x - from.x, bounds.minX - xs.min()!), bounds.maxX - xs.max()!)
        let dy = min(max(point.y - from.y, bounds.minY - ys.min()!), bounds.maxY - ys.max()!)
        press = points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
        return true
    }

    /// The key code of Space, the same on every layout.
    static let spaceKey: UInt16 = 49
}
