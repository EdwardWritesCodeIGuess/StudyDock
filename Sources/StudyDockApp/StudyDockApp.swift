import SwiftUI
import StudyDockCore

enum Page: String, CaseIterable, Identifiable {
    case today, upcoming, all, done, apple, settings, help
    var id: String { rawValue }
    var title: String {
        switch self {
        case .today: return "Today"
        case .upcoming: return "Upcoming"
        case .all: return "All Schoolwork"
        case .done: return "Done"
        case .apple: return "Calendar & Reminders"
        case .settings: return "Settings"
        case .help: return "How It Works"
        }
    }
    var symbol: String {
        switch self {
        case .today: return "sun.max"
        case .upcoming: return "calendar"
        case .all: return "tray.full"
        case .done: return "checkmark.circle"
        case .apple: return "arrow.left.arrow.right.circle"
        case .settings: return "gearshape"
        case .help: return "questionmark.circle"
        }
    }
}

struct TaskRef: Identifiable, Equatable { let id: UUID }

/// What the add/edit sheet should open with.
struct CaptureRequest: Identifiable {
    let id = UUID()
    var draft: Schoolwork?
    var editing = false
    var talk = false
    var dictate = false
}

/// Navigation shared by the main window, the menu bar panel, and the app menus.
@MainActor
final class AppState: ObservableObject {
    @Published var page: Page = .today
    @Published var query = ""
    @Published var capture: CaptureRequest?
    @Published var detail: TaskRef?
    @Published var brief: TaskRef?
    @Published var showingFocus = false
    @Published var showingWelcome = false
    @Published var toast: String?
    @Published var cardPick: CardPickRequest?
    @Published var cardDockMissing = false
    private var toastRun = 0

    func flash(_ text: String) {
        toast = text
        toastRun += 1
        let run = toastRun
        Task {
            try? await Task.sleep(for: .seconds(2.6))
            if run == toastRun { toast = nil }
        }
    }
}

@MainActor
enum MainWindowOpener {
    /// Brings the main window forward, reopening it when it was closed to the menu bar.
    static func show(_ openWindow: OpenWindowAction) {
        NSApp.activate(ignoringOtherApps: true)
        let existing = NSApp.windows.first { window in
            (window.identifier?.rawValue.hasPrefix("main") ?? false) && (window.isVisible || window.isMiniaturized)
        }
        if let existing {
            if existing.isMiniaturized { existing.deminiaturize(nil) }
            existing.makeKeyAndOrderFront(nil)
        } else { openWindow(id: "main") }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // SwiftPM executables need explicit activation when packaged outside Xcode.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    /// With the menu bar icon on, closing the window keeps timers and quick add available.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !(UserDefaults.standard.object(forKey: "showMenuBar") as? Bool ?? true)
    }
}

@main
struct StudyDockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = StudyStore(demo: ProcessInfo.processInfo.arguments.contains("--demo"))
    @StateObject private var app = AppState()
    @AppStorage("showMenuBar") private var showMenuBar = true

    init() {
        // A SwiftPM-built executable starts without a Dock presence. Claim one before SwiftUI decides
        // which windows to open, or the main window never appears.
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("StudyDock", id: "main") {
            Themed { MainWindow() }
                .environmentObject(store).environmentObject(app)
                .frame(minWidth: 880, minHeight: 600)
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        }
        .defaultSize(width: 1120, height: 780)
        .commands { AppCommands(store: store, app: app) }

        MenuBarExtra(isInserted: $showMenuBar) {
            Themed { MenuBarPanel() }.environmentObject(store).environmentObject(app)
        } label: {
            MenuBarLabel(store: store)
        }
        .menuBarExtraStyle(.window)
    }
}

/// The app's menus. Every main action has a menu item and a keyboard shortcut.
struct AppCommands: Commands {
    @ObservedObject var store: StudyStore
    @ObservedObject var app: AppState
    @Environment(\.openWindow) private var openWindow

    private func go(_ page: Page) { MainWindowOpener.show(openWindow); app.page = page }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Schoolwork…") { MainWindowOpener.show(openWindow); app.capture = CaptureRequest() }
                .keyboardShortcut("n", modifiers: .command)
            Button("Dictate Schoolwork…") { MainWindowOpener.show(openWindow); app.capture = CaptureRequest(talk: true, dictate: true) }
                .keyboardShortcut("d", modifiers: [.command, .shift])
            Button("Paste a List…") { MainWindowOpener.show(openWindow); app.capture = CaptureRequest(talk: true) }
                .keyboardShortcut("v", modifiers: [.command, .shift])
            Divider()
            Button("Show Main Window") { MainWindowOpener.show(openWindow) }
                .keyboardShortcut("0", modifiers: .command)
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { go(.settings) }.keyboardShortcut(",", modifiers: .command)
        }
        CommandMenu("Go") {
            Button("Today") { go(.today) }.keyboardShortcut("1", modifiers: .command)
            Button("Upcoming") { go(.upcoming) }.keyboardShortcut("2", modifiers: .command)
            Button("All Schoolwork") { go(.all) }.keyboardShortcut("3", modifiers: .command)
            Button("Done") { go(.done) }.keyboardShortcut("4", modifiers: .command)
            Divider()
            Button("Calendar & Reminders") { go(.apple) }.keyboardShortcut("5", modifiers: .command)
        }
        CommandMenu("Focus") {
            Button(store.focus == nil ? "Start Focus on Next Item…" : "Show Focus Timer") {
                MainWindowOpener.show(openWindow)
                if store.focus != nil { app.showingFocus = true }
                else if let next = store.active.first { app.brief = TaskRef(id: next.id) }
            }
            .keyboardShortcut("f", modifiers: [.command, .shift])
            .disabled(store.focus == nil && store.active.isEmpty)
            Button(store.focus?.end == nil && store.focus != nil ? "Resume Timer" : "Pause Timer") { store.togglePause() }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .disabled(store.focus == nil)
            Button("Finish Session") { store.finishFocus() }.disabled(store.focus == nil)
        }
        CommandGroup(replacing: .help) {
            Button("How StudyDock Works") { go(.help) }
            Button("Show Welcome Guide") { MainWindowOpener.show(openWindow); app.showingWelcome = true }
        }
    }
}
