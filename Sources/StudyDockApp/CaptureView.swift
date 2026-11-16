import SwiftUI
import UniformTypeIdentifiers
import StudyDockCore

/// A choice shown as a full row with an icon and a one-line explanation, instead of a bare dropdown.
struct OptionRow: View {
    var title: String
    var detail: String
    var symbol: String
    var selected: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 15)).frame(width: 24).foregroundStyle(selected ? DockStyle.accent : DockStyle.muted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .medium))
                    Text(detail).font(.caption).foregroundStyle(DockStyle.muted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: selected ? "largecircle.fill.circle" : "circle").foregroundStyle(selected ? DockStyle.accent : DockStyle.line)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(selected ? DockStyle.soft.opacity(0.55) : DockStyle.card, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(selected ? DockStyle.accent : DockStyle.line, lineWidth: selected ? 1.3 : 0.8))
        }
        .buttonStyle(ResponsiveButtonStyle(radius: 11))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension ExportDestination {
    var explanation: String {
        switch self {
        case .reminders: return "Shows up as a reminder with an alert at the due time."
        case .calendar: return "Shows up as an event, with alerts a day and an hour before."
        case .none: return "Stays here. Nothing is added to Apple’s apps."
        }
    }
}

struct CaptureView: View {
    @EnvironmentObject private var store: StudyStore
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var recorder = LiveDictation()
    @State private var draft: Schoolwork
    @State private var talk: Bool
    @State private var dump = ""
    @State private var candidates: [CaptureCandidate] = []
    @State private var notice: String?
    @State private var understanding = false
    @State private var importing = false
    @State private var processingFiles = false
    @State private var localError: String?
    @State private var imported: [Attachment] = []
    @State private var dropTargeted = false
    @State private var destinationTouched = false
    private let editing: Bool
    private let dictateOnOpen: Bool

