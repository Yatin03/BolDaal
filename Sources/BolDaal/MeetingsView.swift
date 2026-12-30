import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MeetingsView: View {
    @Bindable var meetings: Meetings
    @State private var search = ""

    var body: some View {
        let shown = search.isEmpty ? meetings.all : meetings.all.filter {
            $0.title.localizedStandardContains(search) || $0.transcript.localizedStandardContains(search)
                || ($0.summary ?? "").localizedStandardContains(search)
        }
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Meetings").font(.largeTitle.bold()).padding(.horizontal, 8)
                SearchField(prompt: "Search meetings", text: $search).padding(.horizontal, 8)
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(shown) { row($0) }
                        if shown.isEmpty, !search.isEmpty { Text("No matches").foregroundStyle(.secondary).padding() }
                    }
                }
                .scrollIndicators(.never)
            }
            .padding(.top, 40).padding(.horizontal, 12)
            .frame(width: 250)
            Divider()
            VStack(spacing: 0) {
                ForEach([meetings.problem, meetings.warning].compactMap { $0 }, id: \.self) {
                    Label($0, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.orange.opacity(0.12), in: .rect(cornerRadius: 10))
                        .padding(.horizontal, 28).padding(.top, 40)
                }
                if let meeting = meetings.all.first(where: { $0.id == meetings.selected }) {
                    MeetingDetail(meetings: meetings, meeting: meeting).id(meeting.id)
                } else {
                    ContentUnavailableView(
                        "No meeting selected", systemImage: "person.2.wave.2",
                        description: Text("Teams calls appear here automatically. For other calls, choose Start Meeting. Tell people you are recording. Headphones give the best results."))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { meetings.selected = meetings.selected ?? meetings.all.first?.id }
    }

    private func row(_ meeting: Meeting) -> some View {
        let live = meeting.id == meetings.recording
        let selected = meeting.id == meetings.selected
        return Button { meetings.selected = meeting.id } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(meeting.title).fontWeight(.medium).lineLimit(1)
                if live {
                    Label("Recording", systemImage: "record.circle").foregroundStyle(.red).font(.callout)
                } else {
                    Text("\(meeting.date.formatted(.dateTime.day().month().hour().minute())) · \(meeting.length)")
                        .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Color.brand.opacity(0.16) : .clear, in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct MeetingDetail: View {
    let meetings: Meetings
    let meeting: Meeting
    @State private var title = ""
    @State private var confirming = false

    var body: some View {
        let live = meeting.id == meetings.recording
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    TextField("Title", text: $title).textFieldStyle(.plain).font(.title2.bold())
                        .onChange(of: title) { _, new in if new != meeting.title { meetings.rename(meeting.id, to: new) } }
                    Text(([meeting.date.formatted(date: .long, time: .shortened), meeting.length] + people).joined(separator: " · "))
                        .foregroundStyle(.secondary)
                }
                Group {
                    Button("Copy", systemImage: "doc.on.doc") { Paste.copy(meeting.markdown) }.help("Copy summary and transcript")
                    Button("Export…", systemImage: "square.and.arrow.up", action: export).help("Export")
                    Button("Delete…", systemImage: "trash") { confirming = true }.disabled(live).help("Delete")
                }
                .labelStyle(.iconOnly).buttonStyle(.bordered).controlSize(.large)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !live { summary }
                    Text(live ? "Live transcript" : "Transcript").font(.headline)
                    if meeting.lines.isEmpty { Text("Listening…").foregroundStyle(.secondary) }
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(meeting.lines.enumerated()), id: \.offset) { i, line in
                            row(line, first: i == 0 || meeting.lines[i - 1].speaker != line.speaker)
                        }
                    }
                }
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
            .defaultScrollAnchor(live ? .bottom : .top)
        }
        .padding(.horizontal, 28).padding(.top, 40)
        .onAppear { title = meeting.title }
        .confirmationDialog("Delete this meeting?", isPresented: $confirming) {
            Button("Delete", role: .destructive) { meetings.delete(meeting.id) }
        } message: {
            Text("This cannot be undone.")
        }
    }

    private var people: [String] {
        let count = Set(meeting.lines.map(\.speaker)).count
        return count == 0 ? [] : [count == 1 ? "1 speaker" : "\(count) speakers"]
    }

    /// The name and badge appear only when the speaker changes.
    private func row(_ line: Meeting.Line, first: Bool) -> some View {
        let number = Int(line.speaker.replacingOccurrences(of: "Speaker ", with: ""))
        let colors: [Color] = [.brandTeal, .orange, .pink, .blue, .green, .red, .indigo, .brown]
        let color = line.speaker == "Me" ? Color.brand : number.map { colors[($0 - 1) % colors.count] } ?? .gray
        return HStack(alignment: .top, spacing: 12) {
            Group {
                if first {
                    Text(number.map(String.init) ?? String(line.speaker.prefix(1))).font(.callout.bold()).foregroundStyle(color)
                        .frame(width: 30, height: 30).background(color.opacity(0.16), in: .circle).accessibilityHidden(true)
                } else {
                    Color.clear.frame(width: 30, height: 1)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                if first {
                    HStack(spacing: 8) {
                        Text(line.speaker).fontWeight(.semibold)
                        Text(line.stamp).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                Text(line.text).textSelection(.enabled).lineSpacing(3)
            }
        }
        .padding(.top, first ? 10 : 0)
    }

    @ViewBuilder private var summary: some View {
        if meetings.summarizing.contains(meeting.id) {
            HStack { ProgressView().controlSize(.small); Text("Labelling speakers and summarizing…") }.card()
        } else {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(sections, id: \.name) { section in
                    VStack(alignment: .leading, spacing: 6) {
                        Label(section.name, systemImage: symbols[section.name] ?? "text.alignleft")
                            .font(.headline).foregroundStyle(Color.brand)
                        ForEach(Array(section.lines.enumerated()), id: \.offset) { _, line in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                if line.hasPrefix("- ") { Text("•").foregroundStyle(.secondary).accessibilityHidden(true) }
                                Text(line.hasPrefix("- ") ? String(line.dropFirst(2)) : line).textSelection(.enabled).lineSpacing(3)
                            }
                        }
                    }
                }
                HStack {
                    Text(meeting.summary == nil ? "No summary yet." : "Written by an on-device model. Check it against the transcript.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(meeting.summary == nil ? "Summarize" : "Summarize Again", systemImage: "sparkles") { meetings.summarize(meeting.id) }
                }
            }
            .card()
        }
    }

    private let symbols = ["Summary": "text.alignleft", "Decisions": "checkmark.seal", "Action items": "checklist"]

    private var sections: [(name: String, lines: [String])] {
        (meeting.summary ?? "").components(separatedBy: "## ").compactMap { part in
            let lines = part.split(separator: "\n").map(String.init)
            return lines.first.map { ($0, Array(lines.dropFirst())) }
        }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = meeting.title.replacingOccurrences(of: "[/:]", with: "-", options: .regularExpression) + ".md"
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try meeting.markdown.write(to: url, atomically: true, encoding: .utf8) } catch { NSAlert(error: error).runModal() }
    }
}
