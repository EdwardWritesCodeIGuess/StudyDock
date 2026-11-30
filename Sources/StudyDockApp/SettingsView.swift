import SwiftUI
import StudyDockCore

/// A grid of theme swatches. Clicking one applies it immediately.
struct ThemeGrid: View {
    @AppStorage("theme") private var themeID = Theme.automaticID

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
            swatch(id: Theme.automaticID, name: "Automatic", blurb: "Follows your Mac’s light or dark mode", left: Theme.dock, right: Theme.graphite)
            ForEach(Theme.all) { theme in swatch(id: theme.id, name: theme.name, blurb: theme.blurb, left: theme, right: theme) }
        }
    }

    private func swatch(id: String, name: String, blurb: String, left: Theme, right: Theme) -> some View {
        let selected = themeID == id
        return Button { themeID = id } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 0) { mini(left); if left != right { mini(right) } }
                    .frame(height: 54).clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(DockStyle.line, lineWidth: 0.8))
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name).font(.system(size: 12, weight: .semibold))
                        Text(blurb).font(.system(size: 10)).foregroundStyle(DockStyle.muted).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(DockStyle.accent) }
                }
            }
            .padding(9)
            .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? DockStyle.accent : DockStyle.line, lineWidth: selected ? 1.6 : 0.8))
        }
        .buttonStyle(ResponsiveButtonStyle(radius: 12))
        .accessibilityLabel("\(name) theme").accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func mini(_ theme: Theme) -> some View {
        ZStack(alignment: .leading) {
            theme.paper
            VStack(alignment: .leading, spacing: 4) {
                RoundedRectangle(cornerRadius: 2).fill(theme.ink).frame(width: 34, height: 5)
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 3).fill(theme.card).frame(width: 30, height: 16).overlay(RoundedRectangle(cornerRadius: 3).stroke(theme.line, lineWidth: 0.6))
                    RoundedRectangle(cornerRadius: 3).fill(theme.accent).frame(width: 16, height: 16)
                    RoundedRectangle(cornerRadius: 3).fill(theme.soft).frame(width: 12, height: 16)
                }
            }.padding(.leading, 9)
        }
    }
}

struct SettingsPage: View {
    enum Pane: String, CaseIterable, Identifiable {
        case look = "Appearance", menuBar = "Menu Bar", apple = "Calendar & Reminders", school = "School Day", voice = "Voice & AI", about = "About"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .look: return "paintpalette"
            case .menuBar: return "menubar.rectangle"
            case .apple: return "calendar"
            case .school: return "graduationcap"
            case .voice: return "mic"
            case .about: return "info.circle"
            }
        }
    }
    @EnvironmentObject private var store: StudyStore
    @EnvironmentObject private var app: AppState
    @State private var tab: Pane = Preview.value("--tab").flatMap { name in Pane.allCases.first { "\($0)" == name } } ?? .look
    @AppStorage("showMenuBar") private var showMenuBar = true
    @AppStorage("menuBarTimer") private var menuBarTimer = true
    @AppStorage("menuBarCount") private var menuBarCount = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Settings").font(.system(size: 30, weight: .semibold, design: .rounded))
                HStack(spacing: 7) {
                    ForEach(Pane.allCases) { item in Chip(title: item.rawValue, symbol: item.symbol, selected: tab == item) { tab = item } }
                }
                switch tab {
                case .look:
                    section("Theme", hint: "Pick a look. It applies everywhere right away, including the menu bar panel.") { ThemeGrid() }
                case .menuBar:
                    section("Menu bar", hint: "With the icon on, closing the window keeps StudyDock running so your timer and quick add stay one click away. Quit completely with ⌘Q.") {
                        Toggle("Show StudyDock in the menu bar", isOn: $showMenuBar)
                        Toggle("Show the focus countdown next to the icon", isOn: $menuBarTimer).disabled(!showMenuBar)
                        Toggle("Show how many items need attention today", isOn: $menuBarCount).disabled(!showMenuBar)
                    }
                case .apple: AppleSettings()
                case .school: SchoolSettings()
                case .voice: VoiceSettings()
                case .about:
                    section("About", hint: nil) {
                        Text("StudyDock \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.0") · A calmer place for schoolwork.").font(.subheadline)
                        Hint("Your schoolwork and files are saved on this Mac. Nothing is sent anywhere unless you choose a cloud AI provider in Voice & AI. Plans shown before a focus session quote your own notes and files; they are a starting point, so check the original instructions.")
                        HStack {
                            Button("Show the welcome guide") { app.showingWelcome = true }.buttonStyle(SecondaryButtonStyle())
                            Button("Show my library in Finder") { NSWorkspace.shared.open(store.directory) }.buttonStyle(SecondaryButtonStyle())
                        }
                    }
                }
            }
            .padding(26).frame(maxWidth: 860, alignment: .leading).frame(maxWidth: .infinity)
        }
        .toggleStyle(.switch)
    }
}

