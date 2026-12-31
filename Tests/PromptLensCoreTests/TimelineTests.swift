import XCTest
@testable import PromptLensCore

/// One million Opus 5.6 output tokens cost $20, so 50,000 cost $1.
final class TimelineTests: XCTestCase {
    private func time(_ clock: String) -> String { "2027-01-04T\(clock).000Z" }
    private func moment(_ clock: String) -> Date { date("2027-01-04T\(clock)Z") }

    private var session: Ledger {
        Log.ledger([
            Log.title("First title"), Log.title("Fix the login test"),
            Log.prompt(at: time("10:00:00")),
            Log.reply("a", at: time("10:00:05"), output: 100_000), Log.reply("a", at: time("10:00:08"), output: 100_000, tools: ["Bash"], folder: "/Users/x/shop"),
            Log.result(of: "a-Bash", at: time("10:00:38"), failed: true),
            Log.reply("b", at: time("10:00:40"), output: 50_000, tools: ["mcp__github__x"]),
            Log.result(of: "b-mcp__github__x", at: time("10:00:44")),
            Log.prompt(at: time("10:00:41"), agent: "helper"),
            Log.reply("sub", at: time("10:00:50"), output: 50_000, sidechain: true, agent: "helper"),
            Log.reply("c", at: time("10:00:59"), output: 50_000)
        ])
    }

    func testReplyRunsFromThePromptToItsLastRow() {
        let call = session.calls["a"]
        XCTAssertEqual(call?.start, moment("10:00:00"))
        XCTAssertEqual(call?.end, moment("10:00:08"))
    }

    func testReplyAfterAToolStartsWhenTheResultArrives() {
        XCTAssertEqual(session.calls["b"]?.start, moment("10:00:38"))
        XCTAssertEqual(session.calls["c"]?.start, moment("10:00:44"), "a subagent's prompt must not move the main clock")
        XCTAssertEqual(session.calls["sub"]?.start, moment("10:00:41"))
    }

    func testEveryEventIsOneLogRecord() {
        let timeline = session.timeline(session: "s1")
        XCTAssertEqual(timeline.events.map(\.id), ["a", "a-Bash", "b", "b-mcp__github__x", "sub", "c"])
        XCTAssertEqual(Set(timeline.lanes.flatMap(\.events).map(\.id)), Set(timeline.events.map(\.id)))
        XCTAssertEqual(timeline.lanes.map(\.label), ["Model", "Commands and edits", "GitHub (MCP)", "Subagent: helper"])
    }

    func testRowsOutOfOrderNeverMakeAnEventEndBeforeItStarts() {
        let ledger = Log.ledger([Log.prompt(at: time("10:05:00")), Log.reply("a", at: time("10:00:00"), output: 1, tools: ["Bash"]),
                                 Log.result(of: "a-Bash", at: time("09:59:00"))])
        XCTAssertEqual(ledger.calls["a"]?.start, moment("10:00:00"))
        for event in ledger.timeline(session: "s1").events { XCTAssertLessThanOrEqual(event.start, event.end, event.id) }
    }

    func testToolEventHasItsTimesAndFailure() throws {
        let bash = try XCTUnwrap(session.timeline(session: "s1").events.first { $0.id == "a-Bash" })
        XCTAssertEqual(bash.start, moment("10:00:08"))
        XCTAssertEqual(bash.end, moment("10:00:38"))
        XCTAssertTrue(bash.failed)
        XCTAssertNil(bash.cost)
        XCTAssertEqual(bash.name, "Bash")
    }

    func testToolWithoutAResultIsShownAsAMoment() throws {
        let ledger = Log.ledger([Log.reply("a", at: time("10:00:05"), output: 1, tools: ["Read"])])
        let read = try XCTUnwrap(ledger.timeline(session: "s1").events.first { $0.id == "a-Read" })
        XCTAssertEqual(read.start, read.end)
    }

