import XCTest
@testable import PromptLensCore

/// One million Opus 5.6 output tokens cost $20, so 50,000 cost $1.
final class StatementTests: XCTestCase {
    private let dollar = 50_000
    private func lines(_ rows: [String]) -> [String: Int] {
        let calls = Array(Log.ledger(rows).calls.values)
        return Dictionary(uniqueKeysWithValues: Statement(calls: calls).lines.map { ($0.label, $0.cents) })
    }

    func testToolsAreGroupedIntoPlainCauses() {
        XCTAssertEqual(lines([
            Log.reply("a", output: 7 * dollar, tools: ["Bash"]), Log.reply("b", output: dollar, tools: ["Edit"]),
            Log.reply("c", output: 3 * dollar, tools: ["Read"]), Log.reply("d", output: 2 * dollar, tools: ["mcp__claude_ai_Vercel__get_project"]),
            Log.reply("e", output: dollar, tools: ["AskUserQuestion"]), Log.reply("f", output: 4 * dollar),
            Log.reply("g", output: 5 * dollar, sidechain: true, tools: ["Bash"], agent: "web-fetch")
        ]), ["Commands and edits": 800, "Reading and search": 300, "Vercel (MCP)": 200, "Other tools": 100, "Conversation": 400, "Subagent: web-fetch": 500])
    }

    func testReplyWithSeveralToolsIsSplitEvenly() {
        XCTAssertEqual(lines([Log.reply("a", output: 3 * dollar, tools: ["Read#1", "Read#2", "Bash"])]), ["Reading and search": 200, "Commands and edits": 100])
    }

    func testToolsOnSeparateRowsOfOneReplyAreAllCountedOnce() {
        let first = Log.reply("a", output: 2 * dollar, tools: ["Read"])
        XCTAssertEqual(lines([Log.reply("a", output: 2 * dollar), first, Log.reply("a", output: 2 * dollar, tools: ["Bash"]), first]),
                       ["Reading and search": 100, "Commands and edits": 100])
    }

    func testMCPServerNamesAreReadable() {
        XCTAssertEqual(Cause(tool: "mcp__claude-in-chrome__computer").label, "Claude in chrome (MCP)")
        XCTAssertEqual(Cause(tool: "mcp__github__list_issues").label, "GitHub (MCP)")
        XCTAssertEqual(Cause(tool: "mcp__claude_ai_Google_Drive__search_files").label, "Google Drive (MCP)")
    }

    func testRoundedLinesAlwaysAddUpToTheRoundedTotal() {
        // Each third of a cent would round to zero on its own.
        let thirds = Log.ledger([Log.reply("a", output: 500, tools: ["Read", "Bash", "AskUserQuestion"])])
        XCTAssertEqual(Statement(calls: Array(thirds.calls.values)).lines.map(\.cents), [1])

        let tools = ["Bash", "Read", "Skill", "mcp__a__x", "mcp__b__x", "mcp__c__x"]
        for seed in 1...300 {
            let rows = (0..<7).map { i in Log.reply("m\(i)", output: (seed * 7919 * (i + 3)) % 90_001, tools: Array(tools.prefix((seed + i) % 7))) }
            let calls = Array(Log.ledger(rows).calls.values)
            let statement = Statement(calls: calls, notItemized: Double(seed) * 0.00137)
            let exact = calls.reduce(Double(seed) * 0.00137) { $0 + $1.cost! }
            XCTAssertEqual(statement.lines.reduce(0) { $0 + $1.cents }, statement.totalCents, "seed \(seed)")
            XCTAssertEqual(statement.totalCents, Int((exact * 100).rounded()), "seed \(seed)")
            XCTAssertEqual(statement.top(4).reduce(0) { $0 + $1.cents }, statement.totalCents, "seed \(seed)")
        }
    }

    func testSmallCausesAreCombinedOnlyWhenThereAreTooMany() {
        let rows = [("Bash", 5), ("Read", 4), ("Skill", 3), ("mcp__a__x", 2), ("mcp__b__x", 1)].enumerated()
            .map { Log.reply("m\($0)", output: $1.1 * dollar, tools: [$1.0]) }
        let five = Statement(calls: Array(Log.ledger(rows).calls.values))
        XCTAssertEqual(five.top(4).map(\.label), ["Commands and edits", "Reading and search", "Other tools", "Everything else"])
        XCTAssertEqual(five.top(4).last?.cents, 300)
        XCTAssertEqual(five.top(5).last?.label, "B (MCP)")
    }

    func testUnlistedAmountCountsTowardTheDayOnlyWhenTheWholeSessionIsInIt() {
        let ledger = Log.ledger([
            Log.reply("a", session: "today", at: "2027-01-04T10:00:00.000Z", output: dollar), Log.recorded(1.5, start: 1, session: "today"),
            Log.reply("b", session: "overnight", at: "2027-01-03T23:00:00.000Z", output: dollar),
            Log.reply("c", session: "overnight", at: "2027-01-04T01:00:00.000Z", output: dollar), Log.recorded(9, start: 1, session: "overnight")
        ])
        let day = ledger.statement(from: date("2027-01-04T00:00:00Z"), to: date("2027-01-05T00:00:00Z"))
        XCTAssertEqual(day.totalCents, 250)
        XCTAssertEqual(day.lines.map(\.label), ["Conversation", "Not itemized by Claude Code"])
    }

    func testHourlyBarsRunFromTheStartThroughTheCurrentHour() {
        let ledger = Log.ledger([Log.reply("a", at: "2027-01-04T00:10:00.000Z", output: dollar), Log.reply("b", at: "2027-01-04T02:59:59.000Z", output: 2 * dollar),
                                 Log.reply("old", at: "2027-01-03T23:59:59.000Z", output: dollar)])
        let bars = ledger.hourly(from: date("2027-01-04T00:00:00Z"), now: date("2027-01-04T03:20:00Z"))
        XCTAssertEqual(bars.count, 4)
        for (bar, expected) in zip(bars, [1.0, 0, 2, 0]) { XCTAssertEqual(bar, expected, accuracy: 1e-9) }
    }

    func testDisplayState() {
        let then = date("2027-01-04T10:00:00Z")
        XCTAssertEqual(DisplayState(lastSuccess: nil, lastReadFailed: false, hasCalls: false), .loading)
        XCTAssertEqual(DisplayState(lastSuccess: nil, lastReadFailed: true, hasCalls: false), .failed)
        XCTAssertEqual(DisplayState(lastSuccess: then, lastReadFailed: false, hasCalls: false), .empty)
        XCTAssertEqual(DisplayState(lastSuccess: then, lastReadFailed: false, hasCalls: true), .ready)
        XCTAssertEqual(DisplayState(lastSuccess: then, lastReadFailed: true, hasCalls: true), .stale(since: then))
        XCTAssertEqual(DisplayState(lastSuccess: then, lastReadFailed: true, hasCalls: false), .failed)
    }
}
