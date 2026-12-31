// promptlens-eval: checks calculated costs against the totals Claude Code records. Prints numbers only.
import Foundation
import PromptLensBenchmark
import PromptLensCore

if CommandLine.arguments.dropFirst().first == "tuning" {
    let tuning = Benchmark(.tuning)
    for row in tuning.rows { print(row.scenario.isWaste ? "waste    " : "near miss", "\(row.flagged)/\(row.cases) flagged", row.scenario.kind.rawValue, row.scenario.name) }
    for (kind, score) in tuning.scores.sorted(by: { $0.key.rawValue < $1.key.rawValue }) { print(kind.rawValue, "precision", score.precision, "recall", score.recall) }
    exit(0)
}

let root = CommandLine.arguments.dropFirst().first.map { URL(fileURLWithPath: $0) }
    ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
let started = Date()
let reader = LogReader(root: root)
let ledger: Ledger
do { ledger = try await reader.refresh() } catch {
    print("Could not read \(root.path): \(error.localizedDescription)")
    exit(1)
}
let firstRead = Date().timeIntervalSince(started)
let again = Date()
try await reader.refresh()
let secondRead = Date().timeIntervalSince(again)

let costs = ledger.sessionIDs().map { ledger.cost(session: $0) }
let checked = costs.filter { $0.check != .notChecked && ($0.recorded ?? 0) > 0 }
let within = { (limit: Double) in checked.filter { abs($0.calculatedAtRecord / $0.recorded! - 1) <= limit }.count }
let recorded = checked.reduce(0) { $0 + $1.recorded! }, calculated = checked.reduce(0) { $0 + $1.calculatedAtRecord }
let unpriced = Dictionary(grouping: ledger.calls.values.filter { $0.cost == nil }, by: \.model).mapValues(\.count)

print("Replies: \(ledger.calls.count) in \(costs.count) sessions. Unreadable lines: \(ledger.unreadableLines). Missing prices: \(unpriced)")
print("Sessions checked: \(checked.count). Within 1%: \(within(0.01)). Within 5%: \(within(0.05)). Calculated above recorded: \(checked.filter { $0.check == .disagrees }.count)")
print(String(format: "Recorded $%.2f, itemized $%.2f (%.1f%%)", recorded, calculated, recorded > 0 ? calculated / recorded * 100 : 0))
print(String(format: "First read %.2f s, refresh %.0f ms", firstRead, secondRead * 1000))
