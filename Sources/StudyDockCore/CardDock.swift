import Foundation

/// Links between StudyDock and CardDock, the separate flashcard app. The two apps never read each
/// other's files; they only open each other's URLs. The same contract is documented in CardDock's
/// INTEGRATION.md.
public enum CardDockLink {
    public static let scheme = "carddock"
    /// The version of this contract StudyDock understands, also written to Info.plist as
    /// `CardDockLinkVersion`. CardDock reads it to tell this StudyDock from 2.0, which ignores
    /// `add` and `pick`.
    public static let linkVersion = 1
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
    }

    /// `carddock://study?task=…`: opens the deck made for this item, or offers to make one from
    /// the item's notes and file text.
    public static func study(_ task: Schoolwork, theme: String? = nil) -> URL {
        var fields = describe(task)
        let source = ([task.notes] + task.attachments.map(\.text)).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: "\n")
        if !source.isEmpty { fields["source"] = String(source.prefix(sourceLimit)) }
        if let theme { fields["theme"] = theme }
        return build(scheme, "study", fields)
    }

    /// `carddock://link?deck=…&task=…`: the answer to a pick request.
    public static func link(deck: UUID, to task: Schoolwork, theme: String? = nil) -> URL {
        var fields = describe(task)
        fields["deck"] = deck.uuidString
        if let theme { fields["theme"] = theme }
        return build(scheme, "link", fields)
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
