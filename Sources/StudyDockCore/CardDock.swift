import Foundation

/// Links between StudyDock and CardDock, the separate flashcard app. The two apps never read each
/// other's files; they only open each other's URLs. The same contract is documented in CardDock's
/// INTEGRATION.md.
public enum CardDockLink {
    public static let scheme = "carddock"
    /// The version of this contract StudyDock understands, also written to Info.plist as
    /// `CardDockLinkVersion`. CardDock reads it before sending a link: `add` and `pick` need 1
    /// (StudyDock 2.1), `upcoming` and `cards` need 2 (StudyDock 2.2). StudyDock 2.0 has none.
    public static let linkVersion = 2
    /// How far ahead the upcoming list looks, and how many items it carries at most.
    public static let upcomingDays = 45
    public static let upcomingLimit = 30
    public static let downloadPage = URL(string: "https://github.com/EdwardWritesCodeIGuess/CardDock")!
    /// Longest text sent along for making cards. CardDock ignores anything past it.
    public static let sourceLimit = 40_000

    /// What CardDock can ask StudyDock to do.
    public enum Request: Equatable, Sendable {
        /// `studydock://add?id=…&title=…&subject=…&kind=…&due=…&minutes=…&notes=…`
        /// Opens the add sheet filled in. Nothing is saved until you press Add.
        case add(Schoolwork)
        /// `studydock://pick?deck=<id>&name=…&subject=…`: choose which item a deck is for.
        case pick(deck: UUID, name: String, subject: String)
        /// `studydock://upcoming`: answer with `carddock://upcoming`, showing nothing. CardDock uses
        /// the list to suggest which decks to make or study.
        case upcoming
        /// `studydock://cards?task=<id>`: send that item's Study Flashcards link, so CardDock can
        /// make a deck from its notes and files.
        case cards(UUID)
    }

    /// `carddock://study?task=…`: opens the deck made for this item, or offers to make one from
    /// the item's notes and file text.
    /// `upcoming` is the list of what's coming up (see `upcomingList`), sent along so CardDock's deck
    /// suggestions stay current without asking.
    public static func study(_ task: Schoolwork, theme: String? = nil, upcoming: [Schoolwork] = [], now: Date = Date()) -> URL {
        var fields = describe(task)
        let source = sourceText(task)
        if !source.isEmpty { fields["source"] = String(source.prefix(sourceLimit)) }
        if let theme { fields["theme"] = theme }
        if !upcoming.isEmpty { fields["upcoming"] = upcomingList(upcoming, now: now) }
        return build(scheme, "study", fields)
    }

    /// `carddock://link?deck=…&task=…`: the answer to a pick request.
    public static func link(deck: UUID, to task: Schoolwork, theme: String? = nil, upcoming: [Schoolwork] = [], now: Date = Date()) -> URL {
        var fields = describe(task)
        fields["deck"] = deck.uuidString
        if let theme { fields["theme"] = theme }
        if !upcoming.isEmpty { fields["upcoming"] = upcomingList(upcoming, now: now) }
        return build(scheme, "link", fields)
    }

    /// `carddock://upcoming?items=…`: the answer to `studydock://upcoming`.
    public static func upcoming(_ tasks: [Schoolwork], now: Date = Date()) -> URL {
        build(scheme, "upcoming", ["items": upcomingList(tasks, now: now)])
    }

    /// Unfinished quizzes, tests, and projects due from today through the next 45 days, soonest
    /// first, as a JSON array of `id`, `title`, `subject`, `kind`, `due`, and `notes` (how many
    /// characters of notes and file text the item has). Homework is left out; it isn't studied with
    /// flashcards. Only these fields are sent, never the notes themselves.
    public static func upcomingList(_ tasks: [Schoolwork], now: Date = Date(), calendar: Calendar = .current) -> String {
        let start = calendar.startOfDay(for: now)
        let end = now.addingTimeInterval(Double(upcomingDays) * 86400)
        let list: [[String: Any]] = tasks
            .filter { !$0.completed && $0.kind != .homework && $0.due >= start && $0.due <= end }
            .sorted { $0.due < $1.due }.prefix(upcomingLimit)
            .map { ["id": $0.id.uuidString, "title": $0.title, "subject": $0.subject, "kind": $0.kind.rawValue, "due": stamp($0.due), "notes": sourceText($0).count] }
        let data = (try? JSONSerialization.data(withJSONObject: list, options: [.sortedKeys])) ?? Data("[]".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    static func sourceText(_ task: Schoolwork) -> String {
        ([task.notes] + task.attachments.map(\.text)).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }

    public static func parse(_ url: URL, now: Date = Date()) -> Request? {
        guard url.scheme?.lowercased() == "studydock", let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        var query: [String: String] = [:]
        for item in parts.queryItems ?? [] { if let value = item.value { query[item.name] = value } }
        func text(_ key: String) -> String { (query[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        switch (url.host ?? "").lowercased() {
        case "add":
            guard !text("title").isEmpty else { return nil }
            let kind = WorkKind(rawValue: text("kind").lowercased()) ?? .homework
            let fallback = Calendar.current.date(byAdding: .day, value: 1, to: now) ?? now
            let due = date(text("due")) ?? fallback
            return .add(Schoolwork(id: UUID(uuidString: text("id")) ?? UUID(), title: text("title"), subject: text("subject"), kind: kind,
                                   due: due, notes: String(text("notes").prefix(sourceLimit)), minutes: min(180, max(5, Int(text("minutes")) ?? 25))))
        case "pick":
            guard let deck = UUID(uuidString: text("deck")) else { return nil }
            return .pick(deck: deck, name: text("name").isEmpty ? "this deck" : text("name"), subject: text("subject"))
        case "upcoming":
            return .upcoming
        case "cards":
            return UUID(uuidString: text("task")).map(Request.cards)
        default: return nil
        }
    }

    private static func describe(_ task: Schoolwork) -> [String: String] {
        ["task": task.id.uuidString, "title": task.title, "subject": task.subject, "kind": task.kind.rawValue, "due": stamp(task.due)]
    }

    static func build(_ scheme: String, _ action: String, _ fields: [String: String]) -> URL {
        var parts = URLComponents()
        parts.scheme = scheme; parts.host = action
        parts.queryItems = fields.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        // URLComponents leaves "+" alone, which some readers turn into a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url!
    }

    static func stamp(_ date: Date) -> String { ISO8601DateFormatter().string(from: date) }
    static func date(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: text)
    }
}
