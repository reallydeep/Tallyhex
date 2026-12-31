import XCTest
@testable import PromptLensCore

final class PricingTests: XCTestCase {
    private let million = 1_000_000

    func testEachTokenKindUsesItsOwnRate() throws {
        let tokens = TokenCounts(input: million, output: million, cacheRead: million, cacheWrite5m: million, cacheWrite1h: million)
        XCTAssertEqual(try XCTUnwrap(Pricing.cost(model: "claude-opus-5-6", tokens: tokens)), 4 + 20 + 0.20 + 5 + 8, accuracy: 1e-9)
    }

    func testDatedModelNameUsesTheSamePrice() throws {
        XCTAssertEqual(try XCTUnwrap(Pricing.cost(model: "claude-haiku-4-5-20251001", tokens: .init(output: million))), 5, accuracy: 1e-9)
    }

    func testUnknownModelHasNoPrice() {
        XCTAssertNil(Pricing.cost(model: "claude-future-9", tokens: .init(input: 10)))
    }

    func testHaiku55CostsMoreAbove100kPromptTokensCountingCache() throws {
        let atLimit = try XCTUnwrap(Pricing.cost(model: "claude-haiku-5-5", tokens: .init(input: 40_000, cacheRead: 60_000)))
        XCTAssertEqual(atLimit, 0.04 * 0.10 + 0.06 * 0.01, accuracy: 1e-9)
        let above = try XCTUnwrap(Pricing.cost(model: "claude-haiku-5-5", tokens: .init(input: 40_001, cacheRead: 60_000)))
        XCTAssertEqual(above, 0.040001 * 0.50 + 0.06 * 0.05, accuracy: 1e-9)
    }

    func testFastModeDoublesOpus56AndIsUnknownWhereNotOffered() throws {
        XCTAssertEqual(try XCTUnwrap(Pricing.cost(model: "claude-opus-5-6", tokens: .init(output: million), fast: true)), 40, accuracy: 1e-9)
        XCTAssertNil(Pricing.cost(model: "claude-haiku-4-5", tokens: .init(output: million), fast: true))
    }

    func testUSOnlyProcessingAddsTenPercent() throws {
        XCTAssertEqual(try XCTUnwrap(Pricing.cost(model: "claude-opus-5-6", tokens: .init(output: million), usOnly: true)), 22, accuracy: 1e-9)
    }

    func testPlanUsersSeeAPIValueNotSpending() {
        XCTAssertEqual(BillingMode.plan.headline(11.361), "Worth $11.36 at API prices")
        XCTAssertEqual(BillingMode.api.headline(11.361), "Spent $11.36")
    }
}
