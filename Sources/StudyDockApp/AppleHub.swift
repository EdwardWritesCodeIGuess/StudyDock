import SwiftUI
import StudyDockCore

/// Shows whether Calendar or Reminders access is on, with the one button that fixes it.
struct AccessRow: View {
    var destination: ExportDestination
    var refresh: () -> Void = {}
    @EnvironmentObject private var store: StudyStore
    @State private var state: AccessState = .undecided

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: destination.symbol).font(.title3).foregroundStyle(DockStyle.accent).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text("Apple \(destination.shortTitle)").font(.system(size: 13, weight: .medium))
                Text(caption).font(.caption).foregroundStyle(state == .denied ? DockStyle.warning : DockStyle.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            switch state {
            case .granted: Label("Connected", systemImage: "checkmark.circle.fill").font(.caption.weight(.semibold)).foregroundStyle(DockStyle.accent)
            case .undecided:
                Button("Connect") { Task { _ = await store.integration.request(destination); update(); refresh() } }.buttonStyle(PrimaryButtonStyle()).disabled(store.demo)
            case .denied:
                Button("Open System Settings") { AppleIntegration.openPrivacySettings(destination == .calendar ? "Calendars" : "Reminders") }.buttonStyle(SecondaryButtonStyle())
            }
        }
        .padding(12)
        .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(DockStyle.line, lineWidth: 0.8))
        .onAppear(perform: update)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in update(); refresh() }
    }

    private var caption: String {
        switch state {
        case .granted: return destination == .calendar ? "Quizzes, tests, and projects can go here." : "Homework can go here."
        case .undecided: return "Not connected yet. macOS will ask once."
        case .denied: return "Access is turned off. Switch StudyDock on under Privacy & Security → \(destination == .calendar ? "Calendars" : "Reminders") (choose Full Access)."
        }
    }
    private func update() { state = store.demo ? .granted : AppleIntegration.access(destination) }
}

struct AppleHubPage: View {
    @EnvironmentObject private var store: StudyStore
    @EnvironmentObject private var app: AppState
    @State private var source: ExportDestination = .calendar
    @State private var external: [ExternalItem] = []
    @State private var chosen = Set<String>()
    @State private var loading = false
    @State private var loadError: String?
    @State private var removingAll = false

    private var unsent: [Schoolwork] { store.active.filter { $0.externalID == nil } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Calendar & Reminders").font(.system(size: 30, weight: .semibold, design: .rounded))
                    Text("See what StudyDock has put in Apple’s apps, take anything back out, send more, or bring existing events and reminders in.")
                        .font(.subheadline).foregroundStyle(DockStyle.muted)
                }
                HStack(spacing: 12) { AccessRow(destination: .calendar) { load() }; AccessRow(destination: .reminders) { load() } }

