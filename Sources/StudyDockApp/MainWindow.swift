import SwiftUI
import StudyDockCore

struct MainWindow: View {
    @EnvironmentObject private var store: StudyStore
    @EnvironmentObject private var app: AppState
    @AppStorage("welcomed") private var welcomed = false

    var body: some View {
        NavigationSplitView {
            Sidebar().navigationSplitViewColumnWidth(min: 210, ideal: 230, max: 270)
        } detail: {
            ZStack(alignment: .bottom) {
                DockStyle.paper.ignoresSafeArea()
                if Preview.page == "menubar" && store.demo {
                    MenuBarPanel().clipShape(RoundedRectangle(cornerRadius: 12)).shadow(radius: 12).frame(maxHeight: .infinity)
                } else {
                switch app.page {
                case .apple: AppleHubPage()
                case .settings: SettingsPage()
                case .help: HelpPage()
                default: ListPage(page: app.page)
                }
                }
                if let toast = app.toast {
                    Label(toast, systemImage: "checkmark.circle.fill")
                        .font(.system(.subheadline, design: .rounded, weight: .medium))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .foregroundStyle(DockStyle.onAccent)
                        .background(DockStyle.accent, in: Capsule())
                        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                        .padding(.bottom, 18)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.2), value: app.toast)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { app.capture = CaptureRequest(talk: true, dictate: true) } label: { Label("Dictate", systemImage: "mic") }
                        .help("Dictate schoolwork (⇧⌘D)")
                    Button { app.capture = CaptureRequest() } label: { Label("Add Schoolwork", systemImage: "plus") }
                        .help("Add schoolwork (⌘N)")
                }
            }
            .searchable(text: $app.query, placement: .toolbar, prompt: "Search schoolwork")
            .toolbarBackground(DockStyle.paper, for: .windowToolbar)
        }
        .sheet(item: $app.capture) { request in CaptureView(request: request).environmentObject(store).environmentObject(app) }
        .sheet(item: $app.detail) { ref in TaskDetail(taskID: ref.id).environmentObject(store).environmentObject(app) }
        .sheet(item: $app.brief) { ref in BriefView(taskID: ref.id).environmentObject(store).environmentObject(app) }
        .sheet(isPresented: $app.showingFocus) { FocusView().environmentObject(store) }
        .sheet(isPresented: $app.showingWelcome) { WelcomeView().environmentObject(store).environmentObject(app) }
        .sheet(item: $app.cardPick) { request in CardPickView(request: request).environmentObject(store).environmentObject(app) }
        .alert("CardDock isn’t installed", isPresented: $app.cardDockMissing) {
            Button("Get CardDock") { NSWorkspace.shared.open(CardDockLink.downloadPage) }
            Button("Not Now", role: .cancel) {}
        } message: { Text("CardDock is the free flashcard app that works with StudyDock. Install it to study any quiz or test with flashcards, practice tests, and games.") }
        .alert("StudyDock", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
            Button("OK", role: .cancel) { store.message = nil }
        } message: { Text(store.message ?? "") }
        .onOpenURL(perform: handle)
        .onChange(of: app.capture == nil) { _, _ in app.resumeWaiting() }
        .onChange(of: app.editingInDetail) { _, _ in app.resumeWaiting() }
        .onChange(of: app.query) { _, query in
            // Searching from Settings or Help jumps to the list that can show results.
            if !query.isEmpty, [.apple, .settings, .help].contains(app.page) { app.page = .all }
        }
        .onAppear {
            Preview.apply(to: app, store: store)
            if !welcomed && !store.demo { app.showingWelcome = true }
        }
    }

    /// `studydock://task/<id>` opens an item. `add`, `pick`, `upcoming`, and `cards` come from
    /// CardDock (see CardDockLink).
    private func handle(_ url: URL) {
        if Preview.debug(url, app: app, store: store) { return }
        defer { Preview.trace(url, store: store) }
        // A new link replaces an old notice, so the notice can't hold the link's sheet back.
        let alerting = store.message != nil
        func receive(_ show: @escaping @MainActor () -> Void) {
            if alerting && app.capture == nil && !app.editingInDetail { store.message = nil }
            app.receive(closedAlert: alerting, show)
        }
        switch CardDockLink.parse(url) {
        case .add(let draft)?:
            // CardDock planned a review session. If it was already added, show it instead.
            if store.item(draft.id) != nil { receive { app.detail = TaskRef(id: draft.id) } }
            else { receive { app.capture = CaptureRequest(draft: draft) } }
        case .pick(let deck, let name, let subject)?:
            receive { app.cardPick = CardPickRequest(deck: deck, name: name, subject: subject) }
        case .upcoming?:
            // CardDock asked what's coming up. Answer in the background and change nothing here.
            CardDockOpener.open(CardDockLink.upcoming(store.active), quietly: true)
        case .cards(let id)?:
            if let task = store.item(id) { CardDockOpener.study(task, app: app, upcoming: store.active) }
            else { receive { store.message = "That item is no longer in StudyDock. It may have been deleted." } }
        case nil:
            guard url.scheme == "studydock", url.host == "task", let id = UUID(uuidString: url.lastPathComponent) else { return }
            if store.item(id) != nil { receive { app.detail = TaskRef(id: id) } }
            else { receive { store.message = "That item is no longer in StudyDock. It may have been deleted." } }
        }
    }
}

