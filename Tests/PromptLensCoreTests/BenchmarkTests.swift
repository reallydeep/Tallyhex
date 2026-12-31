import XCTest
import PromptLensBenchmark
import PromptLensCore

final class BenchmarkTests: XCTestCase {
    func testEveryShippedDetectorIsPreciseEnoughOnHeldOutCases() {
        let heldOut = Benchmark(.heldOut)
        for kind in Finding.Kind.allCases { XCTAssertGreaterThanOrEqual(heldOut.scores[kind]?.precision ?? 0, 0.9, kind.rawValue) }
    }

    func testTheSetIsLargeEnoughAndNeverSharesASituation() {
        XCTAssertGreaterThanOrEqual(Benchmark(.tuning).cases + Benchmark(.heldOut).cases, 200)
        XCTAssertEqual(Set(Scenario.all.map(\.name)).count, Scenario.all.count)
        for kind in Finding.Kind.allCases { XCTAssertTrue(Scenario.all.contains { $0.kind == kind && $0.split == .heldOut && !$0.isWaste }) }
    }

    func testThePublishedReportMatchesTheCode() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../docs/DETECTORS.md")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), DetectorReport.markdown(), "Run: swift run promptlens-eval detectors --write")
    }
}
