import XCTest
@testable import PromptLensCore

/// 50,000 Opus 5.6 output tokens cost $1.
final class DetectorTests: XCTestCase {
    private var minute = 0
    private var lines: [String] = []

    override func setUp() { minute = 0; lines = [] }

    private func now() -> String { String(format: "2027-01-04T%02d:%02d:00.000Z", 8 + minute / 60, minute % 60) }

    /// One reply that calls one tool, and its result a minute later.
    private func use(_ tool: String, _ input: [String: Any], fails error: String? = nil, returns content: Any = "ok", agent: String? = nil, tools: [String]? = nil) {
        let id = "m\(minute)"
        lines.append(Log.reply(id, at: now(), output: 50_000, sidechain: agent != nil, tools: tools ?? [tool], toolInput: input, agent: agent))
        minute += 1
        for name in tools ?? [tool] { lines.append(Log.result(of: "\(id)-\(name)", at: now(), failed: error != nil, content: error ?? content, agent: agent)) }
        minute += 1
    }
    private func test(_ error: String? = "2 failed") { use("Bash", ["command": "npm test"], fails: error) }
    private func read(_ file: String = "a.swift", _ content: Any = "text", agent: String? = nil) { use("Read", ["file_path": file], returns: content, agent: agent) }
    private func findings() -> [Finding] { Log.ledger(lines).findings(session: "s1") }

    // MARK: Retry loop

    func testThreeIdenticalFailuresAreALoopAndOnlyTheRepeatsCount() throws {
        test(); test(); test()
        let found = findings()
        XCTAssertEqual(found.map(\.kind), [.retryLoop])
        let loop = try XCTUnwrap(found.first)
        XCTAssertEqual(loop.evidence, ["m0-Bash", "m2-Bash", "m4-Bash"])
        XCTAssertEqual(loop.id, "retryLoop:m0-Bash")
        XCTAssertEqual(try XCTUnwrap(loop.value), 2, accuracy: 1e-9)
    }

    func testTwoFailuresAreNotALoop() { test(); test(); XCTAssertEqual(findings(), []) }

    func testNumbersAndIDsInTheErrorDoNotHideALoop() {
        test("2 failed in 3.1s, run 9f3ac21b"); test("2 failed in 2.8s, run 77d0e4aa"); test("2 failed in 11s, run c01dbeef")
        XCTAssertEqual(findings().count, 1)
    }

    func testADescriptionChangeDoesNotHideALoop() {
        for text in ["Run tests", "Try again", "Once more"] { use("Bash", ["command": "npm test", "description": text], fails: "2 failed") }
        XCTAssertEqual(findings().count, 1)
    }

    func testDifferentErrorsAreProgress() { test("a failed"); test("b failed"); test("c failed"); XCTAssertEqual(findings(), []) }

    func testAnEditBetweenIsNotALoop() {
        test(); test(); use("Edit", ["file_path": "a.swift"]); test()
        XCTAssertEqual(findings(), [])
    }

    func testAShellCommandThatMayChangeFilesResets() {
        test(); test(); use("Bash", ["command": "sed -i '' s/a/b/ a.swift"]); test()
        XCTAssertEqual(findings(), [])
    }

    func testAShellCommandThatOnlyLooksDoesNotReset() {
        test(); use("Bash", ["command": "cd src && git status | head -5"]); test(); use("Bash", ["command": "cat a.swift"]); test()
        XCTAssertEqual(findings().map(\.kind), [.retryLoop])
    }

    func testRedirectingOutputCountsAsAChange() {
        test(); test(); use("Bash", ["command": "echo hi > a.swift"]); test()
        XCTAssertEqual(findings(), [])
    }

    func testAPromptFromTheUserResets() {
        test(); test(); lines.append(Log.prompt(at: now())); minute += 1; test()
        XCTAssertEqual(findings(), [])
    }

    func testRetryingThatWorksIsNotWaste() { test(); test(); test(); test(nil); XCTAssertEqual(findings(), []) }

    func testWaitingOnSomethingIsNotALoop() {
        for _ in 0..<4 { use("Bash", ["command": "sleep 60; gh run view 12"], fails: "still running") }
        XCTAssertEqual(findings(), [])
    }

    // MARK: Repeated read

    func testUnchangedRereadIsFlaggedOncePerFile() throws {
        read(); read(); use("Bash", ["command": "make"]); read(); read("b.swift")
        let found = findings()
        XCTAssertEqual(found.map(\.kind), [.repeatedRead])
        XCTAssertEqual(found.first?.evidence.count, 3)
        XCTAssertEqual(try XCTUnwrap(found.first?.value), 2, accuracy: 1e-9)
    }

    func testChangedContentIsNotARepeat() { read("a", "one"); read("a", "two"); XCTAssertEqual(findings(), []) }

