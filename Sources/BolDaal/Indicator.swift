import AppKit

/// Small floating pill near the bottom of the screen. Never takes focus from the target app.
@MainActor
final class Indicator {
    private let panel = NSPanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let label = NSTextField(wrappingLabelWithString: "")
    private var hiding: Task<Void, Never>?

    init() {
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        let pill = NSView()
        pill.wantsLayer = true
        pill.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.85).cgColor
        pill.layer?.cornerRadius = 18
        label.textColor = .white
        label.isSelectable = false
        pill.addSubview(label)
        panel.contentView = pill
    }

    /// Grows upwards for long text and keeps the most recent words in view.
    func show(_ text: String, hideAfter delay: Duration? = nil) {
        hiding?.cancel()
        label.stringValue = text.count > 220 ? "…" + text.suffix(220) : text
        let fit = label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: 520, height: 400)) ?? .zero
        let text = NSSize(width: ceil(fit.width), height: ceil(fit.height))
        let size = NSSize(width: text.width + 32, height: max(36, text.height + 20))
        label.frame = NSRect(x: 16, y: (size.height - text.height) / 2, width: text.width, height: text.height)
        let screen = NSScreen.main?.visibleFrame ?? .zero
        panel.setFrame(NSRect(x: screen.midX - size.width / 2, y: screen.minY + 40,
                              width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
        guard let delay else { return }
        hiding = Task {
            try? await Task.sleep(for: delay)
            if !Task.isCancelled { panel.orderOut(nil) }
        }
    }
}
