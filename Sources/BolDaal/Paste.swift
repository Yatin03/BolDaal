import AppKit

@MainActor
enum Paste {
    static func copy(_ text: String, transient: Bool = false) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)
        // Convention that asks clipboard managers not to record this entry.
        if transient { board.setString("", forType: .init("org.nspasteboard.TransientType")) }
    }

    static func insert(_ text: String) async {
        let board = NSPasteboard.general
        let saved = (board.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
        copy(text, transient: true)
        let ours = board.changeCount

        let source = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: down) // 9 = V
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }

        // ponytail: fixed delay; raise it per app if a slow one pastes the old clipboard.
        try? await Task.sleep(for: .milliseconds(700))
        guard board.changeCount == ours else { return } // something else was copied meanwhile
        board.clearContents()
        if !saved.isEmpty { board.writeObjects(saved) }
    }
}