/// `--demo --page <name> --snapshot <file.png>` renders one screen to an image and quits. Used to check the UI.
@MainActor
enum Preview {
    static func value(_ flag: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: flag), args.indices.contains(index + 1) else { return nil }
        return args[index + 1]
    }
    static var page: String? { value("--page") }

    static func apply(to app: AppState, store: StudyStore) {
        guard store.demo else { return }
        switch page {
        case "capture": app.capture = CaptureRequest()
        case "talk": app.capture = CaptureRequest(talk: true)
        case "detail": app.detail = store.tasks.first.map { TaskRef(id: $0.id) }
        case "brief": app.brief = store.tasks.first.map { TaskRef(id: $0.id) }
        case "welcome": app.showingWelcome = true
        case "focus":
            if let first = store.tasks.first { store.startFocus(first, minutes: 25) }
        case let name?: if let page = Page(rawValue: name) { app.page = page }
        default: break
        }
        guard let path = value("--snapshot") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") ?? false }) else { NSApp.terminate(nil); return }
            let target = window.attachedSheet ?? window
            if let view = target.contentView?.superview ?? target.contentView, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: bitmap)
                if let png = bitmap.representation(using: .png, properties: [:]) { try? png.write(to: URL(fileURLWithPath: path)) }
            }
            NSApp.terminate(nil)
        }
    }

    // MARK: Link tracing

    /// `--demo --trace <folder>`: after each link arrives, saves a picture of every open window and
    /// writes a line to trace.log. Used to check the CardDock links end to end without clicking.
    /// Trace mode only: `studydock://debug/close` closes the main window (to test links that arrive
    /// while StudyDock lives only in the menu bar), `debug/cancel` closes sheets as Cancel would,
    /// `debug/send?url=…` sends a link to CardDock the way the buttons do, `debug/snap` takes pictures.
    static var traceFolder: URL? {
        guard ProcessInfo.processInfo.arguments.contains("--demo"), let path = value("--trace") else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }
    private static var traced = 0

    static func debug(_ url: URL, app: AppState, store: StudyStore) -> Bool {
        guard traceFolder != nil, url.host == "debug" else { return false }
        switch url.lastPathComponent {
        case "close":
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                NSApp.windows.filter { $0.identifier?.rawValue.hasPrefix("main") ?? false }.forEach { $0.performClose(nil) }
            }
        case "cancel": app.capture = nil; app.detail = nil; app.cardPick = nil
        case "send":
            if let text = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "url" })?.value,
               let link = URL(string: text), !CardDockOpener.open(link) { app.cardDockMissing = true }
        default: break
        }
        trace(url, store: store)
        return true
    }

    static func trace(_ url: URL, store: StudyStore) {
        guard let folder = traceFolder else { return }
        traced += 1
        let name = String(format: "%02d-%@", traced, url.host ?? "link")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var lines: [String] = []
            let windows = NSApp.windows.filter { $0.isVisible && $0.frame.width > 300 }
            for (index, window) in windows.enumerated() {
                let kind = window.sheetParent != nil ? "sheet" : "window"
                lines.append("\(kind) \(window.identifier?.rawValue ?? "-") \(Int(window.frame.width))x\(Int(window.frame.height)) key=\(window.isKeyWindow)")
                guard let view = window.contentView?.superview ?? window.contentView,
                      let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: bitmap)
                try? bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name)-\(index)-\(kind).png"))
            }
            let line = "\(name) active=\(NSApp.isActive) \(windows.isEmpty ? "no windows" : lines.joined(separator: "; ")) <- \(url.absoluteString.prefix(140))\n"
            let state = store.tasks.map { "\($0.id.uuidString) \($0.kind.rawValue) \($0.title) | \($0.subject) | due=\(ISO8601DateFormatter().string(from: $0.due)) min=\($0.minutes)" }.joined(separator: "\n")
            try? Data((state + "\n").utf8).write(to: folder.appendingPathComponent("state.txt"))
            let log = folder.appendingPathComponent("trace.log")
            if let handle = try? FileHandle(forWritingTo: log) { handle.seekToEndOfFile(); handle.write(Data(line.utf8)); try? handle.close() }
            else { try? Data(line.utf8).write(to: log) }
        }
    }
}

