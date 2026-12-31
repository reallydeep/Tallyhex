import XCTest
@testable import PromptLensCore

final class LogReaderTests: XCTestCase {
    private var root: URL!
    private var file: URL { root.appendingPathComponent("project/session.jsonl") }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("promptlens-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

    private func append(_ text: String) throws {
        if !FileManager.default.fileExists(atPath: file.path) { try Data().write(to: file) }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
    }

    func testReadingInPiecesMatchesReadingAtOnce() async throws {
        let text = [Log.title("T"), Log.prompt(at: "2027-01-04T09:59:00.000Z"), Log.reply("m1", output: 10, tools: ["Bash"]), Log.reply("m1", output: 10), Log.result(of: "m1-Bash", at: "2027-01-04T10:01:00.000Z"), Log.reply("m2", output: 20), Log.recorded(3, start: 1)].joined(separator: "\n") + "\n"
        let pieces = LogReader(root: root)
        let bytes = Array(text.utf8)
        for start in stride(from: 0, to: bytes.count, by: 97) {
            try append(String(decoding: bytes[start..<min(start + 97, bytes.count)], as: UTF8.self))
            try await pieces.refresh()
        }
        let split = try await pieces.refresh()
        let whole = try await LogReader(root: root).refresh()
        XCTAssertEqual(whole.calls.count, 2)
        XCTAssertEqual(split.calls, whole.calls)
        XCTAssertEqual(split.cost(session: "s1"), whole.cost(session: "s1"))
        XCTAssertEqual(split.timeline(session: "s1"), whole.timeline(session: "s1"))
        XCTAssertEqual(whole.sessions(from: .distantPast).first?.title, "T")
        XCTAssertEqual(split.unreadableLines, 0)
    }

    func testReplacedShorterFileIsReadAgain() async throws {
        let reader = LogReader(root: root)
        try append([Log.reply("m1", output: 1), Log.reply("m2", output: 1)].joined(separator: "\n") + "\n")
        try await reader.refresh()
        try Data((Log.reply("m3", output: 1) + "\n").utf8).write(to: file)
        let ledger = try await reader.refresh()
        XCTAssertNotNil(ledger.calls["m3"])
    }

    func testOldFilesAreSkipped() async throws {
        try append(Log.reply("m1", output: 1) + "\n")
        try FileManager.default.setAttributes([.modificationDate: date("2020-01-01T00:00:00Z")], ofItemAtPath: file.path)
        let recent = try await LogReader(root: root).refresh(modifiedSince: date("2026-01-01T00:00:00Z"))
        XCTAssertTrue(recent.calls.isEmpty)
        let all = try await LogReader(root: root).refresh()
        XCTAssertEqual(all.calls.count, 1)
    }

    func testMissingFolderIsAnErrorNotAnEmptyDay() async {
        do {
            try await LogReader(root: root.appendingPathComponent("nope")).refresh()
            XCTFail("expected an error")
        } catch {}
    }
}
