import AppKit

/// Reports taps of Fn. Using Fn with another key (e.g. Fn+Delete) or holding it is not a tap.
@MainActor
final class Hotkey {
    /// Returns true if the tap was used, so it cannot also count towards a double tap.
    var onTap: () -> Bool = { false }
    var onDoubleTap: () -> Void = {}
    var onEscape: () -> Void = {}

    private var monitors: [Any] = []
    private var downAt: TimeInterval?
    private var lastTap = -TimeInterval.infinity

    /// Global key monitoring only works once Accessibility has been granted.
    func install() {
        guard monitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            self?.handle(event)
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            self?.handle(event)
            return event
        }) { monitors.append(m) }
    }

    func handle(_ event: NSEvent) {
        // Some Macs send key 179 (Globe) along with Fn itself; that is not another key.
        if event.type == .keyDown, event.keyCode == 179 { return }
        guard event.type == .flagsChanged, event.keyCode == 63 else { // 63 = Fn
            downAt = nil
            lastTap = -.infinity
            if event.type == .keyDown, event.keyCode == 53 { onEscape() } // 53 = Esc
            return
        }
        if event.modifierFlags.contains(.function) {
            downAt = event.timestamp
            return
        }
        let isTap = downAt.map { event.timestamp - $0 < 0.4 } ?? false
        downAt = nil
        if !isTap || onTap() {
            lastTap = -.infinity
        } else if event.timestamp - lastTap < 0.6 {
            lastTap = -.infinity
            onDoubleTap()
        } else {
            lastTap = event.timestamp
        }
    }
}