struct Sidebar: View {
    @EnvironmentObject private var store: StudyStore
    @EnvironmentObject private var app: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 9) {
                Image(systemName: "square.stack.3d.up.fill").font(.title3).foregroundStyle(DockStyle.accent)
                Text("StudyDock").font(.system(size: 20, weight: .bold, design: .rounded))
            }.padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 16)

            SectionLabel("Schoolwork").padding(.horizontal, 10).padding(.bottom, 4)
            row(.today, count: store.dueTodayCount, urgent: true)
            row(.upcoming, count: store.active.count)
            row(.all, count: store.tasks.count)
            row(.done, count: nil)

            SectionLabel("Apple apps").padding(.horizontal, 10).padding(.top, 18).padding(.bottom, 4)
            row(.apple, count: store.linked.count)

            Spacer(minLength: 12)
            if let session = store.focus {
                Button { app.showingFocus = true } label: {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        VStack(alignment: .leading, spacing: 5) {
                            Label(session.end == nil ? "Paused" : "Focusing", systemImage: session.end == nil ? "pause.circle" : "timer").font(.caption.weight(.semibold))
                            Text(FocusView.clock(session.remaining(at: context.date))).font(.system(size: 24, weight: .medium, design: .rounded)).monospacedDigit()
                            Text(session.title).font(.caption).lineLimit(1).foregroundStyle(DockStyle.muted)
                        }
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(DockStyle.soft, in: RoundedRectangle(cornerRadius: 14))
                    }
                }.buttonStyle(ResponsiveButtonStyle(radius: 14)).help("Show the focus timer")
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    Label("Focused today", systemImage: "hourglass").font(.caption.weight(.semibold))
                    Text("\(store.todayFocusMinutes) min").font(.system(size: 22, weight: .medium, design: .rounded))
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(DockStyle.soft.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
            }
            Divider().padding(.vertical, 8)
            row(.settings, count: nil)
            row(.help, count: nil)
        }
        .padding(12)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(DockStyle.paper)
    }

    private func row(_ page: Page, count: Int?, urgent: Bool = false) -> some View {
        let selected = app.page == page
        return Button { app.page = page } label: {
            HStack(spacing: 10) {
                Image(systemName: page.symbol).frame(width: 20)
                Text(page.title)
                Spacer(minLength: 4)
                if let count, count > 0 {
                    Text("\(count)").font(.caption.weight(.semibold)).monospacedDigit()
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .foregroundStyle(urgent ? DockStyle.onAccent : DockStyle.muted)
                        .background(urgent ? DockStyle.accent : DockStyle.line.opacity(0.7), in: Capsule())
                }
            }
            .font(.system(size: 13, weight: selected ? .semibold : .regular))
            .padding(.horizontal, 10).padding(.vertical, 8)
            .foregroundStyle(selected ? DockStyle.ink : DockStyle.muted)
            .background(selected ? DockStyle.soft : Color.clear, in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(ResponsiveButtonStyle(radius: 9))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ListPage: View {
    var page: Page
    @EnvironmentObject private var store: StudyStore
    @EnvironmentObject private var app: AppState
    @State private var kind: WorkKind?

    private var visible: [Schoolwork] {
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: Date())
        let dayAfterTomorrow = calendar.date(byAdding: .day, value: 2, to: startOfToday) ?? Date()
        return store.tasks.filter { task in
            let onPage: Bool
            switch page {
            case .done: onPage = task.completed
            case .all: onPage = true
            case .upcoming: onPage = !task.completed && task.due >= startOfToday
            default: onPage = !task.completed && task.due < dayAfterTomorrow
            }
            // A search looks through everything on any page.
            let scope = app.query.isEmpty ? onPage : (page == .done ? task.completed : true)
            return scope && (kind == nil || task.kind == kind)
                && (app.query.isEmpty || [task.title, task.subject, task.notes].joined(separator: " ").localizedCaseInsensitiveContains(app.query))
        }
    }

    private var groups: [(title: String, items: [Schoolwork])] {
        let calendar = Calendar.current
        let now = Date()
        let weekOut = calendar.date(byAdding: .day, value: 7, to: calendar.startOfDay(for: now)) ?? now
        func bucket(_ task: Schoolwork) -> Int {
            if task.completed { return 5 }
            if calendar.isDateInToday(task.due) { return 1 }
            if task.due < now { return 0 }
            if calendar.isDateInTomorrow(task.due) { return 2 }
            return task.due < weekOut ? 3 : 4
        }
        let titles = ["Overdue", "Today", "Tomorrow", "This week", "Later", "Done"]
        return (0..<titles.count).compactMap { index in
            let items = visible.filter { bucket($0) == index }.sorted { index == 5 ? $0.due > $1.due : $0.due < $1.due }
            return items.isEmpty ? nil : (titles[index], items)
        }
    }

    private var subtitle: String {
        switch page {
        case .today: return "What needs you now, plus tomorrow so nothing sneaks up."
        case .upcoming: return "Everything still ahead of you, in order."
        case .all: return "Every item, finished or not."
        default: return "Finished work. Nice going."
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day()).uppercased())
                        .font(.system(size: 10, weight: .semibold)).tracking(1.6).foregroundStyle(DockStyle.muted)
                    Text(app.query.isEmpty ? page.title : "Results for “\(app.query)”").font(.system(size: 30, weight: .semibold, design: .rounded))
                    Text(subtitle).font(.subheadline).foregroundStyle(DockStyle.muted)
                }
                if store.readOnly {
                    Label("Your library is read-only because the saved file could not be read. Nothing will be changed.", systemImage: "lock")
                        .font(.caption).foregroundStyle(DockStyle.warning)
                }
                if page != .done { QuickAddBar() }
                if page == .today && app.query.isEmpty { summary }
                if !store.tasks.isEmpty {
                    HStack(spacing: 7) {
                        Chip(title: "All types", symbol: nil, selected: kind == nil) { kind = nil }
                        ForEach(WorkKind.allCases) { item in
                            Chip(title: item.title, symbol: item.symbol, selected: kind == item, tint: DockStyle.color(item)) { kind = kind == item ? nil : item }
                        }
                        Spacer()
                        Text("\(visible.count) \(visible.count == 1 ? "item" : "items")").font(.caption).foregroundStyle(DockStyle.muted)
                    }
                }
                if visible.isEmpty { empty }
                ForEach(groups, id: \.title) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            SectionLabel(group.title)
                            Text("\(group.items.count)").font(.system(size: 10, weight: .bold)).foregroundStyle(group.title == "Overdue" ? DockStyle.danger : DockStyle.muted)
                        }
                        ForEach(group.items) { task in WorkRow(task: task) }
                    }
                }
            }
            .padding(26).frame(maxWidth: 980).frame(maxWidth: .infinity)
        }
    }

    private var summary: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 12) {
                Label(store.active.isEmpty ? "ALL CLEAR" : "A GOOD PLACE TO START", systemImage: "sparkle").font(.system(size: 10, weight: .bold)).tracking(1.4).opacity(0.75)
                Text(store.active.first?.title ?? "Nothing waiting on you.").font(.system(size: 21, weight: .semibold, design: .rounded)).lineLimit(2)
                if let first = store.active.first {
                    Text("\(first.subject.isEmpty ? first.kind.title : first.subject) · \(DueText.string(first.due))").font(.subheadline).opacity(0.75)
                    Button { if store.focus != nil { app.showingFocus = true } else { app.brief = TaskRef(id: first.id) } } label: {
                        Label(store.focus != nil ? "Show focus timer" : "Plan a focus session", systemImage: "timer")
                    }.buttonStyle(PrimaryButtonStyle(light: true))
                } else {
                    Text("Add something above, or enjoy the quiet.").font(.subheadline).opacity(0.75)
                }
            }
            .padding(20).frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
            .foregroundStyle(.white).background(DockStyle.hero, in: RoundedRectangle(cornerRadius: 18))

            VStack(spacing: 12) {
                metric("Due today", value: "\(store.active.filter { Calendar.current.isDateInToday($0.due) }.count)", symbol: "sun.max")
                metric("Overdue", value: "\(store.active.filter { $0.due < Date() && !Calendar.current.isDateInToday($0.due) }.count)", symbol: "exclamationmark.circle")
            }.frame(width: 150)
            VStack(spacing: 12) {
                metric("To do", value: "\(store.active.count)", symbol: "tray")
                metric("Focused", value: "\(store.todayFocusMinutes)m", symbol: "hourglass")
            }.frame(width: 150)
        }
    }

    private func metric(_ label: String, value: String, symbol: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(value).font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
                Text(label).font(.caption).foregroundStyle(DockStyle.muted)
            }
            Spacer(minLength: 0)
            Image(systemName: symbol).foregroundStyle(DockStyle.accent)
        }
        .padding(14).frame(maxWidth: .infinity, minHeight: 69)
        .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(DockStyle.line, lineWidth: 0.8))
        .accessibilityElement(children: .combine)
    }

    private var empty: some View {
        DockCard {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: app.query.isEmpty && kind == nil ? "tray" : "magnifyingglass").font(.title).foregroundStyle(DockStyle.accent)
                if !app.query.isEmpty || kind != nil {
                    Text("Nothing matches.").font(.headline)
                    Text("Try a shorter search or clear the type filter.").font(.subheadline).foregroundStyle(DockStyle.muted)
                    Button("Clear search and filter") { app.query = ""; kind = nil }.buttonStyle(SecondaryButtonStyle())
                } else if page == .done {
                    Text("Nothing finished yet.").font(.headline)
                    Text("Check off an item and it lands here.").font(.subheadline).foregroundStyle(DockStyle.muted)
                } else if store.tasks.isEmpty {
                    Text("Give your schoolwork a home.").font(.headline)
                    Text("Type an assignment in the box above and press Return, or talk through everything at once.").font(.subheadline).foregroundStyle(DockStyle.muted)
                    HStack {
                        Button { app.capture = CaptureRequest() } label: { Label("Add an item", systemImage: "plus") }.buttonStyle(PrimaryButtonStyle())
                        Button { app.capture = CaptureRequest(talk: true, dictate: true) } label: { Label("Dictate", systemImage: "mic") }.buttonStyle(SecondaryButtonStyle())
                    }
                } else {
                    Text(page == .today ? "Nothing due today or tomorrow." : "Nothing here.").font(.headline)
                    Text("Check Upcoming to see what’s further out.").font(.subheadline).foregroundStyle(DockStyle.muted)
                    if page == .today { Button("Go to Upcoming") { app.page = .upcoming }.buttonStyle(SecondaryButtonStyle()) }
                }
            }
        }
    }
}