                // In Apple's apps now
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        SectionLabel("In Apple’s apps now · \(store.linked.count)")
                        Spacer()
                        if !store.linked.isEmpty {
                            Button { removingAll = true } label: { Label("Take everything out…", systemImage: "minus.circle") }.buttonStyle(SecondaryButtonStyle())
                        }
                    }
                    if store.linked.isEmpty {
                        DockCard(padding: 14) { Hint("Nothing from StudyDock is in Calendar or Reminders right now.") }
                    }
                    ForEach(store.linked) { task in
                        let place = task.exportedDestination ?? .none
                        line(icon: place.symbol, title: task.title, detail: "\(place.shortTitle) · \(DueText.string(task.due))", open: task.id) {
                            Button { Task { if await store.unlink(task.id) { app.flash("Removed from \(place.shortTitle)") } } } label: { Label("Remove from \(place.shortTitle)", systemImage: "minus.circle") }
                                .buttonStyle(SecondaryButtonStyle()).disabled(store.busy.contains(task.id))
                                .help("Deletes the \(place == .calendar ? "event" : "reminder"). The schoolwork stays in StudyDock.")
                        }
                    }
                    Hint("Removing takes the event or reminder out of Apple’s app. Your schoolwork stays in StudyDock.")
                }

                // Not sent yet
                if !unsent.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel("Only in StudyDock · \(unsent.count)")
                        ForEach(unsent) { task in
                            line(icon: "tray", title: task.title, detail: "\(task.kind.title) · \(DueText.string(task.due))", open: task.id) {
                                Button { store.send(task.id, to: .reminders) } label: { Label("Reminders", systemImage: "checklist") }.buttonStyle(SecondaryButtonStyle()).help("Add to Apple Reminders")
                                Button { store.send(task.id, to: .calendar) } label: { Label("Calendar", systemImage: "calendar") }.buttonStyle(SecondaryButtonStyle()).help("Add to Apple Calendar")
                            }.disabled(store.busy.contains(task.id) || store.demo)
                        }
                    }
                }

                // Bring in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        SectionLabel("Bring into StudyDock")
                        Spacer()
                        Picker("Source", selection: $source) {
                            Label("Calendar · next 30 days", systemImage: "calendar").tag(ExportDestination.calendar)
                            Label("Reminders · not finished", systemImage: "checklist").tag(ExportDestination.reminders)
                        }.pickerStyle(.segmented).labelsHidden().fixedSize()
                    }
                    if loading { HStack { ProgressView().controlSize(.small); Hint("Looking…") } }
                    if let loadError { Label(loadError, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(DockStyle.warning) }
                    if !loading && loadError == nil && external.isEmpty {
                        DockCard(padding: 14) { Hint(source == .calendar ? "No upcoming events found in the next 30 days." : "No open reminders found.") }
                    }
                    ForEach(external) { item in
                        let already = isImported(item)
                        Button { if chosen.contains(item.id) { chosen.remove(item.id) } else { chosen.insert(item.id) } } label: {
                            HStack(spacing: 12) {
                                Image(systemName: already ? "checkmark.circle" : chosen.contains(item.id) ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 17)).foregroundStyle(chosen.contains(item.id) ? DockStyle.accent : DockStyle.muted)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                                    Text([item.list, item.date.map { DueText.string($0) } ?? "No date"].filter { !$0.isEmpty }.joined(separator: " · ") + (already ? " · already in StudyDock" : ""))
                                        .font(.caption).foregroundStyle(DockStyle.muted)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 11))
                            .overlay(RoundedRectangle(cornerRadius: 11).stroke(chosen.contains(item.id) ? DockStyle.accent : DockStyle.line, lineWidth: 0.8))
                        }.buttonStyle(ResponsiveButtonStyle(radius: 11)).disabled(already)
                    }
                    if !external.isEmpty {
                        HStack {
                            Button(chosen.isEmpty ? "Select all" : "Select none") {
                                chosen = chosen.isEmpty ? Set(external.filter { !isImported($0) }.map(\.id)) : []
                            }.buttonStyle(SecondaryButtonStyle())
                            Spacer()
                            Button { bringIn() } label: { Label("Add \(chosen.count) to StudyDock", systemImage: "square.and.arrow.down") }
                                .buttonStyle(PrimaryButtonStyle()).disabled(chosen.isEmpty || store.readOnly)
                        }
                        Hint("This makes a copy in StudyDock. The original event or reminder is left exactly as it is.")
                    }
                }
            }
            .padding(26).frame(maxWidth: 980).frame(maxWidth: .infinity)
        }
        .onAppear(perform: load)
        .onChange(of: source) { _, _ in chosen = []; load() }
        .confirmationDialog("Take StudyDock’s items out of Apple’s apps?", isPresented: $removingAll, titleVisibility: .visible) {
            let events = store.linked.filter { $0.exportedDestination == .calendar }.count
            let reminders = store.linked.filter { $0.exportedDestination == .reminders }.count
            if events > 0 { Button("Remove \(events) from Calendar", role: .destructive) { removeAll(.calendar) } }
            if reminders > 0 { Button("Remove \(reminders) from Reminders", role: .destructive) { removeAll(.reminders) } }
            if events > 0 && reminders > 0 { Button("Remove all \(events + reminders)", role: .destructive) { removeAll(nil) } }
        } message: { Text("Only events and reminders that StudyDock created are removed. Your schoolwork stays in StudyDock.") }
    }

    private func line<Trailing: View>(icon: String, title: String, detail: String, open: UUID, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(DockStyle.accent).frame(width: 22)
            Button { app.detail = TaskRef(id: open) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Text(detail).font(.caption).foregroundStyle(DockStyle.muted)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
            trailing()
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(DockStyle.line, lineWidth: 0.8))
    }

    private func isImported(_ item: ExternalItem) -> Bool {
        store.tasks.contains { task in
            task.title == item.title && (item.date == nil || abs(task.due.timeIntervalSince(item.date ?? task.due)) < 60)
        }
    }

    private func load() {
        loadError = nil
        if store.demo {
            let now = Date()
            external = source == .calendar
                ? [ExternalItem(id: "d1", title: "Chemistry lab report due", date: now.addingTimeInterval(2 * 86400), source: .calendar, list: "School", notes: ""),
                   ExternalItem(id: "d2", title: "Orchestra rehearsal", date: now.addingTimeInterval(4 * 86400), source: .calendar, list: "Home", notes: "")]
                : [ExternalItem(id: "d3", title: "Finish history outline", date: now.addingTimeInterval(86400), source: .reminders, list: "Reminders", notes: "")]
            return
        }
        guard AppleIntegration.access(source) == .granted else { external = []; return }
        loading = true
        let wanted = source
        Task {
            do {
                let found = try await store.integration.external(wanted, days: 30)
                if wanted == source { external = found }
            } catch { if wanted == source { external = []; loadError = error.localizedDescription } }
            loading = false
        }
    }

    private func bringIn() {
        let added = store.importExternal(external.filter { chosen.contains($0.id) })
        chosen = []
        app.flash("Added \(added) \(added == 1 ? "item" : "items") to StudyDock")
    }

    private func removeAll(_ destination: ExportDestination?) {
        Task {
            let removed = await store.unlinkAll(destination)
            app.flash("Removed \(removed) \(removed == 1 ? "item" : "items") from Apple’s apps")
        }
    }
}
