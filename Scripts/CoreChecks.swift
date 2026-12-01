import Foundation

@main
enum CoreChecks {
    static func main() throws {
        var passed = 0
        func check(_ condition: @autoclosure () -> Bool, _ title: String) {
            guard condition() else { fatalError("FAIL: \(title)") }
            passed += 1; print("PASS: \(title)")
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        // Monday 16 November 2026, 10:00.
        let monday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 16, hour: 10))!
        func parts(_ date: Date) -> DateComponents { calendar.dateComponents([.month, .day, .hour, .minute], from: date) }

        check(WorkKind.homework.destination == .reminders && [WorkKind.quiz, .test, .project].allSatisfy { $0.destination == .calendar }, "Calendar and Reminders routing")
        let captured = CaptureParser.parse("[Math] Homework tomorrow at 5pm\n[Biology] Quiz November 20, 2027 at 9am\nHistory project", now: monday, calendar: calendar)
        check(captured.count == 3 && captured[0].task.subject == "Math" && captured[1].task.kind == .quiz && captured[2].needsDate, "Bulk capture and missing-date review")
        check(parts(captured[0].task.due) == DateComponents(month: 11, day: 17, hour: 17, minute: 0) && captured[0].task.title == "Homework", "Tomorrow at 5pm resolves and leaves a clean title")
        check(CaptureParser.parse("Read chapter five")[0].needsDate && CaptureParser.parse("   \n\n").isEmpty, "Missing dates are flagged; blank input is ignored")
        check(CaptureParser.parse("Chemistry exam")[0].task.kind == .test && CaptureParser.parse("Review examples")[0].task.kind == .homework, "Type detection")

        let friday = CaptureParser.parseLine("Bio quiz Friday 9am", now: monday, calendar: calendar)!
        check(friday.task.kind == .quiz && friday.task.subject == "Biology" && !friday.needsDate && friday.hasTime
              && parts(friday.task.due) == DateComponents(month: 11, day: 20, hour: 9, minute: 0) && friday.task.title == "Bio quiz", "Weekday, time, and subject from a quick line")
        let relative = CaptureParser.parseLine("History essay due in 3 days", now: monday, calendar: calendar)!
        check(parts(relative.task.due) == DateComponents(month: 11, day: 19, hour: 17, minute: 0) && !relative.hasTime && relative.task.title == "History essay", "Relative days default to 5 PM")
        let own = CaptureParser.parseLine("AP Lang reading tonight", now: monday, calendar: calendar, subjects: ["AP Lang"])!
        check(own.task.subject == "AP Lang" && parts(own.task.due) == DateComponents(month: 11, day: 16, hour: 20, minute: 0), "Your own class names win; tonight means this evening")

        let spoken = CaptureParser.parse("So I have math homework due tomorrow at 5 p.m. and I also have a biology quiz on Friday. There's a history project due next week", now: monday, calendar: calendar)
        check(spoken.count == 3, "A dictated paragraph splits into separate assignments")
        check(spoken[0].task.title == "Math homework" && spoken[0].task.subject == "Math" && parts(spoken[0].task.due).hour == 17
              && spoken[1].task.kind == .quiz && spoken[1].task.title == "Biology quiz" && parts(spoken[1].task.due).day == 20
              && spoken[2].task.kind == .project && parts(spoken[2].task.due).day == 23, "Spoken filler is removed and each date is kept")
        check(CaptureParser.parse("The Great Gatsby chapter 4\nSolve problems 1-12. Show your work.").count == 2, "Pasted lists stay one item per line")

