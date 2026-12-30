import AppKit
import AVFoundation
import Carbon
import os
import UserNotifications

@main
@MainActor
enum Main {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    private enum State { case preparing, idle, recording, processing, failed }

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let hotkey = Hotkey()
    private let indicator = Indicator()
    private let log = Logger(subsystem: "io.github.yatin03.boldaal", category: "app")
    private let ready = "Double-tap Fn to dictate"
    private let transcriber = Transcriber()
    private let store = Store()
    private let meetings = Meetings()
    private let dashboard = DashboardWindow()

    private var state = State.preparing
    private var status = "Starting…"
    private var target: NSRunningApplication?
    private var startedAt = Date.distantPast
    private var lastText = ""
    private var session = 0 // tells late live text from an earlier dictation apart
    private var secure = false
    private var call = CallDetector()
    private var callHandled = false // so stopping by hand does not restart during the same call
    private var warned = false // about missing call audio, once per meeting
    private var automatic = false // the current recording follows the Teams call

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        NSApp.mainMenu = DashboardWindow.menu()
        meetings.onChange = { [weak self] in self?.meetingChanged() }
        meetings.onSummary = { [weak self] in self?.summaryFinished($0) }
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [log] allowed, _ in
            log.notice("Notifications \(allowed ? "allowed" : "not allowed", privacy: .public)")
        }
        set(.preparing, "Starting…")
        Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.store.purge() }
        }

        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.followTeams(); self?.showMeetingTime() }
        }

        hotkey.onTap = { [weak self] in
            guard let self, state == .recording else { return false }
            finish()
            return true
        }
        hotkey.onDoubleTap = { [weak self] in self?.begin() }
        hotkey.onEscape = { [weak self] in self?.cancel() }

        Task {
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                return set(.failed, "Allow Microphone in System Settings, then reopen")
            }
            let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            if !AXIsProcessTrustedWithOptions(prompt) {
                set(.preparing, "Waiting for Accessibility permission…")
                while !AXIsProcessTrusted() { try? await Task.sleep(for: .seconds(1)) }
            }
            hotkey.install()
            await prepare()
        }
    }

    func applicationWillTerminate(_ notification: Notification) { meetings.saveRecording() }

    // MARK: - Dictation

    private func prepare() async {
        set(.preparing, "Preparing speech model (first use downloads it)…")
        do {
            try await transcriber.prepare(language: store.language)
            set(.idle, ready)
        } catch {
            set(.failed, "Speech model: \(error.localizedDescription)")
        }
    }

    private func begin() {
        guard state == .idle else { return }
        target = NSWorkspace.shared.frontmostApplication
        startedAt = Date()
        secure = IsSecureEventInputEnabled() // a password field is active
        do {
            session += 1
            let current = session
            try transcriber.start { [weak self] text in
                Task { @MainActor in self?.showLive(text, session: current) }
            }
            set(.recording, "Listening… tap Fn to finish, Esc to cancel")
            play("Tink")
            if store.cleanup { Cleanup.prewarm() }
        } catch {
            set(.idle, "Microphone: \(error.localizedDescription)")
        }
    }

    private func showLive(_ text: String, session: Int) {
        guard state == .recording, session == self.session, !text.isEmpty else { return }
        indicator.show(text)
    }

    private func play(_ sound: String) {
        if store.sounds { NSSound(named: sound)?.play() }
    }

    private func cancel() {
        guard state == .recording else { return }
        transcriber.cancel()
        set(.idle, "Cancelled")
    }

    private func finish() {
        guard state == .recording else { return }
        let seconds = Date().timeIntervalSince(startedAt)
        set(.processing, "Transcribing…")
        Task {
            do {
                let raw = try await transcriber.stop()
                play("Pop")
                var text = Rule.apply(store.dictionary, to: raw)
                guard !text.isEmpty else { return set(.idle, "Heard nothing") }
                if let snippet = Rule.exact(store.snippets, text) {
                    text = snippet
                } else {
                    if store.cleanup {
                        text = await Cleanup.clean(text, tone: Tone(bundleID: target?.bundleIdentifier), language: store.language)
                    }
                    text = Rule.apply(store.snippets, to: text) // after cleanup, so inserted text stays exact
                }
                lastText = text
                store.record(
                    Entry(date: Date(), app: target?.localizedName ?? "Unknown", raw: raw, text: text, seconds: seconds),
                    saveText: !secure)
                // Never paste into an app the user did not dictate into.
                if NSWorkspace.shared.frontmostApplication?.processIdentifier == target?.processIdentifier {
                    await Paste.insert(text)
                    set(.idle, ready)
                } else {
                    Paste.copy(text)
                    set(.idle, "App changed: text is on the clipboard")
                }
            } catch {
                set(.idle, "Transcription: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Menu

    private func set(_ state: State, _ status: String) {
        self.state = state
        self.status = status
        let symbol = switch state {
        case .preparing: "arrow.down.circle"
        case .idle: "waveform"
        case .recording: "waveform.circle.fill"
        case .processing: "ellipsis.circle"
        case .failed: "exclamationmark.triangle"
        }
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "BolDaal: \(status)")
        item.button?.contentTintColor = state == .recording ? .systemRed : nil
        showMeetingTime()
        item.button?.imagePosition = .imageLeading
        item.button?.toolTip = status
        indicator.show(status, hideAfter: state == .idle ? .seconds(2) : nil)
        log.notice("\(status, privacy: .public)") // status only, never dictated text
    }

    private func followTeams() {
        let (mic, playing) = Teams.audioUse()
        let before = call.inCall
        call.update(mic: mic, playing: playing, elapsed: 1)
        if call.inCall != before { log.notice("Teams call \(self.call.inCall ? "started" : "ended", privacy: .public)") }
        guard !meetings.busy else { return }
        if call.inCall {
            guard store.recordTeams, !callHandled else { return }
            callHandled = true
            guard meetings.recording == nil else { return } // already started by hand
            automatic = true
            meetings.toggle(language: store.language, title: "Teams meeting")
        } else {
            callHandled = false
            if automatic, meetings.recording != nil { meetings.toggle(language: store.language) }
            automatic = false
        }
    }

    private func meetingChanged() {
        warned = false
        showMeetingTime()
        if meetings.recording != nil {
            announce("Transcription started", automatic ? "Teams call detected. BolDaal is recording." : "BolDaal is recording this meeting.")
        } else if meetings.summarizing.isEmpty {
            announce("Meeting not recorded", meetings.problem ?? "Nothing was saved.")
        } else {
            announce("Transcription stopped", "Transcript saved. Writing the summary…")
        }
    }

    private func summaryFinished(_ meeting: Meeting) {
        let failed = meetings.problem ?? "The transcript is saved."
        announce(meeting.summary == nil ? "Summary failed" : "Summary ready", meeting.preview ?? failed, meeting: meeting.id)
    }

    /// Runs every second.
    private func showMeetingTime() {
        guard meetings.recording != nil else {
            if item.button?.title != "" { item.button?.title = "" }
            return
        }
        let time = SuspendingClock.now - meetings.startedAt
        let clock = time.formatted(.time(pattern: time < .seconds(3600) ? .minuteSecond : .hourMinuteSecond))
        item.button?.title = meetings.warning == nil ? " REC \(clock)" : " ⚠ REC \(clock)"
        if let warning = meetings.warning, time > .seconds(30), !warned {
            warned = true
            announce("Check the meeting audio", warning)
        }
    }

    /// A notification, plus the pill in case notifications are off or silenced by Focus. Only the title is logged.
    private func announce(_ title: String, _ text: String, meeting: UUID? = nil) {
        log.notice("\(title, privacy: .public)")
        if state != .recording { indicator.show("\(title). \(text)", hideAfter: .seconds(6)) } // keep live dictation in view
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = text
        content.sound = store.sounds ? .default : nil
        if let id = meeting ?? meetings.recording { content.userInfo = ["meeting": id.uuidString] }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) { completionHandler([.banner, .list, .sound]) }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let id = (response.notification.request.content.userInfo["meeting"] as? String).flatMap(UUID.init)
        Task { @MainActor in
            if let id { self.meetings.selected = id }
            self.openMeetings()
        }
        completionHandler()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(withTitle: status, action: nil, keyEquivalent: "")
        if state == .idle || state == .recording {
            add(state == .recording ? "Finish Dictation" : "Start Dictation", #selector(toggleDictation), to: menu)
        }
        if !meetings.busy {
            add(meetings.recording == nil ? "Start Meeting" : "Stop Meeting", #selector(toggleMeeting), to: menu)
        }
        add("Open Dashboard…", #selector(openDashboard), to: menu)
        menu.addItem(.separator())
        for (name, id) in languages {
            let entry = add(name, #selector(pickLanguage), to: menu)
            entry.representedObject = id
            entry.state = id == store.language ? .on : .off
        }
        menu.addItem(.separator())
        add("Clean Up Text", #selector(toggleCleanup), to: menu).state = store.cleanup ? .on : .off
        if !lastText.isEmpty { add("Copy Last Dictation", #selector(copyLast), to: menu) }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit BolDaal", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, to menu: NSMenu) -> NSMenuItem {
        let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        entry.target = self
        return entry
    }

    @objc private func pickLanguage(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String { setLanguage(id) }
    }

    private func setLanguage(_ id: String) {
        guard state == .idle || state == .failed else { return }
        store.language = id
        Task { await prepare() }
    }

    @objc private func toggleDictation() {
        if state == .recording { finish() } else { begin() }
    }
    @objc private func toggleMeeting() {
        meetings.toggle(language: store.language)
        openMeetings()
    }
    private func openMeetings() {
        UserDefaults.standard.set("Meetings", forKey: "tab")
        openDashboard()
    }
    @objc private func toggleCleanup() { store.cleanup.toggle() }
    @objc private func copyLast() { Paste.copy(lastText) }

    @objc private func openDashboard() {
        dashboard.show(store, meetings) { [weak self] in self?.setLanguage($0) }
    }
}