@MainActor @ViewBuilder
func section<Content: View>(_ title: String, hint: String?, @ViewBuilder content: () -> Content) -> some View {
    DockCard {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 16, weight: .semibold, design: .rounded))
            content()
            if let hint { Hint(hint) }
        }
    }
}

struct AppleSettings: View {
    @EnvironmentObject private var store: StudyStore
    @EnvironmentObject private var app: AppState
    @AppStorage("preferredCalendar") private var preferredCalendar = ""
    @AppStorage("preferredReminderList") private var preferredReminderList = ""
    @State private var calendars: [ListChoice] = []
    @State private var lists: [ListChoice] = []

    var body: some View {
        section("Sending to Apple’s apps", hint: "Changes flow from StudyDock to Apple’s apps. Edits you make in Calendar or Reminders aren’t copied back.") {
            Toggle("Add new schoolwork to Calendar and Reminders automatically", isOn: Binding(get: { store.snapshot.automaticExport }, set: store.setAutomaticExport))
            Label("Homework goes to Reminders, with an alert at the due time", systemImage: "checklist").font(.caption).foregroundStyle(DockStyle.muted)
            Label("Quizzes, tests, and projects go to Calendar, with alerts a day and an hour before", systemImage: "calendar").font(.caption).foregroundStyle(DockStyle.muted)
        }
        section("Connections", hint: nil) {
            AccessRow(destination: .calendar) { reload() }
            AccessRow(destination: .reminders) { reload() }
        }
        section("Where new items go", hint: "Items already sent stay in the calendar or list they were added to.") {
            Picker("Calendar for quizzes, tests, and projects", selection: $preferredCalendar) {
                Text("Apple Calendar’s default").tag("")
                ForEach(calendars) { Text($0.title).tag($0.id) }
            }.disabled(calendars.isEmpty)
            Picker("Reminders list for homework", selection: $preferredReminderList) {
                Text("Apple Reminders’ default").tag("")
                ForEach(lists) { Text($0.title).tag($0.id) }
            }.disabled(lists.isEmpty)
            if calendars.isEmpty || lists.isEmpty { Hint("Connect Calendar and Reminders above to choose a specific calendar or list.") }
        }
        Button { app.page = .apple } label: { Label("See everything StudyDock has in Apple’s apps", systemImage: "arrow.right.circle") }.buttonStyle(SecondaryButtonStyle())
            .onAppear(perform: reload)
    }

    private func reload() {
        guard !store.demo else { return }
        calendars = store.integration.calendars()
        lists = store.integration.reminderLists()
    }
}

struct SchoolSettings: View {
    @State private var slots = SchoolSchedule.slots
    @AppStorage("aDayAnchor") private var anchor = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970

