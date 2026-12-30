import AppKit
import Charts
import SwiftUI

let languages = [("Automatic (Hindi + English)", "hi_IN"), ("English only", "en_IN")]

/// Shows a Dock icon while the window is open, so it can be found with Cmd+Tab.
@MainActor
final class DashboardWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?

    func show(_ store: Store, _ meetings: Meetings, setLanguage: @escaping (String) -> Void) {
        store.purge()
        if window == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1060, height: 700),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            window.title = "BolDaal"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.contentMinSize = NSSize(width: 880, height: 520)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.contentView = NSHostingView(rootView: Dashboard(store: store, meetings: meetings, setLanguage: setLanguage))
            window.center()
            self.window = window
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        NSApp.setActivationPolicy(.accessory)
    }

    /// Without an Edit menu, Cmd+C, Cmd+V and dictation do not work in the dashboard's own text fields.
    static func menu() -> NSMenu {
        let bar = NSMenu()
        func submenu(_ title: String, _ items: [(String, Selector, String)]) {
            let menu = NSMenu(title: title)
            for (name, action, key) in items { menu.addItem(withTitle: name, action: action, keyEquivalent: key) }
            let item = NSMenuItem()
            item.submenu = menu
            bar.addItem(item)
        }
        submenu("BolDaal", [("Quit BolDaal", #selector(NSApplication.terminate), "q")])
        submenu("Edit", [
            ("Undo", Selector(("undo:")), "z"), ("Redo", Selector(("redo:")), "Z"),
            ("Cut", #selector(NSText.cut), "x"), ("Copy", #selector(NSText.copy), "c"),
            ("Paste", #selector(NSText.paste), "v"), ("Select All", #selector(NSText.selectAll), "a"),
        ])
        submenu("Window", [("Close", #selector(NSWindow.performClose), "w")])
        return bar
    }
}

extension Color {
    /// The icon's violet, lighter in dark mode so text stays readable.
    static let brand = Color(nsColor: NSColor(name: nil) {
        $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(red: 0.62, green: 0.53, blue: 1, alpha: 1) : NSColor(red: 0.36, green: 0.20, blue: 0.90, alpha: 1)
    })
    static let brandTeal = Color(red: 0.05, green: 0.65, blue: 0.70)
}

extension View {
    func card() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.separator.opacity(0.6)) }
    }
}

/// Title, one line of explanation and optional controls above every page.
struct Page<Controls: View, Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var controls: Controls
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.largeTitle.bold())
                    Text(subtitle).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 24)
                controls
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, 28).padding(.top, 40)
    }
}

struct SearchField: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(prompt, text: $text).textFieldStyle(.plain)
            if !text.isEmpty {
                Button("Clear search", systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 8))
    }
}

