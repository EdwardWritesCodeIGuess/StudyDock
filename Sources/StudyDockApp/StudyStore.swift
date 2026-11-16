import Foundation
import SwiftUI
import StudyDockCore

struct ClassSlot: Codable, Identifiable, Equatable {
    var id = UUID()
    var subject = ""
    var day = "A"
    var hour = 9
    var minute = 0
}

enum SchoolSchedule {
    static var slots: [ClassSlot] {
        get { (UserDefaults.standard.data(forKey: "classes").flatMap { try? JSONDecoder().decode([ClassSlot].self, from: $0) }) ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "classes") }
    }
    /// Class names, without duplicates, for subject menus and speech vocabulary.
    static var subjects: [String] {
        var seen = Set<String>()
        return slots.map { $0.subject.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }
    static func day(on date: Date) -> String? {
        let c = Calendar.current
        guard !c.isDateInWeekend(date) else { return nil }
        let stored = UserDefaults.standard.object(forKey: "aDayAnchor") as? Double
        let anchor = Date(timeIntervalSince1970: stored ?? c.startOfDay(for: Date()).timeIntervalSince1970)
        var cursor = c.startOfDay(for: min(anchor, date)), count = 0
        let end = c.startOfDay(for: max(anchor, date))
        while cursor < end {
            if !c.isDateInWeekend(cursor) { count += 1 }
            guard let next = c.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }
        return count % 2 == 0 ? "A" : "B"
    }
    static func classTime(subject: String, on date: Date) -> Date? {
        guard let slot = slots.first(where: { !$0.subject.isEmpty && $0.subject.localizedCaseInsensitiveCompare(subject) == .orderedSame && $0.day == day(on: date) }) else { return nil }
        return Calendar.current.date(bySettingHour: slot.hour, minute: slot.minute, second: 0, of: date)
    }
    static var context: String {
        "A/B rotation skips weekends, not holidays. Upcoming rotation: " + (0..<14).compactMap { offset -> String? in
            guard let date = Calendar.current.date(byAdding: .day, value: offset, to: Date()), let day = day(on: date) else { return nil }
            let formatter = DateFormatter(); formatter.dateFormat = "yyyy-MM-dd"
            return "\(formatter.string(from: date)) \(day)"
        }.joined(separator: "; ") + ". Classes: " + slots.map { "\($0.subject), \($0.day) day, \($0.hour):\(String(format: "%02d", $0.minute))" }.joined(separator: "; ")
    }
}

@MainActor
final class StudyStore: ObservableObject {
    @Published private(set) var snapshot = LibrarySnapshot()
    @Published private(set) var busy = Set<UUID>()
    @Published var message: String?
    @Published private(set) var readOnly = false
    let directory: URL
    let demo: Bool
    let integration = AppleIntegration()
    private let file: URL
    var attachmentsDirectory: URL { directory.appendingPathComponent("Attachments", isDirectory: true) }
    var tasks: [Schoolwork] { snapshot.tasks }
    var focus: FocusSession? { snapshot.focus }
    var active: [Schoolwork] { tasks.filter { !$0.completed }.sorted { $0.due < $1.due } }
    /// Items that currently have an event or reminder in Apple's apps.
    var linked: [Schoolwork] { tasks.filter { $0.externalID != nil && $0.exportedDestination != nil }.sorted { $0.due < $1.due } }
    var dueTodayCount: Int { active.filter { Calendar.current.isDateInToday($0.due) || $0.due < Date() }.count }

    init(demo: Bool = false) {
        self.demo = demo
        directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(demo ? "StudyDock-Preview" : "StudyDock", isDirectory: true)
        file = directory.appendingPathComponent("library.json")
        if demo { snapshot.tasks = Self.samples(); snapshot.automaticExport = false }
        else {
            do { snapshot = try LibraryFile.read(from: file) }
            catch {
                readOnly = true
                message = "Your saved library could not be read, so nothing will be changed. It is preserved at \(file.path). Restore a valid copy, then reopen StudyDock. \(error.localizedDescription)"
            }
        }
    }

    func item(_ id: UUID) -> Schoolwork? { tasks.first { $0.id == id } }
    var todayFocusMinutes: Int {
        snapshot.history.filter { Calendar.current.isDateInToday($0.finishedAt) }.reduce(0) { $0 + $1.seconds } / 60
    }

