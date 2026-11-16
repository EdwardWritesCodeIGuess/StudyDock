import XCTest
@testable import StudyDockCore

final class StudyDockTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }
    /// Monday 16 November 2026, 10:00.
    private var monday: Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: 16, hour: 10))! }

    func testRouting() {
        XCTAssertEqual(WorkKind.homework.destination, .reminders)
        XCTAssertTrue([WorkKind.quiz, .test, .project].allSatisfy { $0.destination == .calendar })
    }

    func testQuickLine() throws {
        let item = try XCTUnwrap(CaptureParser.parseLine("Bio quiz Friday 9am", now: monday, calendar: calendar))
        XCTAssertEqual(item.task.kind, .quiz)
        XCTAssertEqual(item.task.subject, "Biology")
        XCTAssertEqual(item.task.title, "Bio quiz")
        XCTAssertFalse(item.needsDate)
        XCTAssertEqual(calendar.dateComponents([.day, .hour], from: item.task.due), DateComponents(day: 20, hour: 9))
    }

    func testMissingDateNeedsReview() {
        XCTAssertTrue(CaptureParser.parse("Read chapter five")[0].needsDate)
        XCTAssertTrue(CaptureParser.parse("   \n\n").isEmpty)
    }

    func testSpokenParagraphSplits() {
        let items = CaptureParser.parse("So I have math homework due tomorrow at 5 p.m. and I also have a biology quiz on Friday. There's a history project due next week", now: monday, calendar: calendar)
        XCTAssertEqual(items.map(\.task.title), ["Math homework", "Biology quiz", "History project"])
        XCTAssertEqual(items.map(\.task.kind), [.homework, .quiz, .project])
    }

    func testPastedListStaysLinePerItem() {
        XCTAssertEqual(CaptureParser.parse("The Great Gatsby chapter 4\nSolve problems 1-12. Show your work.").count, 2)
    }

    func testBriefQuotesSources() {
        let task = Schoolwork(title: "Practice", notes: "Solve questions 1–12 and show your work.", attachments: [Attachment(name: "Worksheet.pdf", storedName: "abc.pdf", text: "Explain the difference between mitosis and meiosis.")])
        let points = BriefBuilder.points(for: task, minutes: 25)
        XCTAssertTrue(points.contains { $0.text.contains("1–12") && $0.source == "Your notes" })
        XCTAssertTrue(points.contains { $0.text.contains("mitosis") && $0.source == "Worksheet.pdf" })
    }

    func testPauseAndResumeExcludeBreakTime() {
        let now = Date(timeIntervalSince1970: 1000)
        var session = FocusSession(task: Schoolwork(title: "Study"), minutes: 10, now: now)
        session.pause(at: now.addingTimeInterval(120))
        XCTAssertEqual(session.remaining(at: now.addingTimeInterval(500)), 480)
        session.resume(at: now.addingTimeInterval(500))
        XCTAssertEqual(session.remaining(at: now.addingTimeInterval(600)), 380)
    }

    func testLibraryRoundTripAndCorruptionIsSurfaced() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("library.json")
        var state = LibrarySnapshot()
        var task = Schoolwork(title: "Test", kind: .test)
        task.externalID = "event-123"; task.exportedDestination = .calendar
        state.tasks = [task]
        try LibraryFile.write(state, to: file)
        XCTAssertEqual(try LibraryFile.read(from: file).tasks, state.tasks)
        try Data("bad json".utf8).write(to: file)
        XCTAssertThrowsError(try LibraryFile.read(from: file))
    }
}
