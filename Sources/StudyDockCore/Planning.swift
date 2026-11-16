import Foundation

public struct CaptureCandidate: Identifiable, Sendable {
    public var id = UUID()
    public var task: Schoolwork
    /// No day was found in the text. The item must be confirmed before it is exported.
    public var needsDate: Bool
    /// A clock time was stated. When false, callers may suggest one (for example the class start).
    public var hasTime: Bool
    public init(task: Schoolwork, needsDate: Bool, hasTime: Bool = true) {
        self.task = task; self.needsDate = needsDate; self.hasTime = hasTime
    }
}

private struct RegexMatch {
    let range: Range<String.Index>
    let groups: [String?]
}

private extension String {
    func match(_ pattern: String) -> RegexMatch? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let found = regex.firstMatch(in: self, range: NSRange(startIndex..., in: self)),
              let range = Range(found.range, in: self) else { return nil }
        let groups = (0..<found.numberOfRanges).map { index in
            Range(found.range(at: index), in: self).map { String(self[$0]) }
        }
        return RegexMatch(range: range, groups: groups)
    }
    func replacingPattern(_ pattern: String, with template: String) -> String {
        replacingOccurrences(of: pattern, with: template, options: [.regularExpression, .caseInsensitive])
    }
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

public enum CaptureParser {
    public static let commonSubjects = [
        "Math", "Algebra", "Geometry", "Calculus", "Statistics", "Biology", "Chemistry", "Physics", "Science",
        "English", "Literature", "History", "Geography", "Government", "Civics", "Economics", "Psychology",
        "Spanish", "French", "German", "Latin", "Art", "Music", "Computer Science", "Health"
    ]
    private static let aliases = [
        "bio": "Biology", "chem": "Chemistry", "calc": "Calculus", "lit": "Literature", "econ": "Economics",
        "ela": "English", "gov": "Government", "stats": "Statistics", "psych": "Psychology", "comp sci": "Computer Science"
    ]
    private static let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
    private static let numbers = ["a": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7]