        let task = Schoolwork(title: "Worksheet", notes: "Solve problems 1–12 and show your work.", attachments: [Attachment(name: "worksheet.pdf", storedName: "test.pdf", text: "Explain the difference between mitosis and meiosis.")])
        let brief = BriefBuilder.points(for: task, minutes: 25)
        check(brief.contains { $0.source == "Your notes" && $0.text.contains("1–12") } && brief.contains { $0.source == "worksheet.pdf" }, "Sourced brief includes notes and file instructions")
        let now = Date(timeIntervalSince1970: 1000)
        var focus = FocusSession(task: task, minutes: 10, now: now)
        focus.pause(at: now.addingTimeInterval(120))
        check(focus.remaining(at: now.addingTimeInterval(1000)) == 480, "Pause excludes time spent away")
        focus.resume(at: now.addingTimeInterval(1000))
        check(focus.remaining(at: now.addingTimeInterval(1200)) == 280, "Resume preserves remaining duration")
        let restored = try JSONDecoder().decode(FocusSession.self, from: JSONEncoder().encode(focus))
        check(restored.remaining(at: now.addingTimeInterval(2000)) == 0 && restored.elapsed(at: now.addingTimeInterval(2000)) == 600, "Timer survives relaunch and clamps completion")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("library.json")
        var state = LibrarySnapshot(); state.tasks = [task]; state.focus = focus
        try LibraryFile.write(state, to: file)
        let loaded = try LibraryFile.read(from: file)
        check(loaded.tasks == state.tasks && loaded.focus?.end == focus.end, "Atomic persistence preserves tasks, files, and timer")
        try Data("corrupt".utf8).write(to: file)
        var rejected = false
        do { _ = try LibraryFile.read(from: file) } catch { rejected = true }
        check(rejected, "Corrupt data is surfaced instead of discarded")
        // CardDock links
        var vocab = Schoolwork(title: "Unit 3 vocab + verbs", subject: "Spanish", kind: .test, due: monday, notes: "la cocina - the kitchen",
                               attachments: [Attachment(name: "list.pdf", storedName: "x.pdf", text: "el baño - the bathroom")])
        vocab.minutes = 30
        let study = URLComponents(url: CardDockLink.study(vocab, theme: "ocean"), resolvingAgainstBaseURL: false)!
        func field(_ parts: URLComponents, _ name: String) -> String? { parts.queryItems?.first { $0.name == name }?.value }
        check(study.scheme == "carddock" && study.host == "study" && field(study, "task") == vocab.id.uuidString && field(study, "title") == "Unit 3 vocab + verbs"
              && field(study, "kind") == "test" && field(study, "theme") == "ocean", "Study Flashcards describes the item to CardDock")
        check(field(study, "source") == "la cocina - the kitchen\nel baño - the bathroom", "Notes and file text go along for making cards")
        let addURL = URL(string: "studydock://add?id=\(vocab.id.uuidString)&title=Review%3A%20Cells&subject=Biology&kind=homework&due=2026-11-17T21%3A00%3A00Z&minutes=20&notes=Learn%20it")!
        if case .add(let draft)? = CardDockLink.parse(addURL) {
            check(draft.id == vocab.id && draft.title == "Review: Cells" && draft.kind == .homework && draft.minutes == 20 && draft.destination == .reminders
                  && draft.due == Date(timeIntervalSince1970: 1_794_949_200), "A review session from CardDock becomes a draft with its id")
        } else { check(false, "Add links parse") }
        let deck = UUID()
        check(CardDockLink.parse(URL(string: "studydock://pick?deck=\(deck.uuidString)&name=Cells")!) == .pick(deck: deck, name: "Cells", subject: ""), "Pick links parse")
        check(CardDockLink.parse(URL(string: "studydock://add?title=")!) == nil && CardDockLink.parse(vocab.deepLink) == nil, "Untitled adds and task links are not CardDock requests")
        let back = URLComponents(url: CardDockLink.link(deck: deck, to: vocab), resolvingAgainstBaseURL: false)!
        check(back.host == "link" && field(back, "deck") == deck.uuidString && field(back, "task") == vocab.id.uuidString, "Picking answers CardDock with a link")
        let plist = NSDictionary(contentsOfFile: "Configuration/Info.plist")
        check(plist?["CardDockLinkVersion"] as? Int == CardDockLink.linkVersion, "Info.plist tells CardDock which links this StudyDock understands")
        print("\(passed) behavioral checks passed.")
    }
}