    var body: some View {
        section("A/B day rotation", hint: "Today is \(SchoolSchedule.day(on: Date()).map { "\($0 == "A" ? "an A" : "a B") day" } ?? "a weekend"). The rotation skips weekends. Move the date after holidays or schedule changes.") {
            DatePicker("A day that you know was an A day", selection: Binding(get: { Date(timeIntervalSince1970: anchor) }, set: { anchor = $0.timeIntervalSince1970 }), displayedComponents: .date)
        }
        section("Your classes", hint: "Class names help dictation spell them right, fill in the Class field, and suggest a due time when you only give a day.") {
            if slots.isEmpty { Hint("No classes yet. Add your first one below.") }
            ForEach($slots) { $slot in
                HStack(spacing: 10) {
                    TextField("Class name, e.g. Biology", text: $slot.subject).textFieldStyle(.roundedBorder)
                    Picker("Day", selection: $slot.day) { Text("A day").tag("A"); Text("B day").tag("B") }.pickerStyle(.segmented).labelsHidden().fixedSize()
                    DatePicker("Starts at", selection: Binding(
                        get: { Calendar.current.date(bySettingHour: slot.hour, minute: slot.minute, second: 0, of: Date()) ?? Date() },
                        set: { slot.hour = Calendar.current.component(.hour, from: $0); slot.minute = Calendar.current.component(.minute, from: $0) }
                    ), displayedComponents: .hourAndMinute).labelsHidden().fixedSize()
                    Button { slots.removeAll { $0.id == slot.id } } label: { Image(systemName: "trash") }
                        .buttonStyle(ResponsiveButtonStyle(radius: 6)).foregroundStyle(DockStyle.muted).help("Remove this class")
                }
            }
            Button { slots.append(ClassSlot()) } label: { Label("Add a class", systemImage: "plus") }.buttonStyle(SecondaryButtonStyle())
        }
        .onAppear {
            if UserDefaults.standard.object(forKey: "aDayAnchor") == nil { UserDefaults.standard.set(anchor, forKey: "aDayAnchor") }
        }
        .onChange(of: slots) { _, updated in SchoolSchedule.slots = updated }
    }
}

struct VoiceSettings: View {
    @AppStorage("aiProvider") private var provider = "auto"
    @AppStorage("aiEndpoint") private var endpoint = "https://integrate.api.nvidia.com/v1"
    @AppStorage("aiModel") private var model = ""
    @AppStorage("polishDictation") private var polish = true
    @AppStorage("allowOnlineDictation") private var allowOnline = false
    @State private var key = ""
    @State private var status = ""
    @State private var testing = false

    var body: some View {
        section("Dictation", hint: "Your words appear while you talk, and there’s no time limit. Class names from School Day are taught to the recognizer.") {
            Toggle("Give finished recordings a second, more accurate pass (macOS 26 or later)", isOn: $polish)
            Toggle("Allow online recognition when on-device isn’t available for my language", isOn: $allowOnline)
            Hint(allowOnline ? "When on-device recognition is unavailable, audio is sent to Apple to be transcribed." : "Audio never leaves this Mac.")
            HStack {
                Button("Microphone access…") { AppleIntegration.openPrivacySettings("Microphone") }
                Button("Speech Recognition access…") { AppleIntegration.openPrivacySettings("SpeechRecognition") }
            }.buttonStyle(SecondaryButtonStyle())
        }
        section("Turning your words into schoolwork", hint: "If a model is ever unavailable, StudyDock quietly uses its built-in reader, so dictation always produces a result.") {
            VStack(spacing: 7) {
                option("auto", "Automatic (recommended)", "Apple Intelligence when this Mac has it ready, otherwise the built-in reader.", "wand.and.stars")
                option("apple", "Apple Intelligence", "On this Mac. Needs macOS 26 or later with Apple Intelligence turned on.", "apple.logo")
                option("basic", "Built-in reader", "Fast and private. Understands days, times, classes, and types without any AI model.", "text.magnifyingglass")
                option("local", "My own model server", "For example Ollama on this Mac at http://localhost:11434/v1.", "desktopcomputer")
                option("cloud", "Cloud provider with my key", "Any OpenAI-compatible chat API, such as NVIDIA. Your text and class schedule are sent to it.", "cloud")
            }
            if provider == "local" || provider == "cloud" {
                LabeledContent("Server address") { TextField("Ends in /v1", text: $endpoint).textFieldStyle(.roundedBorder) }
                LabeledContent("Model name") { TextField("From your provider or server", text: $model).textFieldStyle(.roundedBorder) }
            }
            if provider == "cloud" {
                LabeledContent("API key") {
                    HStack {
                        SecureField(ProviderSecret.read().isEmpty ? "Paste your key" : "A key is saved. Paste a new one to replace it", text: $key).textFieldStyle(.roundedBorder)
                        Button("Save") { do { try ProviderSecret.save(key); key = ""; status = "Key saved in your Keychain." } catch { status = error.localizedDescription } }.disabled(key.isEmpty)
                        Button("Remove") { do { try ProviderSecret.save(""); status = "Saved key removed." } catch { status = error.localizedDescription } }
                    }.buttonStyle(SecondaryButtonStyle())
                }
            }
            HStack {
                Button { testing = true; Task { status = await VoiceTaskAI.test(); testing = false } } label: { Label("Test it", systemImage: "checkmark.seal") }
                    .buttonStyle(SecondaryButtonStyle()).disabled(testing)
                if testing { ProgressView().controlSize(.small) }
                if !status.isEmpty { Text(status).font(.caption).foregroundStyle(DockStyle.muted) }
            }
        }
        .onChange(of: provider) { _, _ in status = "" }
    }