/// One line in, one item out: "Bio quiz Friday 9am" + Return.
struct QuickAddBar: View {
    var compact = false
    @EnvironmentObject private var store: StudyStore
    @EnvironmentObject private var app: AppState
    @State private var text = ""
    @FocusState private var focused: Bool

    private var preview: CaptureCandidate? {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : store.interpret(text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(DockStyle.accent)
                TextField(compact ? "Add: “Bio quiz Friday 9am”" : "Add schoolwork. Try “Bio quiz Friday 9am” and press Return", text: $text)
                    .textFieldStyle(.plain).font(.system(size: 14)).focused($focused)
                    .onSubmit(add)
                    .accessibilityLabel("Quick add schoolwork")
                if !text.isEmpty {
                    Button("Add", action: add).buttonStyle(PrimaryButtonStyle()).disabled(store.readOnly)
                } else if !compact {
                    Button { app.capture = CaptureRequest() } label: { Label("More options", systemImage: "slider.horizontal.3") }
                        .buttonStyle(.plain).font(.caption).foregroundStyle(DockStyle.muted).help("Open the full form (⌘N)")
                }
            }
            .padding(.horizontal, 14).padding(.vertical, text.isEmpty ? 12 : 7)
            .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).stroke(focused ? DockStyle.accent : DockStyle.line, lineWidth: focused ? 1.5 : 0.8))

            if let preview {
                HStack(spacing: 8) {
                    KindBadge(kind: preview.task.kind)
                    if !preview.task.subject.isEmpty { Text(preview.task.subject).fontWeight(.medium) }
                    Label(DueText.string(preview.task.due) + (preview.needsDate ? " (no date given)" : ""), systemImage: "calendar")
                        .foregroundStyle(preview.needsDate ? DockStyle.warning : DockStyle.muted)
                    if !compact { Label(store.snapshot.automaticExport ? preview.task.destination.shortTitle : "Only StudyDock", systemImage: preview.task.destination.symbol) }
                    Spacer(minLength: 0)
                    if !compact {
                        Button("Edit details…") { app.capture = CaptureRequest(draft: preview.task); text = "" }.buttonStyle(.plain).foregroundStyle(DockStyle.accent)
                    }
                }
                .font(.caption).foregroundStyle(DockStyle.muted).padding(.horizontal, 4)
            }
        }
    }

    private func add() {
        guard let added = store.quickAdd(text) else { return }
        text = ""
        app.flash("Added “\(added.title)” for \(DueText.string(added.due))")
    }
}