    init(request: CaptureRequest) {
        editing = request.editing
        dictateOnOpen = request.dictate
        _talk = State(initialValue: request.talk && !request.editing)
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        _draft = State(initialValue: request.draft ?? Schoolwork(title: "", due: calendar.date(bySettingHour: 17, minute: 0, second: 0, of: tomorrow) ?? tomorrow))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(editing ? "Edit schoolwork" : "Add schoolwork").font(.system(size: 20, weight: .semibold, design: .rounded))
                Spacer()
                if !editing {
                    Picker("How to add", selection: $talk) {
                        Label("One item", systemImage: "square.and.pencil").tag(false)
                        Label("Talk or paste a list", systemImage: "mic").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize().disabled(recorder.isBusy)
                }
            }.padding(.horizontal, 22).padding(.top, 18).padding(.bottom, 12)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if talk { bulk } else { single }
                    if let localError { Label(localError, systemImage: "exclamationmark.circle").foregroundStyle(DockStyle.danger).font(.caption) }
                }.padding(22)
            }
            Divider()
            HStack {
                if store.readOnly { Hint("Your library is read-only, so new items can’t be saved.") }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(SecondaryButtonStyle())
                Button(saveTitle, action: save).keyboardShortcut(.defaultAction).buttonStyle(PrimaryButtonStyle())
                    .disabled(!canSave || processingFiles || store.readOnly)
            }.padding(.horizontal, 22).padding(.vertical, 14)
        }
        .dockSheet(width: 640, height: 720)
        .interactiveDismissDisabled(recorder.isBusy)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): importFiles(urls)
            case .failure(let error): localError = error.localizedDescription
            }
        }
        .onAppear { if dictateOnOpen && talk { Task { await recorder.start() } } }
        .onDisappear { recorder.cancel(); store.cleanUp(imported) }
        .onChange(of: talk) { _, _ in recorder.cancel() }
        .onChange(of: recorder.finished) { _, transcript in
            guard let transcript else { return }
            dump = CaptureParser.appending(transcript, to: dump)
            review()
        }
    }

    private var saveTitle: String {
        if editing { return "Save Changes" }
        if talk { return candidates.isEmpty ? "Add Items" : "Add \(candidates.count) \(candidates.count == 1 ? "Item" : "Items")" }
        return "Add"
    }
    private var canSave: Bool {
        if !talk { return !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !store.busy.contains(draft.id) }
        return !recorder.isBusy && !understanding && !candidates.isEmpty
            && candidates.allSatisfy { !$0.needsDate && !$0.task.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    // MARK: One item

    private var single: some View {
        VStack(alignment: .leading, spacing: 18) {
            field("What is it?") {
                TextField("e.g. Chapter 5 practice questions", text: $draft.title).textFieldStyle(.roundedBorder).font(.system(size: 14))
            }
            field("Type") { KindPicker(kind: $draft.kind) { kind in if !destinationTouched && !editing { draft.destination = kind.destination } } }
            field("Class") { SubjectField(subject: $draft.subject) }
            field(draft.kind == .quiz || draft.kind == .test ? "When is it?" : "When is it due?") { DueField(due: $draft.due, subject: draft.subject) }
            field("Where should it show up?") {
                VStack(spacing: 7) {
                    ForEach([ExportDestination.reminders, .calendar, .none]) { place in
                        OptionRow(title: place.title, detail: place.explanation, symbol: place.symbol, selected: draft.destination == place) {
                            draft.destination = place; destinationTouched = true
                        }
                    }
                }
            }
            field("Focus session length") {
                HStack(spacing: 7) {
                    ForEach([15, 25, 45, 60], id: \.self) { minutes in
                        Chip(title: "\(minutes) min", symbol: nil, selected: draft.minutes == minutes) { draft.minutes = minutes }
                    }
                    Stepper("\(draft.minutes) min", value: $draft.minutes, in: 5...180, step: 5).font(.caption).fixedSize()
                }
            }
            field("Notes and instructions") {
                TextEditor(text: $draft.notes).font(.body).frame(minHeight: 90).padding(8)
                    .scrollContentBackground(.hidden).background(DockStyle.card, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(DockStyle.line, lineWidth: 0.8))
                Hint("Paste the assignment instructions here. They shape the plan you see before a focus session.")
            }
            field("Files") {
                Button { importing = true } label: {
                    HStack(spacing: 10) {
                        if processingFiles { ProgressView().controlSize(.small); Text("Reading your files…") }
                        else {
                            Image(systemName: "arrow.down.doc")
                            Text("Drop files here or click to choose").fontWeight(.medium)
                            Text("PDFs, images, notes · up to 50 MB each").foregroundStyle(DockStyle.muted)
                        }
                    }
                    .font(.caption).padding(16).frame(maxWidth: .infinity)
                    .background(dropTargeted ? DockStyle.soft : DockStyle.soft.opacity(0.3), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(DockStyle.accent.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [5])))
                }
                .buttonStyle(ResponsiveButtonStyle(radius: 12)).disabled(processingFiles)
                .dropDestination(for: URL.self) { urls, _ in guard !processingFiles else { return false }; importFiles(urls); return true } isTargeted: { dropTargeted = $0 }
                ForEach(draft.attachments) { file in
                    HStack {
                        Image(systemName: "doc.text").foregroundStyle(DockStyle.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(file.name).font(.subheadline)
                            if let note = file.note { Text(note).font(.caption).foregroundStyle(DockStyle.muted) }
                        }
                        Spacer()
                        Button { draft.attachments.removeAll { $0.id == file.id } } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(DockStyle.muted) }
                            .buttonStyle(.plain).accessibilityLabel("Remove \(file.name)").help("Remove this file")
                    }.padding(10).background(DockStyle.card, in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }
    }

    // MARK: Talk or paste

    private var bulk: some View {
        VStack(alignment: .leading, spacing: 14) {
            DictationPanel(recorder: recorder).disabled(understanding)
            field("Or type or paste, one assignment per line") {
                TextEditor(text: $dump).font(.body).frame(minHeight: 110).padding(8)
                    .scrollContentBackground(.hidden).background(DockStyle.card, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(DockStyle.line, lineWidth: 0.8))
                    .disabled(recorder.isBusy || understanding)
                    .onChange(of: dump) { _, _ in if !understanding { candidates = []; notice = nil } }
                Hint("Example:  Math practice set due tomorrow at 5pm  ·  Bio quiz Friday 9am  ·  History project due November 20")
            }
            HStack {
                Button(action: review) {
                    Label(understanding ? "Reading…" : (candidates.isEmpty ? "Find the assignments" : "Read again"), systemImage: "text.badge.checkmark")
                }
                .buttonStyle(candidates.isEmpty ? AnyButtonStyle(PrimaryButtonStyle()) : AnyButtonStyle(SecondaryButtonStyle()))
                .disabled(understanding || recorder.isBusy || dump.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if understanding { ProgressView().controlSize(.small) }
                Spacer()
                if !dump.isEmpty && !recorder.isBusy { Button("Clear") { dump = ""; candidates = [] }.buttonStyle(.plain).font(.caption).foregroundStyle(DockStyle.muted) }
            }
            if let notice { Hint(notice) }
            if !candidates.isEmpty {
                HStack {
                    SectionLabel("Found \(candidates.count) \(candidates.count == 1 ? "item" : "items"). Check them, then add.")
                    Spacer()
                    if candidates.contains(where: \.needsDate) {
                        Label("Dates needed", systemImage: "calendar.badge.exclamationmark").font(.caption).foregroundStyle(DockStyle.warning)
                    }
                }
            }
            ForEach($candidates) { $candidate in
                DockCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            TextField("Title", text: $candidate.task.title).textFieldStyle(.roundedBorder)
                            Button { candidates.removeAll { $0.id == candidate.id } } label: { Image(systemName: "trash") }
                                .buttonStyle(ResponsiveButtonStyle(radius: 6)).foregroundStyle(DockStyle.muted).help("Don’t add this one")
                        }
                        KindPicker(kind: $candidate.task.kind) { candidate.task.destination = $0.destination }
                        HStack(spacing: 10) {
                            SubjectField(subject: $candidate.task.subject).frame(maxWidth: 190)
                            DatePicker("Due", selection: $candidate.task.due).labelsHidden()
                                .onChange(of: candidate.task.due) { _, _ in candidate.needsDate = false }
                            Spacer(minLength: 0)
                            Label(candidate.task.destination.shortTitle, systemImage: candidate.task.destination.symbol).font(.caption).foregroundStyle(DockStyle.muted)
                        }
                        if candidate.needsDate {
                            HStack {
                                Label("No date was mentioned.", systemImage: "calendar.badge.exclamationmark").font(.caption).foregroundStyle(DockStyle.warning)
                                Button("Use \(DueText.string(candidate.task.due))") { candidate.needsDate = false }.buttonStyle(SecondaryButtonStyle())
                            }
                        }
                    }
                }
            }
        }
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionLabel(label)
            content()
        }
    }

    private func review() {
        guard !understanding, !dump.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        understanding = true
        localError = nil
        let text = dump
        Task {
            let result = await VoiceTaskAI.extract(text)
            candidates = result.candidates
            notice = result.candidates.isEmpty ? "No assignments found. Try one per line, like “Math worksheet due Friday”." : result.notice
            understanding = false
        }
    }

    private func importFiles(_ urls: [URL]) {
        processingFiles = true
        Task {
            defer { processingFiles = false }
            for url in urls {
                do {
                    let file = try await AttachmentImporter.importFile(url, into: store.attachmentsDirectory)
                    draft.attachments.append(file); imported.append(file)
                } catch { localError = error.localizedDescription }
            }
        }
    }

    private func save() {
        if !talk {
            let previous = store.item(draft.id)?.attachments ?? []
            if store.save(draft) {
                imported = []
                store.cleanUp(previous)
                app.flash(editing ? "Saved" : "Added “\(draft.title.trimmingCharacters(in: .whitespaces))”")
                dismiss()
            }
        } else {
            var saved = Set<UUID>()
            for candidate in candidates {
                if store.save(candidate.task) { saved.insert(candidate.id) } else { break }
            }
            candidates.removeAll { saved.contains($0.id) }
            if candidates.isEmpty { app.flash("Added \(saved.count) \(saved.count == 1 ? "item" : "items")"); dismiss() }
            else { localError = "Some items could not be saved. The ones left are still here." }
        }
    }
}

