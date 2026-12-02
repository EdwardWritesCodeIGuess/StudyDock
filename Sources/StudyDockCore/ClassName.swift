import Foundation

/// Whether two class names mean the same class, so decks and schoolwork from one class find each
/// other even when they're written differently: "Chem" and "Chemistry Honors", "AP Bio" and
/// "Biology", "Spanish II" and "Spanish 2", "Precalc" and "Pre-Calculus", "ELA" and "English 10".
/// Not "Algebra 1" and "Algebra 2", "Pre-Calculus" and "Calculus", or "US History" and "World History".
///
/// CardDock has an identical copy (Sources/CardDockCore/ClassName.swift). Keep the two the same.
public enum ClassName {
    /// Words about a class's level or grade, not which class it is.
    static let level: Set<String> = [
        "honors", "honor", "hon", "ap", "ib", "sl", "hl", "preap", "advanced", "adv", "accelerated", "accel", "acc",
        "regular", "reg", "cp", "college", "prep", "gifted", "gt", "grade", "class", "course", "intro", "introductory",
        "introduction", "to", "of", "the", "and", "in", "for"
    ]
    /// Words followed by a number that says when a class meets, not which class it is.
    static let schedule: Set<String> = ["period", "per", "pd", "block", "hour", "section", "sec"]
    /// Short forms that aren't the start of the full word.
    static let aliases = ["ela": "english", "stats": "statistics", "pe": "physical"]
    static let roman = ["i": "1", "ii": "2", "iii": "3", "iv": "4", "v": "5", "vi": "6"]
    static let ordinal: Set<String> = ["st", "nd", "rd", "th"]

    public static func same(_ a: String, _ b: String) -> Bool {
        let a = a.trimmingCharacters(in: .whitespacesAndNewlines), b = b.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !a.isEmpty, !b.isEmpty else { return false }
        if a.caseInsensitiveCompare(b) == .orderedSame { return true }
        let x = parts(a), y = parts(b)
        // The first word names the subject: "World History" isn't "History", "Pre-Calculus" isn't "Calculus".
        guard let first = x.words.first, let other = y.words.first, alike(first, other) else { return false }
        // "Algebra 1" isn't "Algebra 2", but "Biology" is "Biology 10".
        if !x.numbers.isEmpty && !y.numbers.isEmpty && x.numbers != y.numbers { return false }
        let (short, long) = x.words.count <= y.words.count ? (x.words, y.words) : (y.words, x.words)
        return short.allSatisfy { word in long.contains { alike(word, $0) } }
    }

    /// The same word, or a short form of it at least three letters long ("chem" for "chemistry").
    static func alike(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let (short, long) = a.count <= b.count ? (a, b) : (b, a)
        return short.count >= 3 && long.hasPrefix(short)
    }

    /// The words that name the class, in order, and its numbers ("II" and "10th" count).
    static func parts(_ name: String) -> (words: [String], numbers: Set<String>) {
        let plain = name.replacingOccurrences(of: #"\([^)]*\)"#, with: " ", options: .regularExpression)
            .lowercased().folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
        let tokens = plain.split { !($0.isLetter || $0.isNumber) }.flatMap { runs(String($0)) }
        func isNumber(_ token: String) -> Bool { token.allSatisfy(\.isNumber) || roman[token] != nil }
        var words: [String] = [], numbers = Set<String>()
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            index += 1
            let next = index < tokens.count ? tokens[index] : nil
            if schedule.contains(token) {
                if let next, isNumber(next) { index += 1 }   // "Period 3"
                continue
            }
            if token == "pre", let next, next.first?.isLetter == true {
                index += 1
                if !level.contains(next) { words.append(token + next) }   // "Pre-Calculus" is "precalculus"; "Pre-AP" is a level
                continue
            }
            if token.allSatisfy(\.isNumber) { numbers.insert(Int(token).map(String.init) ?? token) }
            else if let number = roman[token] { numbers.insert(number) }
            else if let full = aliases[token] { words.append(full) }
            else if token.count >= 2 && !level.contains(token) { words.append(token) }
        }
        return (words, numbers)
    }

    /// "algebra2" as "algebra" and "2", and "10th" as "10".
    static func runs(_ token: String) -> [String] {
        var result: [String] = [], current = ""
        for character in token {
            if let last = current.last, last.isNumber != character.isNumber { result.append(current); current = "" }
            current.append(character)
        }
        if !current.isEmpty { result.append(current) }
        if result.count >= 2, result[result.count - 2].allSatisfy(\.isNumber), ordinal.contains(result[result.count - 1]) { result.removeLast() }
        return result
    }
}