struct Dashboard: View {
    @Bindable var store: Store
    let meetings: Meetings
    let setLanguage: (String) -> Void
    @AppStorage("tab") private var tab = "Overview" // the app sets this to open Meetings

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(spacing: 0) {
                if let problem = store.problem {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red).padding(.top, 36)
                }
                page
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .ignoresSafeArea() // the title bar is transparent
        .tint(.brand)
        .frame(minWidth: 880, minHeight: 520)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 34, height: 34).accessibilityHidden(true)
                Text("BolDaal").font(.title3.bold())
            }
            .padding(.leading, 4).padding(.bottom, 14)
            item("Overview", "square.grid.2x2")
            heading("Library")
            item("Meetings", "person.2.wave.2")
            item("History", "waveform", name: "Dictations")
            heading("Personalize")
            item("Dictionary", "character.book.closed")
            item("Snippets", "text.quote")
            item("Settings", "gearshape")
            Spacer()
            recorder
        }
        .padding(.horizontal, 12).padding(.top, 46).padding(.bottom, 16)
        .frame(width: 214)
        .background(Color(nsColor: .underPageBackgroundColor).opacity(0.35))
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .padding(.leading, 10).padding(.top, 16).padding(.bottom, 4)
    }

    private func item(_ id: String, _ symbol: String, name: String? = nil) -> some View {
        Button { tab = id } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol).foregroundStyle(tab == id ? Color.brand : .secondary).frame(width: 22).accessibilityHidden(true)
                Text(name ?? id).fontWeight(tab == id ? .semibold : .regular)
            }
            .padding(.horizontal, 8).padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tab == id ? Color.brand.opacity(0.16) : .clear, in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(tab == id ? .isSelected : [])
    }

    /// Always in view, so it is clear whether a meeting is being recorded.
    private var recorder: some View {
        VStack(alignment: .leading, spacing: 10) {
            if meetings.recording != nil {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    HStack(spacing: 6) {
                        Circle().fill(.red).frame(width: 8, height: 8).accessibilityHidden(true)
                        Text("Recording").fontWeight(.medium)
                        Spacer()
                        Text((SuspendingClock.now - meetings.startedAt).formatted(.time(pattern: .hourMinuteSecond)))
                            .monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.callout)
                }
            }
            Button {
                meetings.toggle(language: store.language)
                tab = "Meetings"
            } label: {
                Label(meetings.recording == nil ? "Start Meeting" : "Stop Meeting",
                      systemImage: meetings.recording == nil ? "record.circle" : "stop.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
            .tint(meetings.recording == nil ? Color(red: 0.36, green: 0.20, blue: 0.90) : .red)
            .disabled(meetings.busy)
            Label("Everything stays on this Mac", systemImage: "lock.fill").font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    @ViewBuilder private var page: some View {
        switch tab {
        case "Meetings": MeetingsView(meetings: meetings)
        case "History": HistoryView(store: store)
        case "Dictionary":
            RulesView(
                rules: $store.dictionary, title: "Dictionary", heard: "Heard", written: "Correct spelling",
                hint: "Fixes names and jargon. For example, “cooper netties” becomes “Kubernetes”.", symbol: "character.book.closed")
        case "Snippets":
            RulesView(
                rules: $store.snippets, title: "Snippets", heard: "Phrase you say", written: "Text to insert",
                hint: "Say a short phrase to insert longer text. Choose one you would not otherwise use, like “insert my email”.",
                symbol: "text.quote")
        case "Settings": settings
        default: OverviewView(store: store, meetings: meetings) { tab = "Meetings"; meetings.selected = $0 }
        }
    }

    private var settings: some View {
        Page(title: "Settings", subtitle: "Changes are saved automatically.") {} content: {
            Form {
                Section("Dictation") {
                    Picker("Language", selection: Binding(get: { store.language }, set: setLanguage)) {
                        ForEach(languages, id: \.1) { Text($0.0).tag($0.1) }
                    }
                    Toggle("Clean up English text", isOn: $store.cleanup)
                    Toggle("Play sounds", isOn: $store.sounds)
                }
                Section {
                    Toggle("Record Microsoft Teams calls automatically", isOn: $store.recordTeams)
                } header: {
                    Text("Meetings")
                } footer: {
                    note("Works with the Teams desktop app, not Teams in a browser. Tell people you are recording. Call audio is held in memory until the speakers are labelled, then discarded.")
                }
                Section {
                    Toggle("Save dictation history for 30 days", isOn: $store.keepHistory)
                } header: {
                    Text("Privacy")
                } footer: {
                    note("Text is saved only on this Mac. Audio is never saved. Turning this off keeps what is already saved; use Delete All in Dictations to remove it.")
                }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden)
            .toggleStyle(.switch)
            .frame(maxWidth: 700).padding(.leading, -20) // lines the form up with the page title
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct OverviewView: View {
    let store: Store
    let meetings: Meetings
    let open: (UUID) -> Void

    var body: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let perDay = Dictionary(grouping: store.entries) { calendar.startOfDay(for: $0.date) }
            .mapValues { $0.reduce(0) { $0 + $1.words } }
        let days = (0..<14).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        let words = store.entries.reduce(0) { $0 + $1.words }
        let minutes = store.entries.reduce(0) { $0 + $1.seconds } / 60
        let apps = Dictionary(grouping: store.entries, by: \.app)
            .map { (name: $0.key, words: $0.value.reduce(0) { $0 + $1.words }) }
            .sorted { $0.words > $1.words }.prefix(5)
        Page(title: "Overview", subtitle: "Double-tap Fn in any app to dictate. Tap Fn once to finish.") {} content: {
            ScrollView {
                VStack(spacing: 16) {
                    HStack(spacing: 16) {
                        tile("Words today", (perDay[today] ?? 0).formatted(), "sun.max", .orange)
                        tile("Words in total", store.totalWords.formatted(), "textformat", .brand)
                        tile("Words per minute", minutes > 0 ? "\(Int(Double(words) / minutes))" : "–", "speedometer", .brandTeal)
                        tile("Meetings", meetings.all.count.formatted(), "person.2.wave.2", .pink)
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Words dictated, last 14 days").font(.headline)
                        Chart(days, id: \.self) { day in
                            BarMark(x: .value("Day", day, unit: .day), y: .value("Words", perDay[day] ?? 0), width: .ratio(0.6))
                                .foregroundStyle(.linearGradient(colors: [.brand, .brandTeal], startPoint: .top, endPoint: .bottom))
                                .cornerRadius(4)
                        }
                        .chartXAxis { AxisMarks(values: .stride(by: .day)) { AxisValueLabel(format: .dateTime.day(), centered: true) } }
                        .frame(height: 170)
                    }
                    .card()
                    HStack(alignment: .top, spacing: 16) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Most-used apps").font(.headline)
                            if apps.isEmpty { Text("Nothing yet").foregroundStyle(.secondary) }
                            ForEach(apps, id: \.name) { app in
                                ProgressView(value: Double(app.words), total: Double(max(apps.first?.words ?? 1, 1))) {
                                    HStack {
                                        Text(app.name).lineLimit(1)
                                        Spacer()
                                        Text("\(app.words.formatted()) words").foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        .card()
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Recent meetings").font(.headline)
                            if meetings.all.isEmpty { Text("Nothing yet").foregroundStyle(.secondary) }
                            ForEach(meetings.all.prefix(5)) { meeting in
                                Button { open(meeting.id) } label: {
                                    HStack {
                                        Text(meeting.title).lineLimit(1)
                                        Spacer()
                                        Text(meeting.length).foregroundStyle(.secondary)
                                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary).accessibilityHidden(true)
                                    }
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .card()
                    }
                    Text("Today, the chart, speed and apps come from saved history. The total also counts dictations that were not saved.")
                        .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.bottom, 28)
            }
            .scrollIndicators(.never)
        }
    }

    private func tile(_ name: String, _ value: String, _ symbol: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol).font(.title3).foregroundStyle(color)
                .frame(width: 34, height: 34).background(color.opacity(0.14), in: .rect(cornerRadius: 9)).accessibilityHidden(true)
            Text(value).font(.system(.title, design: .rounded).bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(name).font(.callout).foregroundStyle(.secondary).lineLimit(1)
        }
        .card()
        .accessibilityElement(children: .combine)
    }
}

private struct HistoryView: View {
    let store: Store
    @State private var search = ""
    @State private var confirming = false

    var body: some View {
        let shown = search.isEmpty ? store.entries : store.entries.filter {
            $0.text.localizedStandardContains(search) || $0.raw.localizedStandardContains(search)
                || $0.app.localizedStandardContains(search)
        }
        let days = Dictionary(grouping: shown) { Calendar.current.startOfDay(for: $0.date) }.sorted { $0.key > $1.key }
        Page(title: "Dictations", subtitle: "Saved for 30 days, only on this Mac.") {
            SearchField(prompt: "Search dictations", text: $search).frame(width: 220)
            Button("Delete All…", role: .destructive) { confirming = true }.disabled(store.entries.isEmpty)
        } content: {
            if shown.isEmpty {
                ContentUnavailableView(
                    search.isEmpty ? "No dictations yet" : "No matches", systemImage: "waveform",
                    description: Text(search.isEmpty ? "Double-tap Fn, speak, then tap Fn once to finish." : "Try another word."))
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(days, id: \.key) { day, entries in
                            Text(Self.name(day)).font(.headline).padding(.top, 8)
                            ForEach(entries) { row($0) }
                        }
                    }
                    .padding(.bottom, 28)
                }
                .scrollIndicators(.never)
            }
        }
        .confirmationDialog("Delete all saved dictations?", isPresented: $confirming) {
            Button("Delete All", role: .destructive) { store.deleteAll() }
        } message: {
            Text("This cannot be undone.")
        }
    }

    private static func name(_ day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return "Today" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    private func row(_ entry: Entry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(entry.app).font(.callout.weight(.medium)).foregroundStyle(Color.brand)
                Text("\(entry.date.formatted(date: .omitted, time: .shortened)) · \(entry.words) words")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Group {
                    Button("Copy", systemImage: "doc.on.doc") { Paste.copy(entry.text) }.help("Copy")
                    Button("Delete", systemImage: "trash") { store.delete(entry.id) }.help("Delete")
                }
                .labelStyle(.iconOnly).buttonStyle(.borderless)
            }
            Text(entry.text).textSelection(.enabled).lineSpacing(3)
            if entry.raw != entry.text {
                DisclosureGroup("Original") {
                    Text(entry.raw).foregroundStyle(.secondary).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.callout)
            }
        }
        .card()
    }
}

private struct RulesView: View {
    @Binding var rules: [Rule]
    let title: String
    let heard: String
    let written: String
    let hint: String
    let symbol: String

    var body: some View {
        Page(title: title, subtitle: hint) {
            Button("Add", systemImage: "plus") { rules.append(Rule()) }.buttonStyle(.borderedProminent)
                .tint(Color(red: 0.36, green: 0.20, blue: 0.90))
        } content: {
            if rules.isEmpty {
                ContentUnavailableView("Nothing here yet", systemImage: symbol, description: Text("Choose Add to create the first one."))
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach($rules) { $rule in
                            HStack(spacing: 12) {
                                TextField(heard, text: $rule.heard).frame(maxWidth: 240)
                                Image(systemName: "arrow.right").foregroundStyle(.secondary).accessibilityHidden(true)
                                TextField(written, text: $rule.written, axis: .vertical)
                                Button("Delete", systemImage: "trash") { rules.removeAll { $0.id == rule.id } }
                                    .labelStyle(.iconOnly).buttonStyle(.borderless).help("Delete")
                            }
                            .textFieldStyle(.roundedBorder)
                            .card()
                        }
                    }
                    .padding(.bottom, 28)
                }
                .scrollIndicators(.never)
            }
        }
    }
}
