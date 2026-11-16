import SwiftUI
import Combine
import StudyDockCore

/// What sits in the menu bar: the icon, plus a live countdown or a count of what needs attention.
struct MenuBarLabel: View {
    @ObservedObject var store: StudyStore
    @AppStorage("menuBarTimer") private var showTimer = true
    @AppStorage("menuBarCount") private var showCount = true
    @State private var now = Date()
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Group {
            if let session = store.focus, showTimer {
                Label(FocusView.clock(session.remaining(at: now)), systemImage: session.end == nil ? "pause.circle" : "timer").labelStyle(.titleAndIcon)
            } else if showCount, store.dueTodayCount > 0 {
                Label("\(store.dueTodayCount)", systemImage: "square.stack.3d.up.fill").labelStyle(.titleAndIcon)
            } else {
                Image(systemName: "square.stack.3d.up.fill")
            }
        }
        .monospacedDigit()
        .onReceive(tick) { now = $0 }
        .accessibilityLabel("StudyDock")
    }
}

/// The panel that opens from the menu bar icon.
struct MenuBarPanel: View {
    @EnvironmentObject private var store: StudyStore
    @EnvironmentObject private var app: AppState
    @Environment(\.openWindow) private var openWindow

    private var next: [Schoolwork] { Array(store.active.prefix(5)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "square.stack.3d.up.fill").foregroundStyle(DockStyle.accent)
                Text("StudyDock").font(.system(size: 15, weight: .bold, design: .rounded))
                Spacer()
                Text(Date.now.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())).font(.caption).foregroundStyle(DockStyle.muted)
            }

            if let session = store.focus {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let remaining = session.remaining(at: context.date)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(remaining <= 0 ? "Session complete" : session.end == nil ? "Paused" : "Focusing").font(.caption.weight(.semibold))
                                Text(session.title).font(.caption).lineLimit(1).foregroundStyle(DockStyle.muted)
                            }
                            Spacer()
                            Text(FocusView.clock(remaining)).font(.system(size: 24, weight: .medium, design: .rounded)).monospacedDigit()
                        }
                        HStack(spacing: 8) {
                            if remaining > 0 {
                                Button { store.togglePause() } label: { Label(session.end == nil ? "Resume" : "Pause", systemImage: session.end == nil ? "play.fill" : "pause.fill").frame(maxWidth: .infinity) }
                                    .buttonStyle(PrimaryButtonStyle())
                            }
                            Button { store.finishFocus() } label: { Label(remaining <= 0 ? "Save session" : "Finish", systemImage: "checkmark").frame(maxWidth: .infinity) }
                                .buttonStyle(remaining <= 0 ? AnyButtonStyle(PrimaryButtonStyle()) : AnyButtonStyle(SecondaryButtonStyle()))
                        }
                    }
                    .padding(12).background(DockStyle.soft.opacity(0.7), in: RoundedRectangle(cornerRadius: 12))
                }
            }

            QuickAddBar(compact: true)

            VStack(alignment: .leading, spacing: 5) {
                SectionLabel(next.isEmpty ? "Nothing to do" : "Up next")
                if next.isEmpty { Hint("You’re all caught up.") }
                ForEach(next) { task in
                    HStack(spacing: 9) {
                        Button { store.toggleCompleted(task.id) } label: { Image(systemName: "circle").font(.system(size: 16, weight: .light)).foregroundStyle(DockStyle.muted) }
                            .buttonStyle(ResponsiveButtonStyle(radius: 9)).disabled(store.busy.contains(task.id)).help("Mark as done").accessibilityLabel("Mark \(task.title) as done")
                        Button { open { app.detail = TaskRef(id: task.id) } } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(task.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                Text("\(task.subject.isEmpty ? task.kind.title : task.subject) · \(DueText.string(task.due))").font(.system(size: 10))
                                    .foregroundStyle(task.due < Date() ? DockStyle.danger : DockStyle.muted)
                            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(.plain).help("Open in StudyDock")
                        if store.focus == nil {
                            Button { store.startFocus(task, minutes: task.minutes) } label: { Image(systemName: "timer").foregroundStyle(DockStyle.accent) }
                                .buttonStyle(ResponsiveButtonStyle(radius: 6)).help("Start a \(task.minutes)-minute focus session").accessibilityLabel("Start focus on \(task.title)")
                        }
                    }
                    .padding(.horizontal, 9).padding(.vertical, 6)
                    .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 9))
                }
                if store.active.count > next.count {
                    Button("and \(store.active.count - next.count) more…") { open { app.page = .upcoming } }.buttonStyle(.plain).font(.caption).foregroundStyle(DockStyle.accent)
                }
            }

            Divider()
            HStack(spacing: 6) {
                footer("Open", "macwindow") { open {} }
                footer("Dictate", "mic") { open { app.capture = CaptureRequest(talk: true, dictate: true) } }
                footer("Settings", "gearshape") { open { app.page = .settings } }
                footer("Quit", "power") { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 340)
        .background(DockStyle.paper)
    }

    private func footer(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) { Image(systemName: symbol); Text(title).font(.system(size: 10)) }
                .frame(maxWidth: .infinity).padding(.vertical, 6)
        }.buttonStyle(ResponsiveButtonStyle(radius: 8))
    }

    /// Brings the main window forward, then runs the action there.
    private func open(_ then: @escaping () -> Void) {
        MainWindowOpener.show(openWindow)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: then)
    }
}