struct WorkRow: View {
    var task: Schoolwork
    @EnvironmentObject private var store: StudyStore
    @EnvironmentObject private var app: AppState
    @State private var hovered = false
    @State private var deleting = false

    private var busy: Bool { store.busy.contains(task.id) }
    private var overdue: Bool { task.due < Date() && !task.completed }

    var body: some View {
        HStack(spacing: 12) {
            Button { store.toggleCompleted(task.id) } label: {
                Image(systemName: task.completed ? "checkmark.circle.fill" : "circle").font(.system(size: 21, weight: .light))
                    .foregroundStyle(task.completed ? DockStyle.accent : DockStyle.muted.opacity(0.7))
            }
            .buttonStyle(ResponsiveButtonStyle(radius: 12)).disabled(busy)
            .accessibilityLabel(task.completed ? "Mark as not done" : "Mark as done")
            .help(task.completed ? "Mark as not done" : "Mark as done")

            Button { app.detail = TaskRef(id: task.id) } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(task.title).font(.system(size: 14, weight: .medium)).strikethrough(task.completed)
                        .foregroundStyle(task.completed ? DockStyle.muted : DockStyle.ink).multilineTextAlignment(.leading)
                    HStack(spacing: 9) {
                        KindBadge(kind: task.kind)
                        if !task.subject.isEmpty { Text(task.subject).fontWeight(.medium) }
                        Label(DueText.string(task.due), systemImage: "clock").foregroundStyle(overdue ? DockStyle.danger : DockStyle.muted)
                        if !task.attachments.isEmpty { Label("\(task.attachments.count)", systemImage: "paperclip") }
                        if task.syncError != nil {
                            Label("Couldn’t sync", systemImage: "exclamationmark.triangle").foregroundStyle(DockStyle.warning)
                        } else if task.externalID != nil, let place = task.exportedDestination {
                            Label("In \(place.shortTitle)", systemImage: place.symbol)
                        }
                        if busy { ProgressView().controlSize(.mini) }
                    }.font(.system(size: 11)).foregroundStyle(DockStyle.muted)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(.plain)

            if hovered && !task.completed {
                Button { app.brief = TaskRef(id: task.id) } label: { Image(systemName: "timer") }
                    .buttonStyle(ResponsiveButtonStyle(radius: 6)).disabled(store.focus != nil).help("Start a focus session")
                Button { app.capture = CaptureRequest(draft: task, editing: true) } label: { Image(systemName: "pencil") }
                    .buttonStyle(ResponsiveButtonStyle(radius: 6)).help("Edit")
            }
            Menu { TaskActions(task: task, deleting: $deleting) } label: { Image(systemName: "ellipsis.circle").foregroundStyle(DockStyle.muted) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("More actions")
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(hovered ? DockStyle.accent.opacity(0.5) : DockStyle.line, lineWidth: 0.8))
        .onHover { hovered = $0 }
        .contextMenu { TaskActions(task: task, deleting: $deleting) }
        .confirmationDialog("Delete “\(task.title)”?", isPresented: $deleting, titleVisibility: .visible) {
            Button(task.externalID == nil ? "Delete" : "Delete, and remove from \(task.exportedDestination?.shortTitle ?? "Apple’s app")", role: .destructive) {
                Task { if await store.delete(task.id) { app.flash("Deleted") } }
            }
        } message: { Text("This can’t be undone.") }
    }
}

/// The same actions appear on right-click, in the ••• menu, and in the menu bar.
struct TaskActions: View {
    var task: Schoolwork
    @Binding var deleting: Bool
    @EnvironmentObject private var store: StudyStore
    @EnvironmentObject private var app: AppState

