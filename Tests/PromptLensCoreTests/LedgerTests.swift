import XCTest
@testable import PromptLensCore

final class LedgerTests: XCTestCase {
    func testReplyLoggedOnThreeRowsCountsOnce() {
        let row = Log.reply("m1", input: 100, output: 1_000_000)
        let ledger = Log.ledger([row, row, row])
        XCTAssertEqual(ledger.calls.count, 1)
        XCTAssertEqual(ledger.calls["m1"]?.tokens, TokenCounts(input: 100, output: 1_000_000))
        XCTAssertEqual(ledger.cost(session: "s1").total, 20.0004, accuracy: 1e-9)
    }

    func testUnknownModelIsKeptWithoutAPrice() {
        let ledger = Log.ledger([Log.reply("m1", model: "claude-future-9", output: 500)])
        XCTAssertEqual(ledger.calls["m1"]?.tokens.output, 500)
        XCTAssertNotNil(ledger.calls["m1"])
        XCTAssertNil(ledger.calls["m1"]?.cost)
    }

    func testLocalPlaceholderRepliesAreIgnored() {
        let ledger = Log.ledger([Log.reply("m1", model: "<synthetic>"), Log.reply("m2", output: 1)])
        XCTAssertEqual(Set(ledger.calls.keys), ["m2"])
    }

    func testSessionComesFromEitherFieldThenTheFileName() {
        let ledger = Log.ledger([Log.reply("a", session: "new"), Log.reply("b", session: nil, legacySession: "old"), Log.reply("c", session: nil)])
        XCTAssertEqual(ledger.sessionIDs(), ["new", "old", "file"])
    }

    func testBrokenUsageLineIsCountedAndSkipped() {
        let ledger = Log.ledger([#"{"type":"assistant","message":{"usage":"#, Log.reply("m1", output: 1)])
        XCTAssertEqual(ledger.unreadableLines, 1)
        XCTAssertEqual(ledger.calls.count, 1)
    }

    func testDayFilterIncludesStartAndExcludesEnd() {
        let ledger = Log.ledger([Log.reply("before", at: "2027-01-03T23:59:59.999Z"), Log.reply("start", at: "2027-01-04T00:00:00.000Z"),
                                 Log.reply("end", at: "2027-01-05T00:00:00.000Z")])
        let day = ledger.calls(from: date("2027-01-04T00:00:00Z"), to: date("2027-01-05T00:00:00Z"))
        XCTAssertEqual(day.map(\.id), ["start"])
    }

    func testContextIsTheLastMainPromptIncludingCache() throws {
        let ledger = Log.ledger([Log.reply("m1", at: "2027-01-04T10:00:00.000Z", input: 900_000),
                                 Log.reply("m2", at: "2027-01-04T10:01:00.000Z", input: 1_000, output: 777, cacheRead: 200_000, write1h: 9_000),
                                 Log.reply("sub", at: "2027-01-04T10:02:00.000Z", input: 5, sidechain: true)])
        let context = try XCTUnwrap(ledger.context(session: "s1"))
        XCTAssertEqual(context.used, 210_000)
        XCTAssertEqual(context.window, 1_000_000)
    }

    // One million Opus 5.6 output tokens cost $20.
    func testMatchingRecordedTotal() {
        let cost = Log.ledger([Log.reply("m1", output: 1_000_000), Log.recorded(20.1, start: 1)]).cost(session: "s1")
        XCTAssertEqual(cost.check, .matches)
        XCTAssertEqual(cost.total, 20.1, accuracy: 1e-9)
    }

    func testRecordedTotalsAddUpAcrossRestartsAndRepeatedSnapshots() throws {
        let cost = Log.ledger([Log.reply("m1", at: "2027-01-04T10:00:00.000Z", output: 1_000_000), Log.recorded(12, start: 1), Log.recorded(20, start: 1),
                               Log.reply("m2", at: "2027-01-05T10:00:00.000Z", output: 500_000), Log.recorded(10, start: 2)]).cost(session: "s1")
        XCTAssertEqual(try XCTUnwrap(cost.recorded), 30, accuracy: 1e-9)
        XCTAssertEqual(cost.check, .matches)
    }

    func testCallsMissingFromTheLogAreReportedNotHidden() {
        let cost = Log.ledger([Log.reply("m1", output: 1_000_000), Log.recorded(25, start: 1)]).cost(session: "s1")
        guard case .notItemized(let gap) = cost.check else { return XCTFail("got \(cost.check)") }
        XCTAssertEqual(gap, 5, accuracy: 1e-9)
        XCTAssertEqual(cost.total, 25, accuracy: 1e-9)
    }

    func testRepliesAfterTheLastSnapshotAreAddedToTheTotal() {
        let cost = Log.ledger([Log.reply("m1", at: "2027-01-04T10:00:00.000Z", output: 1_000_000), Log.recorded(20, start: 1),
                               Log.reply("m2", at: "2027-01-04T10:05:00.000Z", output: 500_000)]).cost(session: "s1")
        XCTAssertEqual(cost.check, .matches)
        XCTAssertEqual(cost.total, 30, accuracy: 1e-9)
    }

    func testCalculatingMoreThanRecordedIsADisagreement() {
        let cost = Log.ledger([Log.reply("m1", output: 1_000_000), Log.recorded(10, start: 1)]).cost(session: "s1")
        XCTAssertEqual(cost.check, .disagrees)
        XCTAssertEqual(cost.total, 20, accuracy: 1e-9)
    }

    func testNoRecordedTotalMeansNotChecked() {
        XCTAssertEqual(Log.ledger([Log.reply("m1", output: 1_000_000)]).cost(session: "s1").check, .notChecked)
    }

    func testUnpricedReplyCannotBeCalledAMatch() {
        let cost = Log.ledger([Log.reply("m1", output: 1_000_000), Log.reply("m2", model: "claude-future-9", output: 9), Log.recorded(20, start: 1)]).cost(session: "s1")
        XCTAssertEqual(cost.check, .notChecked)
    }
}