    /// One item per line. A single spoken paragraph is split into separate assignments first.
    public static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current, subjects: [String] = []) -> [CaptureCandidate] {
        splitSpoken(text).compactMap { parseLine($0, now: now, calendar: calendar, subjects: subjects) }
    }

    /// Lists keep one item per line. A lone paragraph (typical of dictation) is split on sentence ends
    /// and on phrases such as "and I also have", so "math homework tomorrow and I have a bio quiz Friday" becomes two items.
    public static func splitSpoken(_ text: String) -> [String] {
        let lines = text.components(separatedBy: .newlines).map(\.trimmed).filter { !$0.isEmpty }
        guard lines.count == 1, let line = lines.first, !line.hasPrefix("[") else { return lines }
        let separator = "\u{1F}"
        var marked = line.replacingPattern(#"(?<![ap]\.m)(?<!\bch)(?<!\bpg)(?<!\bpp)(?<!\bvs)(?<!\bno)(?<=[a-z0-9\)])[.!?;]+\s+(?=\S)"#, with: separator)
        marked = marked.replacingPattern(#",?\s+\b(?:and then|and also|and|also|plus|then)\s+(?=(?:i|i've|i’ve|we|we've|there's|there’s|there is|my)\b)"#, with: separator)
        marked = marked.replacingPattern(#",?\s+\b(?:and then|and also|also|plus)\s+(?=(?:a|an|the|for)\s)"#, with: separator)
        var parts: [String] = []
        for chunk in marked.components(separatedBy: separator).map(\.trimmed) where !chunk.isEmpty {
            // Fragments such as "at 9am" belong to the assignment before them.
            if chunk.split(separator: " ").count < 3, let last = parts.popLast() { parts.append(last + " " + chunk) }
            else { parts.append(chunk) }
        }
        return parts
    }

    public static func parseLine(_ raw: String, now: Date = Date(), calendar: Calendar = .current, subjects: [String] = []) -> CaptureCandidate? {
        var line = raw.trimmed
        guard !line.isEmpty else { return nil }
        var subject = ""
        if line.hasPrefix("["), let end = line.firstIndex(of: "]") {
            subject = String(line[line.index(after: line.startIndex)..<end]).trimmed
            line = String(line[line.index(after: end)...]).trimmed
        }
        let lower = line.lowercased()
        let kind: WorkKind = lower.range(of: #"\b(test|exam|midterm|final)\b"#, options: .regularExpression) != nil ? .test
            : lower.range(of: #"\bquiz\b"#, options: .regularExpression) != nil ? .quiz
            : lower.range(of: #"\b(project|presentation)\b"#, options: .regularExpression) != nil ? .project : .homework
        if subject.isEmpty { subject = detectSubject(lower, known: subjects) }

        var title = line
        var day: Date?
        var defaultHour = 17
        let today = calendar.startOfDay(for: now)
        let dayPattern = #"\b(?:(?:due|by|on|for|this|until|is)\s+)*(day after tomorrow|today|tonight|tomorrow|next week|(?:next\s+)?(?:sunday|monday|tuesday|wednesday|thursday|friday|saturday)|in\s+(?:\d+|a|one|two|three|four|five|six|seven)\s+(?:days?|weeks?))\b"#
        if let found = title.match(dayPattern), let phrase = found.groups[1]?.lowercased() {
            var offset = 0
            if phrase == "day after tomorrow" { offset = 2 }
            else if phrase == "tomorrow" { offset = 1 }
            else if phrase == "tonight" { defaultHour = 20 }
            else if phrase == "next week" { offset = 7 }
            else if phrase.hasPrefix("in ") {
                let words = phrase.split(separator: " ").map(String.init)
                let count = Int(words[1]) ?? numbers[words[1]] ?? 1
                offset = count * (words[2].hasPrefix("week") ? 7 : 1)
            } else if let index = weekdays.firstIndex(where: { phrase.hasSuffix($0) }) {
                let current = calendar.component(.weekday, from: now) - 1
                offset = (index - current + 7) % 7
                if offset == 0 { offset = 7 }
            }
            day = calendar.date(byAdding: .day, value: offset, to: today)
            title.removeSubrange(found.range)
        }

        var clock: (hour: Int, minute: Int)?
        if let found = title.match(#"\b(?:(?:at|by|around|before)\s+|@\s*)?(\d{1,2})(?::(\d{2}))?\s*(a\.?m\.?|p\.?m\.?)(?![a-z])"#),
           var hour = found.groups[1].flatMap({ Int($0) }), (1...12).contains(hour) {
            let pm = found.groups[3]?.lowercased().hasPrefix("p") == true
            hour = hour % 12 + (pm ? 12 : 0)
            clock = (hour, found.groups[2].flatMap { Int($0) } ?? 0)
            title.removeSubrange(found.range)
        } else if let found = title.match(#"\b(?:(?:at|by|around|before)\s+)(\d{1,2}):(\d{2})\b"#),
                  let hour = found.groups[1].flatMap({ Int($0) }), let minute = found.groups[2].flatMap({ Int($0) }), hour < 24, minute < 60 {
            clock = (hour, minute)
            title.removeSubrange(found.range)
        } else if let found = title.match(#"\b(?:(?:at|by|around|before)\s+)?(noon|midnight)\b"#) {
            clock = found.groups[1]?.lowercased() == "noon" ? (12, 0) : (23, 59)
            title.removeSubrange(found.range)
        }

        if day == nil, let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue),
           let found = detector.matches(in: title, range: NSRange(title.startIndex..., in: title)).first,
           let date = found.date, let range = Range(found.range, in: title) {
            let phrase = String(title[range])
            // Accept written calendar dates only. Bare numbers and times are too easy to misread.
            if phrase.match(#"(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)|\d{1,2}/\d{1,2}|\d{4}-\d{2}"#) != nil {
                day = calendar.startOfDay(for: date)
                if clock == nil, phrase.match(#"\d{1,2}(:\d{2})?\s*(am|pm)|\d{1,2}:\d{2}"#) != nil {
                    let parts = calendar.dateComponents([.hour, .minute], from: date)
                    clock = (parts.hour ?? 17, parts.minute ?? 0)
                }
                title.removeSubrange(range)
                title = title.replacingPattern(#"\b(?:due|by|on|for|until)\s*$"#, with: "")
            }
        }

        let needsDate = day == nil
        var base = day ?? today
        if needsDate, let clock, let candidate = calendar.date(bySettingHour: clock.hour, minute: clock.minute, second: 0, of: today), candidate < now {
            base = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        }
        let due = calendar.date(bySettingHour: clock?.hour ?? defaultHour, minute: clock?.minute ?? 0, second: 0, of: base) ?? now
        title = cleanTitle(title)
        if title.isEmpty { title = line }
        let task = Schoolwork(title: title, subject: subject, kind: kind, due: due)
        return CaptureCandidate(task: task, needsDate: needsDate, hasTime: clock != nil)
    }

    static func detectSubject(_ lower: String, known: [String]) -> String {
        func contains(_ word: String) -> Bool {
            lower.range(of: "\\b" + NSRegularExpression.escapedPattern(for: word.lowercased()) + "\\b", options: .regularExpression) != nil
        }
        let named = known.map(\.trimmed).filter { !$0.isEmpty }
        if let own = named.first(where: contains) { return own }
        for (short, full) in aliases.sorted(by: { $0.key < $1.key }) where contains(short) {
            return named.first { $0.caseInsensitiveCompare(full) == .orderedSame } ?? full
        }
        return commonSubjects.sorted { $0.count > $1.count }.first(where: contains) ?? ""
    }

    static func cleanTitle(_ raw: String) -> String {
        var title = raw.replacingPattern(#"\s{2,}"#, with: " ").trimmed
        // Spoken lead-ins: "so I also have a…", "there's a…", "I need to finish my…".
        let leadIn = #"^(?:(?:so|um+|uh+|okay|ok|and|also|then|well|oh|plus|first|next)[,\s]+)*(?:(?:i|we)(?:'ve|’ve|\s+have|\s+also\s+have|\s+need|\s+got)(?:\s+got)?(?:\s+to\s+(?:do|finish|complete|turn\s+in|work\s+on|study\s+for))?|there(?:'s|’s|\s+is)|i\s+need\s+to(?:\s+(?:do|finish|complete|turn\s+in|work\s+on|study\s+for))?)\s+(?:(?:a|an|my|the|some|this)\s+)?"#
        if let found = title.match(leadIn) { title.removeSubrange(found.range) }
        title = title.replacingPattern(#"^(?:(?:so|um+|uh+|okay|ok)[,\s]+)+"#, with: "")
        for _ in 0..<3 {
            title = title.replacingPattern(#"[\s,.;:–-]+$"#, with: "")
            title = title.replacingPattern(#"\s+(?:due|by|on|at|for|is|that's|that’s|that is|which is|and)$"#, with: "")
        }
        title = title.replacingPattern(#"\s{2,}"#, with: " ").trimmed
        return title.prefix(1).uppercased() + title.dropFirst()
    }

    public static func appending(_ transcript: String, to draft: String) -> String {
        guard !transcript.isEmpty else { return draft }
        guard !draft.isEmpty else { return transcript }
        return draft + (draft.last?.isNewline == true ? "" : "\n") + transcript
    }
}

public struct BriefPoint: Identifiable, Equatable, Sendable {
    public var id: String { source + text }
    public var text: String
    public var source: String
    public init(_ text: String, source: String) { self.text = text; self.source = source }
}

public enum BriefBuilder {
    /// Extracts instructions rather than inventing requirements. Source labels remain visible.
    public static func points(for task: Schoolwork, minutes: Int) -> [BriefPoint] {
        var points: [BriefPoint] = []
        let opening: String
        switch task.kind {
        case .homework: opening = "Work on \(task.title). Mark the questions you need help with."
        case .quiz, .test: opening = "Review \(task.title), then test yourself without looking at your notes."
        case .project: opening = "Move \(task.title) forward by finishing one concrete part."
        }
        points.append(BriefPoint(opening, source: "Session plan"))
        var seen = Set<String>()
        let sources = [("Your notes", task.notes)] + task.attachments.map { ($0.name, $0.text) }
        for (source, text) in sources {
            let lines = text.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { $0.count > 12 }
            let ranked = lines.enumerated().sorted { a, b in
                let first = score(a.element), second = score(b.element)
                return first == second ? a.offset < b.offset : first > second
            }
            var sourceCount = 0
            for (_, line) in ranked {
                let clean = line.replacingOccurrences(of: #"^[\s•\-*]+"#, with: "", options: .regularExpression)
                guard seen.insert(clean.lowercased()).inserted else { continue }
                let clipped = clean.count > 230 ? String(clean.prefix(227)) + "…" : clean
                points.append(BriefPoint(clipped, source: source)); sourceCount += 1
                if sourceCount >= 2 || points.count >= 5 { break }
            }
            if points.count >= 5 { break }
        }
        if !task.attachments.isEmpty && points.count == 1 {
            points.append(BriefPoint("Open \(task.attachments.map(\.name).joined(separator: ", ")) and check the instructions before you start.", source: "Attached files"))
        }
        points.append(BriefPoint("Spend about \(max(1, minutes - 3)) minutes working, then use the last \(min(3, minutes)) to check your progress and write the next step.", source: "Session plan"))
        return points
    }
    private static func score(_ line: String) -> Int {
        let lower = line.lowercased()
        return ["complete", "solve", "read", "write", "review", "submit", "chapter", "pages", "problem", "explain", "compare", "study", "prepare", "due", "learn"]
            .reduce(0) { $0 + (lower.contains($1) ? 1 : 0) }
    }
}