/// First-run guide: what the app does, pick a look, connect Apple's apps.
struct WelcomeView: View {
    @EnvironmentObject private var store: StudyStore
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @AppStorage("welcomed") private var welcomed = false
    @AppStorage("showMenuBar") private var showMenuBar = true
    @State private var step = Preview.value("--step").flatMap { Int($0) } ?? 0

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                switch step {
                case 0:
                    Image(systemName: "square.stack.3d.up.fill").font(.system(size: 40)).foregroundStyle(DockStyle.accent)
                    Text("Welcome to StudyDock").font(.system(size: 28, weight: .bold, design: .rounded))
                    Text("A calmer place for schoolwork. Three things to know:").foregroundStyle(DockStyle.muted)
                    point("plus.circle", "Add work in one line, or say it out loud", "“Bio quiz Friday 9am” is all it takes.")
                    point("calendar", "It lands in Calendar and Reminders", "And you can take it back out with one click.")
                    point("timer", "Focus on one thing at a time", "A timer that lives in your menu bar.")
                case 1:
                    Text("Pick a look").font(.system(size: 28, weight: .bold, design: .rounded))
                    Text("You can change it any time in Settings → Appearance.").foregroundStyle(DockStyle.muted)
                    ThemeGrid()
                default:
                    Text("Connect Apple’s apps").font(.system(size: 28, weight: .bold, design: .rounded))
                    Text("Optional. StudyDock works fine on its own, and you can connect later.").foregroundStyle(DockStyle.muted)
                    AccessRow(destination: .reminders)
                    AccessRow(destination: .calendar)
                    Toggle("Keep StudyDock in the menu bar", isOn: $showMenuBar).toggleStyle(.switch)
                    Hint("macOS will ask once for each app. Choose “Allow Full Access” so StudyDock can update and remove the items it adds.")
                }
                Spacer(minLength: 0)
            }
            .padding(28).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Divider()
            HStack {
                HStack(spacing: 6) { ForEach(0..<3, id: \.self) { index in Circle().fill(index == step ? DockStyle.accent : DockStyle.line).frame(width: 7, height: 7) } }
                    .accessibilityLabel("Step \(step + 1) of 3")
                Spacer()
                if step > 0 { Button("Back") { step -= 1 }.buttonStyle(SecondaryButtonStyle()) }
                else { Button("Skip") { finish() }.buttonStyle(SecondaryButtonStyle()) }
                Button(step < 2 ? "Continue" : "Start using StudyDock") { if step < 2 { step += 1 } else { finish() } }
                    .buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            }.padding(.horizontal, 22).padding(.vertical, 14)
        }
        .dockSheet(width: 600, height: 560)
        .interactiveDismissDisabled()
    }

    private func point(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title2).foregroundStyle(DockStyle.accent).frame(width: 32)
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.headline); Text(detail).font(.subheadline).foregroundStyle(DockStyle.muted) }
        }
    }

    private func finish() { welcomed = true; dismiss() }
}