    func testPositionsAreEvenWithoutBreaks() {
        let timeline = session.timeline(session: "s1")
        XCTAssertEqual(timeline.position(of: moment("10:00:00")), 0, accuracy: 1e-9)
        XCTAssertEqual(timeline.position(of: moment("10:00:59")), 1, accuracy: 1e-9)
        XCTAssertEqual(timeline.position(of: moment("10:00:29")), 29.0 / 59, accuracy: 1e-9)
        XCTAssertTrue(timeline.breaks.isEmpty)
    }

    func testLongIdleTimeIsSqueezedAndReported() {
        let ledger = Log.ledger([
            Log.prompt(at: time("10:00:00")), Log.reply("a", at: time("10:01:40"), output: 1),
            Log.prompt(at: time("18:00:00")), Log.reply("b", at: time("18:01:40"), output: 1)
        ])
        let timeline = ledger.timeline(session: "s1")
        XCTAssertEqual(timeline.breaks.map(\.duration), [moment("18:00:00").timeIntervalSince(moment("10:01:40"))])
        XCTAssertLessThan(timeline.length, 220)
        let marks = ["10:00:00", "10:01:40", "14:00:00", "18:00:00", "18:01:40"].map { timeline.position(of: moment($0)) }
        XCTAssertEqual(marks, marks.sorted())
        XCTAssertGreaterThan(marks[1], 0.45)
        XCTAssertGreaterThan(marks[3], marks[1])
        XCTAssertEqual(marks[4], 1, accuracy: 1e-9)
    }

    func testToolThatWaitsOvernightDoesNotFlattenTheRest() {
        let ledger = Log.ledger([
            Log.prompt(at: time("10:00:00")), Log.reply("a", at: time("10:01:40"), output: 1, tools: ["AskUserQuestion"]),
            Log.result(of: "a-AskUserQuestion", at: time("18:00:00")), Log.reply("b", at: time("18:01:40"), output: 1)
        ])
        let timeline = ledger.timeline(session: "s1")
        XCTAssertEqual(timeline.breaks.count, 1)
        XCTAssertLessThan(timeline.length, 220)
    }

    func testDateAtAPositionUndoesPosition() {
        let ledger = Log.ledger([
            Log.prompt(at: time("10:00:00")), Log.reply("a", at: time("10:01:40"), output: 1),
            Log.prompt(at: time("18:00:00")), Log.reply("b", at: time("18:01:40"), output: 1)
        ])
        let timeline = ledger.timeline(session: "s1")
        for clock in ["10:00:00", "10:00:50", "10:01:40", "14:00:00", "18:00:30", "18:01:40"] {
            let there = timeline.date(at: timeline.position(of: moment(clock)))
            XCTAssertEqual(there?.timeIntervalSince(moment(clock)) ?? .infinity, 0, accuracy: 0.01, clock)
        }
        XCTAssertNil(Ledger().timeline(session: "none").date(at: 0.5))
    }

    func testSteppingMovesThroughEventsInOrderAndStopsAtTheEnds() {
        let timeline = session.timeline(session: "s1")
        XCTAssertEqual(timeline.step(from: nil, by: 1), "a")
        XCTAssertEqual(timeline.step(from: "a", by: 1), "a-Bash")
        XCTAssertEqual(timeline.step(from: "a", by: -1), "a")
        XCTAssertEqual(timeline.step(from: "c", by: 1), "c")
        XCTAssertNil(Ledger().timeline(session: "none").step(from: nil, by: 1))
    }

    func testChangingLanePicksTheClosestEventInTime() {
        let timeline = session.timeline(session: "s1")
        XCTAssertEqual(timeline.changeLane(from: "c", by: 1), "a-Bash")
        XCTAssertEqual(timeline.changeLane(from: "a", by: -1), "a")
        XCTAssertEqual(timeline.changeLane(from: "a-Bash", by: 1), "b-mcp__github__x")
    }

    func testClickFindsAnEventOnlyWhenCloseEnough() {
        let timeline = session.timeline(session: "s1")
        XCTAssertEqual(timeline.event(lane: 1, at: 20.0 / 59, tolerance: 0)?.id, "a-Bash")
        XCTAssertEqual(timeline.event(lane: 1, at: 39.0 / 59, tolerance: 2.0 / 59)?.id, "a-Bash")
        XCTAssertNil(timeline.event(lane: 1, at: 50.0 / 59, tolerance: 2.0 / 59))
        XCTAssertNil(timeline.event(lane: 9, at: 0, tolerance: 1))
    }