    private func option(_ id: String, _ title: String, _ detail: String, _ symbol: String) -> some View {
        OptionRow(title: title, detail: detail, symbol: symbol, selected: provider == id) { provider = id }
    }
}

struct HelpPage: View {
    @EnvironmentObject private var app: AppState
    private let steps: [(String, String, String)] = [
        ("plus.circle", "Add in one line", "Type something like “Bio quiz Friday 9am” in the box at the top of any list and press Return. StudyDock works out the type, class, day, and time, and shows what it understood before you add it."),
        ("mic", "Or just say it", "Click the microphone (⇧⌘D) and talk through everything on your plate. Your words appear as you speak. When you stop, StudyDock splits them into separate assignments for you to check."),
        ("calendar", "It shows up in Apple’s apps", "Homework goes to Reminders; quizzes, tests, and projects go to Calendar. Right-click any item to move it, or to remove it from Calendar or Reminders while keeping it here. The Calendar & Reminders page shows everything in one place and can bring existing events in."),
        ("timer", "Focus on one thing", "Open an item and start a focus session. You get a short plan built from your notes and files, then a timer that keeps running even if you close the window."),
        ("rectangle.on.rectangle.angled", "Study with flashcards", "Right-click a quiz or test and choose Study Flashcards to open its deck in CardDock, the free companion flashcard app. If there's no deck yet, CardDock offers to make one from the item's notes and files. Review sessions you plan in CardDock come back here to confirm."),
        ("menubar.rectangle", "Use the menu bar", "The StudyDock icon in the menu bar shows your timer and what’s due. Click it to add an item, check one off, or pause the timer without opening the app."),
        ("paintpalette", "Make it yours", "Settings → Appearance has six themes plus Automatic. Settings → School Day lets you add your classes so due times can be suggested for you.")
    ]
    private let shortcuts = [("⌘N", "New schoolwork"), ("⇧⌘D", "Dictate"), ("⇧⌘V", "Paste a list"), ("⌘1 to ⌘5", "Switch pages"), ("⇧⌘F", "Focus"), ("⇧⌘P", "Pause or resume timer"), ("⌘,", "Settings")]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("How It Works").font(.system(size: 30, weight: .semibold, design: .rounded))
                ForEach(steps, id: \.1) { step in
                    DockCard(padding: 16) {
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: step.0).font(.title2).foregroundStyle(DockStyle.accent).frame(width: 32)
                            VStack(alignment: .leading, spacing: 5) { Text(step.1).font(.headline); Text(step.2).font(.subheadline).foregroundStyle(DockStyle.muted).fixedSize(horizontal: false, vertical: true) }
                        }
                    }
                }
                section("Keyboard shortcuts", hint: nil) {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
                        ForEach(shortcuts, id: \.0) { shortcut in
                            HStack {
                                Text(shortcut.0).font(.system(size: 12, weight: .semibold, design: .monospaced)).padding(.horizontal, 7).padding(.vertical, 3).background(DockStyle.soft, in: RoundedRectangle(cornerRadius: 5))
                                Text(shortcut.1).font(.subheadline)
                            }
                        }
                    }
                }
                Button("Show the welcome guide again") { app.showingWelcome = true }.buttonStyle(SecondaryButtonStyle())
            }
            .padding(26).frame(maxWidth: 860).frame(maxWidth: .infinity)
        }
    }
}