/// Lets one call site switch between two button styles.
struct AnyButtonStyle: ButtonStyle {
    private let make: (Configuration) -> AnyView
    init<S: ButtonStyle>(_ style: S) { make = { AnyView(style.makeBody(configuration: $0)) } }
    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}

struct KindPicker: View {
    @Binding var kind: WorkKind
    var changed: (WorkKind) -> Void = { _ in }
    var body: some View {
        HStack(spacing: 7) {
            ForEach(WorkKind.allCases) { item in
                Chip(title: item.title, symbol: item.symbol, selected: kind == item, tint: DockStyle.color(item)) { kind = item; changed(item) }
            }
        }
    }
}

/// A text field with your classes one click away.
struct SubjectField: View {
    @Binding var subject: String
    var body: some View {
        HStack(spacing: 6) {
            TextField("e.g. Biology", text: $subject).textFieldStyle(.roundedBorder)
            let classes = SchoolSchedule.subjects
            if !classes.isEmpty {
                Menu {
                    ForEach(classes, id: \.self) { name in Button(name) { subject = name } }
                    Divider()
                    Button("No class") { subject = "" }
                } label: { Image(systemName: "list.bullet") }
                .menuStyle(.borderlessButton).fixedSize().help("Pick one of your classes")
            }
        }
    }
}

/// Date and time with one-click shortcuts for the common answers.
struct DueField: View {
    @Binding var due: Date
    var subject: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            DatePicker("Due", selection: $due).labelsHidden()
            HStack(spacing: 7) {
                Chip(title: "Today", symbol: nil, selected: Calendar.current.isDateInToday(due)) { move(days: 0) }
                Chip(title: "Tomorrow", symbol: nil, selected: Calendar.current.isDateInTomorrow(due)) { move(days: 1) }
                Chip(title: "In a week", symbol: nil, selected: false) { move(days: 7) }
                if let start = SchoolSchedule.classTime(subject: subject, on: due), start != due {
                    Chip(title: "At class time (\(start.formatted(date: .omitted, time: .shortened)))", symbol: "bell", selected: false) { due = start }
                }
            }
        }
    }
    private func move(days: Int) {
        let calendar = Calendar.current
        let time = calendar.dateComponents([.hour, .minute], from: due)
        let day = calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: Date())) ?? Date()
        due = calendar.date(bySettingHour: time.hour ?? 17, minute: time.minute ?? 0, second: 0, of: day) ?? day
    }
}