    func testPrecomputedSpansMatchTheirEvents() {
        let timeline = session.timeline(session: "s1")
        XCTAssertEqual(timeline.spans.map(\.count), timeline.lanes.map(\.events.count))
        for (lane, spans) in zip(timeline.lanes, timeline.spans) {
            for (event, span) in zip(lane.events, spans) {
                XCTAssertEqual(span, timeline.position(of: event.start)...timeline.position(of: event.end), event.id)
            }
        }
    }

    func testEmptyTimelineIsSafe() {
        let timeline = Ledger().timeline(session: "none")
        XCTAssertTrue(timeline.events.isEmpty)
        XCTAssertEqual(timeline.position(of: Date()), 0)
    }

    func testSessionStatementCountsUsesAndTime() throws {
        let statement = session.statement(session: "s1")
        XCTAssertEqual(statement.totalCents, 500)
        let commands = try XCTUnwrap(statement.lines.first { $0.label == "Commands and edits" })
        XCTAssertEqual(commands.cents, 200)
        XCTAssertEqual(commands.uses, 1)
        XCTAssertEqual(commands.elapsed, 8 + 30, accuracy: 1e-9)
        XCTAssertEqual(statement.top(2).reduce(0) { $0 + $1.uses }, statement.lines.reduce(0) { $0 + $1.uses })
        XCTAssertEqual(statement.top(2).reduce(0) { $0 + $1.elapsed }, statement.lines.reduce(0) { $0 + $1.elapsed }, accuracy: 1e-9)
    }

    func testSessionStatementEqualsTheSessionTotalWheneverAnyCheckApplies() {
        for recorded in [19.9, 20, 20.1, 26] {
            let ledger = Log.ledger([Log.reply("a", output: 1_000_000), Log.recorded(recorded, start: 1)])
            XCTAssertEqual(ledger.statement(session: "s1").totalCents, Int((ledger.cost(session: "s1").total * 100).rounded()), "recorded \(recorded)")
        }
    }

    func testSessionListUsesTheLatestTitleThenTheFolderName() {
        var ledger = session
        ledger.read(line: Data(Log.reply("z", session: "s2", at: "2027-01-05T09:00:00.000Z", output: 50_000, folder: "/Users/x/billing-app").utf8), fallbackSession: "f")
        ledger.read(line: Data(Log.reply("old", session: "s0", at: "2026-12-01T09:00:00.000Z", output: 50_000).utf8), fallbackSession: "f")
        let list = ledger.sessions(from: date("2027-01-01T00:00:00Z"))
        XCTAssertEqual(list.map(\.title), ["billing-app", "Fix the login test"])
        XCTAssertEqual(list.map(\.cents), [100, 500])
        XCTAssertEqual(list.last?.start, moment("10:00:00"))
        XCTAssertEqual(list.last?.end, moment("10:00:59"))
        XCTAssertEqual(ledger.sessions(from: .distantPast).last?.title, "Untitled session")
    }

    func testFiveThousandEventsBuildQuickly() {
        var ledger = Ledger()
        let start = moment("00:00:00").timeIntervalSince1970
        let stamp = { (s: Int) in Date(timeIntervalSince1970: start + Double(s)).ISO8601Format(.iso8601(timeZone: .gmt, includingFractionalSeconds: true)) + "Z" }
        for i in 0..<2_500 {
            ledger.read(line: Data(Log.reply("m\(i)", at: stamp(i * 10), output: 10, tools: ["Bash"]).utf8), fallbackSession: "f")
            ledger.read(line: Data(Log.result(of: "m\(i)-Bash", at: stamp(i * 10 + 6)).utf8), fallbackSession: "f")
        }
        let began = Date()
        XCTAssertEqual(ledger.timeline(session: "s1").events.count, 5_000)
        XCTAssertLessThan(Date().timeIntervalSince(began), 0.25)
    }
}