    @discardableResult
    private func commit(_ change: (inout LibrarySnapshot) -> Void) -> Bool {
        guard !readOnly else { return false }
        var updated = snapshot
        change(&updated)
        do {
            if !demo { try LibraryFile.write(updated, to: file) }
            snapshot = updated
            return true
        } catch { message = "Could not save your change: \(error.localizedDescription)"; return false }
    }

    @discardableResult
    func save(_ task: Schoolwork, forceSync: Bool = false) -> Bool {
        guard !busy.contains(task.id) else { message = "Wait for this item to finish syncing, then try again."; return false }
        var validated = task
        validated.title = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
        validated.minutes = min(180, max(5, task.minutes))
        guard !validated.title.isEmpty else { return false }
        let success = commit { state in
            if let i = state.tasks.firstIndex(where: { $0.id == task.id }) { state.tasks[i] = validated }
            else { state.tasks.append(validated) }
        }
        if success && (snapshot.automaticExport || forceSync) { Task { await sync(task.id) } }
        return success
    }

    func setAutomaticExport(_ value: Bool) { commit { $0.automaticExport = value } }

    func toggleCompleted(_ id: UUID) {
        guard var task = item(id) else { return }
        task.completed.toggle(); save(task)
    }

    // MARK: Quick add

    /// Reads one natural-language line ("Bio quiz Friday 9am"). Missing days default to tomorrow;
    /// missing times use the class start when your schedule knows it, otherwise 5 PM.
    func interpret(_ text: String) -> CaptureCandidate? {
        guard var candidate = CaptureParser.parseLine(text, subjects: SchoolSchedule.subjects) else { return nil }
        let calendar = Calendar.current
        if candidate.needsDate && !candidate.hasTime {
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date()
            candidate.task.due = calendar.date(bySettingHour: 17, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        }
        if !candidate.hasTime, let classStart = SchoolSchedule.classTime(subject: candidate.task.subject, on: candidate.task.due) {
            candidate.task.due = classStart
        }
        return candidate
    }

    @discardableResult
    func quickAdd(_ text: String) -> Schoolwork? {
        guard let candidate = interpret(text), save(candidate.task) else { return nil }
        return candidate.task
    }

    // MARK: Calendar and Reminders

    func sync(_ id: UUID) async {
        guard !demo, !readOnly, !busy.contains(id), let task = item(id) else { return }
        busy.insert(id); defer { busy.remove(id) }
        do {
            let externalID = try await integration.export(task)
            commit { state in
                guard let index = state.tasks.firstIndex(where: { $0.id == id }) else { return }
                state.tasks[index].externalID = externalID
                state.tasks[index].exportedDestination = task.destination == .none ? nil : task.destination
                state.tasks[index].lastExportedAt = task.destination == .none ? nil : Date()
                state.tasks[index].syncError = nil
            }
        } catch {
            commit { state in
                guard let index = state.tasks.firstIndex(where: { $0.id == id }) else { return }
                state.tasks[index].syncError = error.localizedDescription
            }
            message = "“\(task.title)” is saved in StudyDock. \(error.localizedDescription)"
        }
    }

    /// Moves an item to Calendar, Reminders, or neither, and updates Apple's apps right away.
    func send(_ id: UUID, to destination: ExportDestination) {
        guard var task = item(id), !busy.contains(id) else { return }
        task.destination = destination
        save(task, forceSync: true)
    }

    /// Takes the linked event or reminder out of Apple's app. The schoolwork stays in StudyDock.
    @discardableResult
    func unlink(_ id: UUID) async -> Bool {
        guard !busy.contains(id), let task = item(id) else { return false }
        busy.insert(id); defer { busy.remove(id) }
        do {
            if !demo { try await integration.removeLinkedItem(task) }
            return commit { state in
                guard let index = state.tasks.firstIndex(where: { $0.id == id }) else { return }
                state.tasks[index].destination = .none
                state.tasks[index].externalID = nil
                state.tasks[index].exportedDestination = nil
                state.tasks[index].lastExportedAt = nil
                state.tasks[index].syncError = nil
            }
        } catch {
            message = "Could not remove “\(task.title)” from \(task.exportedDestination?.shortTitle ?? "Apple’s app"). \(error.localizedDescription)"
            return false
        }
    }

    /// Removes every linked entry of one kind (or all of them). Returns how many were removed.
    func unlinkAll(_ destination: ExportDestination? = nil) async -> Int {
        var removed = 0
        for task in linked where destination == nil || task.exportedDestination == destination {
            if await unlink(task.id) { removed += 1 }
        }
        return removed
    }

    /// Copies events or reminders into StudyDock. The originals are left exactly as they are.
    func importExternal(_ items: [ExternalItem]) -> Int {
        var added = 0
        for item in items {
            guard let parsed = CaptureParser.parseLine(item.title, subjects: SchoolSchedule.subjects) else { continue }
            var task = parsed.task
            task.title = item.title
            let fallback = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
            task.due = item.date ?? fallback
            task.notes = item.notes.replacingOccurrences(of: "Added by StudyDock", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            task.destination = .none
            let success = commit { $0.tasks.append(task) }
            if success { added += 1 }
        }
        return added
    }

    func delete(_ id: UUID) async -> Bool {
        guard !busy.contains(id), let task = item(id) else { return false }
        busy.insert(id); defer { busy.remove(id) }
        do {
            if !demo { try await integration.removeLinkedItem(task) }
            guard commit({ $0.tasks.removeAll { $0.id == id } }) else { return false }
            cleanUp(task.attachments)
            return true
        } catch { message = "Could not remove the linked item. Your schoolwork is still saved. \(error.localizedDescription)"; return false }
    }

    func cleanUp(_ attachments: [Attachment]) {
        let used = Set(tasks.flatMap(\.attachments).map(\.storedName))
        for attachment in attachments where !used.contains(attachment.storedName) {
            try? FileManager.default.removeItem(at: attachmentURL(attachment))
        }
    }
    func attachmentURL(_ attachment: Attachment) -> URL { attachmentsDirectory.appendingPathComponent(attachment.storedName) }

    // MARK: Focus

    func startFocus(_ task: Schoolwork, minutes: Int) {
        guard focus == nil else { message = "Finish your current focus session before starting another."; return }
        let session = FocusSession(task: task, minutes: min(180, max(5, minutes)))
        if commit({ $0.focus = session }) { schedule(session) }
    }
    func togglePause() {
        guard var session = focus else { return }
        if session.end == nil { session.resume(at: Date()) }
        else { session.pause(at: Date()) }
        if commit({ $0.focus = session }) {
            FocusNotifications.shared.cancel(session)
            if session.end != nil { schedule(session) }
        }
    }
    func finishFocus() {
        guard let session = focus else { return }
        let record = FocusRecord(id: session.id, taskID: session.taskID, seconds: Int(session.elapsed(at: Date())))
        if commit({ state in
            if !state.history.contains(where: { $0.id == session.id }) && record.seconds > 0 { state.history.append(record) }
            state.focus = nil
        }) { FocusNotifications.shared.cancel(session) }
    }
    private func schedule(_ session: FocusSession) {
        guard !demo else { return }
        Task {
            let warning = await FocusNotifications.shared.schedule(session)
            guard focus?.id == session.id, focus?.end == session.end else { FocusNotifications.shared.cancel(session); return }
            if let warning { message = warning }
        }
    }

    static func samples() -> [Schoolwork] {
        let now = Date()
        var linkedQuiz = Schoolwork(title: "Cell biology quiz", subject: "Biology", kind: .quiz, due: now.addingTimeInterval(86400), notes: "Review organelles and their functions.\nCompare plant and animal cells.\nPractice drawing a labeled cell from memory.", minutes: 30)
        linkedQuiz.externalID = "demo-event"; linkedQuiz.exportedDestination = .calendar; linkedQuiz.lastExportedAt = now
        var linkedHomework = Schoolwork(title: "Quadratic equations practice set", subject: "Math", due: now.addingTimeInterval(7200), notes: "Solve problems 1–12 on page 84.\nShow your work and check each answer by substitution.", minutes: 25)
        linkedHomework.externalID = "demo-reminder"; linkedHomework.exportedDestination = .reminders; linkedHomework.lastExportedAt = now
        return [
            linkedHomework, linkedQuiz,
            Schoolwork(title: "The Great Gatsby, chapter 4", subject: "English", due: now.addingTimeInterval(90000), notes: "Read chapter 4 and find three examples of symbolism.", minutes: 20, destination: ExportDestination.none),
            Schoolwork(title: "Our changing planet", subject: "Geography", kind: .project, due: now.addingTimeInterval(3 * 86400), notes: "Prepare a five-slide presentation explaining one climate solution.", minutes: 45, destination: ExportDestination.none),
            Schoolwork(title: "Unit 3 vocabulary", subject: "Spanish", kind: .test, due: now.addingTimeInterval(9 * 86400), minutes: 30, destination: ExportDestination.none)
        ]
    }
}