    func testCheckingAFileAfterEditingItIsNotARepeat() {
        read("a", "one"); use("Edit", ["file_path": "a"]); read("a", "one")
        XCTAssertEqual(findings(), [])
        use("Edit", ["file_path": "b"]); read("a", "one")
        XCTAssertEqual(findings().map(\.kind), [.repeatedRead], "editing another file does not explain it")
    }

    func testRedrawnImageIsNotARepeat() {
        let image = { (data: String) in [["type": "image", "source": ["type": "base64", "data": data]] as [String: Any]] }
        read("a.png", image("AAAA")); read("a.png", image("BBBB"))
        XCTAssertEqual(findings(), [])
        read("a.png", image("BBBB"))
        XCTAssertEqual(findings().map(\.kind), [.repeatedRead])
    }

    func testAnotherRangeIsNotARepeat() {
        use("Read", ["file_path": "a", "offset": 1], returns: "x"); use("Read", ["file_path": "a", "offset": 200], returns: "x")
        XCTAssertEqual(findings(), [])
    }

    func testReadingAgainAfterCompactionIsNeeded() {
        read(); lines.append(Log.compaction(at: now())); minute += 1; read()
        XCTAssertEqual(findings(), [])
    }

    func testASubagentHasItsOwnMemory() { read(); read(agent: "helper"); XCTAssertEqual(findings(), []) }

    // MARK: Cache expiry

    private func reply(at time: String, read: Int = 0, write1h: Int = 0, write5m: Int = 0, model: String = "claude-opus-5-6") {
        lines.append(Log.reply("c\(lines.count)", model: model, at: "2027-01-04T\(time):00.000Z", cacheRead: read, write5m: write5m, write1h: write1h))
    }

    func testReloadAfterTheCacheExpiresIsFlaggedWithItsExtraCost() throws {
        reply(at: "10:00", write1h: 200_000); reply(at: "12:30", read: 20_000, write1h: 190_000)
        let found = findings()
        XCTAssertEqual(found.map(\.kind), [.cacheExpiry])
        let expiry = try XCTUnwrap(found.first)
        XCTAssertEqual(expiry.evidence, ["c0", "c1"])
        XCTAssertEqual(expiry.idle, 9000)
        // 180,000 tokens had been cached. Writing again costs $8 per million instead of $0.20 to read.
        XCTAssertEqual(try XCTUnwrap(expiry.value), 180_000 * 7.8 / 1e6, accuracy: 1e-9)
    }

    func testFiveMinuteCachesExpireSooner() {
        reply(at: "10:00", write5m: 100_000); reply(at: "10:12", write5m: 100_000)
        XCTAssertEqual(findings().map(\.kind), [.cacheExpiry])
    }

    func testReloadWithinTheHourHasAnotherCause() { reply(at: "10:00", write1h: 200_000); reply(at: "10:30", write1h: 200_000); XCTAssertEqual(findings(), []) }
    func testKeptCacheIsFine() { reply(at: "10:00", write1h: 200_000); reply(at: "13:00", read: 200_000, write1h: 25_000); XCTAssertEqual(findings(), []) }
    func testModelChangeIsAChoice() { reply(at: "10:00", write1h: 200_000); reply(at: "13:00", write1h: 200_000, model: "claude-sonnet-5-6"); XCTAssertEqual(findings(), []) }
    func testCompactionExplainsAReload() {
        reply(at: "10:00", write1h: 200_000); lines.append(Log.compaction(at: "2027-01-04T12:59:00.000Z")); reply(at: "13:00", write1h: 60_000)
        XCTAssertEqual(findings(), [])
    }

    // MARK: General

    func testOneCostIsNeverCountedInTwoFindings() throws {
        read() // 50,000 output tokens, $1
        lines.append(Log.reply("big", at: "2027-01-04T08:03:00.000Z", write1h: 200_000))
        lines.append(Log.reply("again", at: "2027-01-04T12:00:00.000Z", output: 50_000, write1h: 200_000, tools: ["Read"], toolInput: ["file_path": "a.swift"]))
        lines.append(Log.result(of: "again-Read", at: "2027-01-04T12:01:00.000Z", content: "text"))
        let values = Dictionary(uniqueKeysWithValues: findings().map { ($0.kind, $0.value ?? 0) })
        XCTAssertEqual(try XCTUnwrap(values[.cacheExpiry]), 200_000 * 7.8 / 1e6, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(values[.repeatedRead]), 1 + 200_000 * 0.2 / 1e6, accuracy: 1e-9, "the reload belongs to the expired cache")
    }

    func testUnknownPriceGivesNoValue() {
        reply(at: "10:00", write1h: 200_000, model: "claude-future-9"); reply(at: "13:00", write1h: 200_000, model: "claude-future-9")
        XCTAssertEqual(findings().count, 1)
        XCTAssertNil(findings().first?.value)
    }
}
