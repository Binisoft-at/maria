import XCTest
@testable import MariaCore

final class TestFeedbackTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!

    func testPicturesAreNumberedPerNote() {
        XCTAssertEqual(TestFeedbackReport.imageName(note: 0, image: 0), "01-1.jpg")
        XCTAssertEqual(TestFeedbackReport.imageName(note: 0, image: 1), "01-2.jpg")
        XCTAssertEqual(TestFeedbackReport.imageName(note: 11, image: 2, ext: "png"), "12-3.png")
    }

    func testTheReportReadsLikeAMessage() {
        let first = TestNote(createdAt: Date(timeIntervalSince1970: 1_798_536_720), text: "  The frame fills too fast.  ",
                             images: ["a.jpg", "b.jpg"], place: "Routine · Plank", build: "1.1.0 (38)")
        let second = TestNote(createdAt: Date(timeIntervalSince1970: 1_798_540_320), images: ["c.jpg"])
        let report = TestFeedbackReport.markdown([first, second], device: "iPhone · iOS 26.2",
                                                 exportedAt: Date(timeIntervalSince1970: 1_798_543_920), timeZone: utc)
        let lines = report.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        XCTAssertTrue(lines[0].contains("2"), lines[0])
        XCTAssertTrue(lines[1].hasPrefix("iPhone · iOS 26.2 · "), lines[1])
        XCTAssertTrue(lines[1].contains("2026"), lines[1])
        XCTAssertTrue(lines[1].contains("3"), "the picture count: \(lines[1])")
        XCTAssertEqual(lines[3], "### 1 · 29.12. 09:32 · Build 1.1.0 (38) · Routine · Plank")
        XCTAssertEqual(lines[4], "The frame fills too fast.")
        XCTAssertTrue(lines[5].hasSuffix("01-1.jpg, 01-2.jpg"), lines[5])
        XCTAssertEqual(lines[7], "### 2 · 29.12. 10:32")
        XCTAssertTrue(lines[8].hasPrefix("("), "a note with pictures only says so: \(lines[8])")
        XCTAssertTrue(lines[9].hasSuffix("02-1.jpg"), lines[9])
        XCTAssertTrue(report.hasSuffix("\n"))
    }

    func testEmptyNotesAreRecognised() {
        XCTAssertTrue(TestNote(text: " \n ").isEmpty)
        XCTAssertFalse(TestNote(text: "x").isEmpty)
        XCTAssertFalse(TestNote(images: ["a.jpg"]).isEmpty)
    }

    func testNotesFromAnOlderBuildStillOpen() throws {
        let id = UUID()
        let json = #"{"id":"\#(id.uuidString)","text":"hello"}"#
        let note = try JSONDecoder().decode(TestNote.self, from: Data(json.utf8))
        XCTAssertEqual(note.id, id)
        XCTAssertEqual(note.text, "hello")
        XCTAssertEqual(note.images, [])
        XCTAssertNil(note.exportedAt)
        let again = try JSONDecoder().decode(TestNote.self, from: JSONEncoder().encode(note))
        XCTAssertEqual(again, note)
    }
}