    var body: some View {
        Button { store.toggleCompleted(task.id) } label: { Label(task.completed ? "Mark as Not Done" : "Mark as Done", systemImage: task.completed ? "arrow.uturn.backward" : "checkmark") }
        Button { app.brief = TaskRef(id: task.id) } label: { Label("Start Focus Session…", systemImage: "timer") }
            .disabled(store.focus != nil || task.completed)
        Button { CardDockOpener.study(task, app: app, upcoming: store.active) } label: { Label("Study Flashcards", systemImage: "rectangle.on.rectangle.angled") }
        Button { app.capture = CaptureRequest(draft: task, editing: true) } label: { Label("Edit…", systemImage: "pencil") }
        Divider()
        Menu {
            ForEach(ExportDestination.allCases) { place in
                Button { store.send(task.id, to: place) } label: {
                    Label(place.title, systemImage: task.destination == place ? "checkmark" : place.symbol)
                }.disabled(task.destination == place && (place == .none || task.externalID != nil))
            }
        } label: { Label("Keep In", systemImage: "arrow.left.arrow.right") }
        if task.externalID != nil, let place = task.exportedDestination {
            Button { Task { if await store.unlink(task.id) { app.flash("Removed from \(place.shortTitle)") } } } label: {
                Label("Remove from \(place.shortTitle)", systemImage: "minus.circle")
            }
        }
        Divider()
        Button(role: .destructive) { deleting = true } label: { Label("Delete…", systemImage: "trash") }
    }
}
