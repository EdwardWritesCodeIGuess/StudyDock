import Foundation
import AppKit
import EventKit
import UserNotifications
import StudyDockCore

enum StudyError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let message) = self { return message }; return nil }
}

/// Something already in Apple Calendar or Reminders that StudyDock did not create.
struct ExternalItem: Identifiable, Hashable {
    var id: String
    var title: String
    var date: Date?
    var source: ExportDestination
    var list: String
    var notes: String
}

struct ListChoice: Identifiable, Hashable {
    var id: String
    var title: String
}

enum AccessState { case granted, denied, undecided }

@MainActor
final class AppleIntegration {
    private let events = EKEventStore()

    static func access(_ destination: ExportDestination) -> AccessState {
        guard destination != .none else { return .granted }
        switch EKEventStore.authorizationStatus(for: destination == .calendar ? .event : .reminder) {
        case .fullAccess: return .granted
        case .notDetermined: return .undecided
        default: return .denied
        }
    }

    /// Opens the matching Privacy pane so access can be switched on without hunting for it.
    static func openPrivacySettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)") { NSWorkspace.shared.open(url) }
    }

    func request(_ destination: ExportDestination) async -> Bool {
        switch destination {
        case .calendar: return (try? await events.requestFullAccessToEvents()) ?? false
        case .reminders: return (try? await events.requestFullAccessToReminders()) ?? false
        case .none: return true
        }
    }

    func calendars() -> [ListChoice] {
        guard Self.access(.calendar) == .granted else { return [] }
        return events.calendars(for: .event).filter(\.allowsContentModifications)
            .map { ListChoice(id: $0.calendarIdentifier, title: $0.title) }.sorted { $0.title < $1.title }
    }

    func reminderLists() -> [ListChoice] {
        guard Self.access(.reminders) == .granted else { return [] }
        return events.calendars(for: .reminder).filter(\.allowsContentModifications)
            .map { ListChoice(id: $0.calendarIdentifier, title: $0.title) }.sorted { $0.title < $1.title }
    }

    /// Upcoming events and open reminders that did not come from StudyDock, for bringing into the app.
    func external(_ source: ExportDestination, days: Int) async throws -> [ExternalItem] {
        switch source {
        case .calendar:
            guard await request(.calendar) else { throw StudyError.message("Calendar access is off. Turn it on for StudyDock in System Settings → Privacy & Security → Calendars.") }
            let start = Calendar.current.startOfDay(for: Date())
            let predicate = events.predicateForEvents(withStart: start, end: start.addingTimeInterval(Double(days) * 86400), calendars: nil)
            return events.events(matching: predicate)
                .filter { $0.url?.scheme != "studydock" && !($0.title ?? "").isEmpty }
                .map { ExternalItem(id: "event-\($0.calendarItemIdentifier)-\($0.startDate.timeIntervalSince1970)", title: $0.title, date: $0.startDate, source: .calendar, list: $0.calendar?.title ?? "", notes: $0.notes ?? "") }
                .sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
        case .reminders:
            guard await request(.reminders) else { throw StudyError.message("Reminders access is off. Turn it on for StudyDock in System Settings → Privacy & Security → Reminders.") }
            let predicate = events.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
            let found: [ExternalItem] = await withCheckedContinuation { continuation in
                events.fetchReminders(matching: predicate) { reminders in
                    let items = (reminders ?? []).filter { $0.url?.scheme != "studydock" && !($0.title ?? "").isEmpty }.map { reminder in
                        ExternalItem(id: "reminder-\(reminder.calendarItemIdentifier)", title: reminder.title,
                                     date: reminder.dueDateComponents.flatMap { Calendar.current.date(from: $0) },
                                     source: .reminders, list: reminder.calendar?.title ?? "", notes: reminder.notes ?? "")
                    }
                    continuation.resume(returning: items)
                }
            }
            return found.sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
        case .none: return []
        }
    }

    func export(_ task: Schoolwork) async throws -> String? {
        guard task.destination != .none else {
            try await removeLinkedItem(task)
            return nil
        }
        if let old = task.exportedDestination, old != task.destination {
            try await removeLinkedItem(task)
        }
        switch task.destination {
        case .calendar:
            guard try await events.requestFullAccessToEvents() else {
                throw StudyError.message("Calendar access is off. Turn it on for StudyDock in System Settings → Privacy & Security → Calendars, then retry.")
            }
            let existing = task.exportedDestination == .calendar ? task.externalID.flatMap(events.event(withIdentifier:)) : nil
            // Event identifiers can change after a provider refresh. Recover our own event by its stable URL.
            let predicate = events.predicateForEvents(withStart: task.due.addingTimeInterval(-366 * 86400), end: task.due.addingTimeInterval(366 * 86400), calendars: nil)
            let recovered = existing == nil ? events.events(matching: predicate).first { $0.url == task.deepLink } : nil
            let event = existing ?? recovered ?? EKEvent(eventStore: events)
            if event.calendar == nil {
                let selected = UserDefaults.standard.string(forKey: "preferredCalendar") ?? ""
                if !selected.isEmpty {
                    guard let calendar = events.calendar(withIdentifier: selected), calendar.allowsContentModifications else {
                        throw StudyError.message("Your chosen calendar is unavailable. Pick another in Settings → Calendar & Reminders.")
                    }
                    event.calendar = calendar
                } else { event.calendar = events.defaultCalendarForNewEvents }
            }
            guard event.calendar != nil, event.calendar.allowsContentModifications else {
                throw StudyError.message("Choose a writable default calendar in Apple Calendar, then retry.")
            }
            event.title = task.subject.isEmpty ? task.title : "\(task.subject): \(task.title)"
            event.startDate = task.due
            event.endDate = task.due.addingTimeInterval(task.kind == .project ? 15 * 60 : 60 * 60)
            event.notes = exportNotes(task); event.url = task.deepLink
            event.alarms = [EKAlarm(relativeOffset: -86400), EKAlarm(relativeOffset: -3600)]
            try events.save(event, span: .thisEvent, commit: true)
            return event.eventIdentifier
        case .reminders:
            guard try await events.requestFullAccessToReminders() else {
                throw StudyError.message("Reminders access is off. Turn it on for StudyDock in System Settings → Privacy & Security → Reminders, then retry.")
            }
            let existing = task.exportedDestination == .reminders ? task.externalID.flatMap { events.calendarItem(withIdentifier: $0) as? EKReminder } : nil
            let reminder: EKReminder
            if let existing { reminder = existing }
            else {
                let matches: [EKReminder] = await withCheckedContinuation { continuation in
                    events.fetchReminders(matching: events.predicateForReminders(in: nil)) { continuation.resume(returning: $0 ?? []) }
                }
                reminder = matches.first { $0.url == task.deepLink } ?? EKReminder(eventStore: events)
            }
            if reminder.calendar == nil {
                let selected = UserDefaults.standard.string(forKey: "preferredReminderList") ?? ""
                if !selected.isEmpty {
                    guard let list = events.calendar(withIdentifier: selected), list.allowsContentModifications else {
                        throw StudyError.message("Your chosen reminder list is unavailable. Pick another in Settings → Calendar & Reminders.")
                    }
                    reminder.calendar = list
                } else { reminder.calendar = events.defaultCalendarForNewReminders() }
            }
            guard reminder.calendar != nil, reminder.calendar.allowsContentModifications else {
                throw StudyError.message("Create a writable list in Apple Reminders and set it as the default, then retry.")
            }
            reminder.title = task.subject.isEmpty ? task.title : "\(task.subject): \(task.title)"
            var components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: task.due)
            components.timeZone = .current
            reminder.dueDateComponents = components
            reminder.notes = exportNotes(task); reminder.url = task.deepLink
            reminder.isCompleted = task.completed
            reminder.alarms = [EKAlarm(absoluteDate: task.due)]
            try events.save(reminder, commit: true)
            return reminder.calendarItemIdentifier
        case .none: return nil
        }
    }

    func removeLinkedItem(_ task: Schoolwork) async throws {
        guard let id = task.externalID, let destination = task.exportedDestination else { return }
        if destination == .calendar {
            guard try await events.requestFullAccessToEvents() else { throw StudyError.message("Calendar permission is needed to remove the linked event.") }
            let predicate = events.predicateForEvents(withStart: task.due.addingTimeInterval(-366 * 86400), end: task.due.addingTimeInterval(366 * 86400), calendars: nil)
            if let event = events.event(withIdentifier: id) ?? events.events(matching: predicate).first(where: { $0.url == task.deepLink }) {
                try events.remove(event, span: .thisEvent, commit: true)
            }
        } else if destination == .reminders {
            guard try await events.requestFullAccessToReminders() else { throw StudyError.message("Reminders permission is needed to remove the linked reminder.") }
            if let reminder = events.calendarItem(withIdentifier: id) as? EKReminder { try events.remove(reminder, commit: true) }
        }
    }

    private func exportNotes(_ task: Schoolwork) -> String {
        (["Added by StudyDock", task.notes] + BriefBuilder.points(for: task, minutes: task.minutes).map { "• \($0.text)" }).joined(separator: "\n\n")
    }
}

@MainActor
final class FocusNotifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = FocusNotifications()
    private var center: UNUserNotificationCenter? {
        // Running via `swift run` has no application bundle or notification identity.
        Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()
    }
    func schedule(_ session: FocusSession) async -> String? {
        guard let center, let end = session.end else { return nil }
        center.delegate = self
        do {
            guard try await center.requestAuthorization(options: [.alert, .sound]) else { return "Timer notifications are off. The countdown still works; turn on notifications for StudyDock in System Settings for an alert when time is up." }
            let content = UNMutableNotificationContent()
            content.title = "Good work. Take a breath."
            content.body = "Your focus session for \(session.title) is complete."
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, end.timeIntervalSinceNow), repeats: false)
            try await center.add(UNNotificationRequest(identifier: "focus-\(session.id)", content: content, trigger: trigger))
            return nil
        } catch { return "The timer is running, but its notification could not be scheduled: \(error.localizedDescription)" }
    }
    func cancel(_ session: FocusSession) {
        center?.removePendingNotificationRequests(withIdentifiers: ["focus-\(session.id)"])
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }
}
