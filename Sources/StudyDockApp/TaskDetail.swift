import SwiftUI
import QuickLook
import StudyDockCore

struct TaskDetail: View {
    @EnvironmentObject private var store: StudyStore
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    var taskID: UUID
    @State private var editing: CaptureRequest?
    @State private var preparing = false
    @State private var deleting = false
    @State private var preview: URL?

    var body: some View {
        VStack(spacing: 0) {
            if let task = store.item(taskID) {
                let busy = store.busy.contains(task.id)
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack { KindBadge(kind: task.kind); if !task.subject.isEmpty { Text(task.subject).font(.caption.weight(.semibold)).foregroundStyle(DockStyle.muted) }; Spacer() }
                        Text(task.title).font(.system(size: 26, weight: .semibold, design: .rounded)).strikethrough(task.completed)
                        Label(task.due.formatted(date: .complete, time: .shortened), systemImage: "clock").font(.subheadline)
                            .foregroundStyle(task.due < Date() && !task.completed ? DockStyle.danger : DockStyle.ink)
                        HStack(spacing: 10) {
                            Button { preparing = true } label: { Label("Start a focus session", systemImage: "timer") }
                                .buttonStyle(PrimaryButtonStyle()).disabled(store.focus != nil || task.completed)
                            Button { CardDockOpener.study(task, app: app, upcoming: store.active) } label: { Label("Flashcards", systemImage: "rectangle.on.rectangle.angled") }
                                .buttonStyle(SecondaryButtonStyle()).help("Study this in CardDock, the flashcard app")
                            Button { store.toggleCompleted(task.id) } label: { Label(task.completed ? "Mark as not done" : "Mark as done", systemImage: task.completed ? "arrow.uturn.backward" : "checkmark") }
                                .buttonStyle(SecondaryButtonStyle()).disabled(busy)
                        }
                        apple(task, busy: busy)
                        if !task.notes.isEmpty {
                            DockCard { VStack(alignment: .leading, spacing: 8) { SectionLabel("Notes and instructions"); Text(task.notes).font(.body).textSelection(.enabled) } }
                        }
                        if !task.attachments.isEmpty {
                            SectionLabel("Files")
                            ForEach(task.attachments) { file in
                                Button { preview = store.attachmentURL(file) } label: {
                                    DockCard(padding: 12) {
                                        HStack {
                                            Image(systemName: "doc.text").font(.title3).foregroundStyle(DockStyle.accent)
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(file.name).font(.subheadline)
                                                if let note = file.note { Text(note).font(.caption).foregroundStyle(DockStyle.muted) }
                                            }
                                            Spacer(); Image(systemName: "eye").foregroundStyle(DockStyle.muted)
                                        }
                                    }
                                }.buttonStyle(ResponsiveButtonStyle(radius: 16)).help("Preview this file")
                            }
                        }
                    }.padding(22)
                }
                Divider()
                HStack {
                    Button(role: .destructive) { deleting = true } label: { Label("Delete", systemImage: "trash") }.buttonStyle(SecondaryButtonStyle()).disabled(busy)
                    Spacer()
                    Button { editing = CaptureRequest(draft: task, editing: true) } label: { Label("Edit", systemImage: "pencil") }.buttonStyle(SecondaryButtonStyle()).disabled(busy)
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).buttonStyle(PrimaryButtonStyle())
                }.padding(.horizontal, 22).padding(.vertical, 14)
                .sheet(item: $editing) { request in CaptureView(request: request).environmentObject(store).environmentObject(app) }
                .onChange(of: editing == nil) { _, closed in app.editingInDetail = !closed }
                .sheet(isPresented: $preparing) { BriefView(taskID: task.id).environmentObject(store).environmentObject(app) }
                .quickLookPreview($preview)
                .confirmationDialog("Delete “\(task.title)”?", isPresented: $deleting, titleVisibility: .visible) {
                    Button(task.externalID == nil ? "Delete" : "Delete, and remove from \(task.exportedDestination?.shortTitle ?? "Apple’s app")", role: .destructive) {
                        Task { if await store.delete(taskID) { dismiss() } }
                    }
                } message: { Text("This can’t be undone.") }
            } else {
                Text("This item is no longer in your library.").padding(40)
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction).padding(.bottom, 20)
            }
        }
        .dockSheet(width: 580, height: 640)
    }

    /// Where the item lives in Apple's apps, with one-click ways to move it or take it out.
    private func apple(_ task: Schoolwork, busy: Bool) -> some View {
        DockCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel("Calendar and Reminders")
                HStack(spacing: 10) {
                    Image(systemName: task.externalID != nil ? (task.exportedDestination ?? .none).symbol : "tray").font(.title3).foregroundStyle(DockStyle.accent).frame(width: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        if busy { Text("Updating…").font(.subheadline.weight(.medium)) }
                        else if task.externalID != nil, let place = task.exportedDestination {
                            Text("In Apple \(place.shortTitle)").font(.subheadline.weight(.medium))
                            if let last = task.lastExportedAt { Text("Last updated \(last.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(DockStyle.muted) }
                        } else if task.destination == .none {
                            Text("Only in StudyDock").font(.subheadline.weight(.medium))
                            Text("Not in Calendar or Reminders.").font(.caption).foregroundStyle(DockStyle.muted)
                        } else {
                            Text("Not in \(task.destination.shortTitle) yet").font(.subheadline.weight(.medium))
                            Text(store.snapshot.automaticExport ? "It will be added shortly." : "Automatic sending is off.").font(.caption).foregroundStyle(DockStyle.muted)
                        }
                    }
                    Spacer()
                    if busy { ProgressView().controlSize(.small) }
                }
                if let error = task.syncError { Label(error, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(DockStyle.warning).fixedSize(horizontal: false, vertical: true) }
                HStack(spacing: 8) {
                    if task.externalID != nil, let place = task.exportedDestination {
                        Button { Task { if await store.unlink(task.id) { app.flash("Removed from \(place.shortTitle)") } } } label: { Label("Remove from \(place.shortTitle)", systemImage: "minus.circle") }
                        let other: ExportDestination = place == .calendar ? .reminders : .calendar
                        Button { store.send(task.id, to: other) } label: { Label("Move to \(other.shortTitle)", systemImage: other.symbol) }
                        Button { Task { await store.sync(task.id) } } label: { Label("Update now", systemImage: "arrow.triangle.2.circlepath") }
                    } else {
                        Button { store.send(task.id, to: .reminders) } label: { Label("Add to Reminders", systemImage: "checklist") }
                        Button { store.send(task.id, to: .calendar) } label: { Label("Add to Calendar", systemImage: "calendar") }
                    }
                }.buttonStyle(SecondaryButtonStyle()).disabled(busy || store.demo)
            }
        }
    }
}
