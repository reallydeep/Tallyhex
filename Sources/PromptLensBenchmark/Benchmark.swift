// Benchmark.swift: made-up sessions with known answers, used to score the detectors.
// Tuning cases may be used to improve a rule. Held-out cases use different situations and are only for the final score.
import Foundation
import PromptLensCore

public struct Scenario: Sendable {
    public enum Split: String, Sendable { case tuning, heldOut }
    public let name: String
    public let kind: Finding.Kind
    public let split: Split
    /// Whether this situation really is waste. Everything else is a near miss.
    public let isWaste: Bool
    let build: @Sendable (inout Session) -> Void
}

/// Writes a session as log lines, so the benchmark also covers parsing.
struct Session {
    var random: Generator
    var clock = Date(timeIntervalSince1970: 1_799_020_800)
    var lines: [String] = []
    /// Log records that belong to the waste.
    var waste: Set<String> = []
    var count = 0
    var prompt = 30_000
    /// Whether caches last an hour or five minutes.
    var longCache = true
    var agent: String?
    var model = "claude-opus-5-6"

    init(seed: UInt64) { random = Generator(state: seed) }

    mutating func pick<T>(_ options: [T]) -> T { options.randomElement(using: &random)! }
    mutating func number(_ range: ClosedRange<Int>) -> Int { .random(in: range, using: &random) }
    mutating func wait(_ seconds: ClosedRange<Int>) { clock += Double(number(seconds)) }

    /// One reply. `reload` writes the whole prompt to the cache again, apart from the first `kept` tokens.
    @discardableResult
    mutating func reply(_ tool: String? = nil, _ input: [String: Any] = [:], reload: Bool = false, kept: Int = 0) -> String {
        count += 1
        wait(2...20)
        let id = "m\(count)", new = number(200...3000)
        let content: [[String: Any]] = [tool.map { ["type": "tool_use", "id": "t\(count)", "name": $0, "input": input] } ?? ["type": "text"]]
        let written = reload ? prompt - kept + new : new, read = reload ? kept : prompt
        prompt += new
        var row: [String: Any] = ["type": "assistant", "timestamp": stamp, "sessionId": "s", "isSidechain": agent != nil, "message": [
            "id": id, "role": "assistant", "model": model,
            "content": content,
            "usage": ["input_tokens": number(2...60), "output_tokens": number(80...1500), "cache_read_input_tokens": read, "cache_creation_input_tokens": written,
                      "cache_creation": ["ephemeral_1h_input_tokens": longCache ? written : 0, "ephemeral_5m_input_tokens": longCache ? 0 : written]] as [String: Any]
        ] as [String: Any]]
        row["agentId"] = agent
        row["attributionAgent"] = agent
        write(row)
        return id
    }

    /// One tool call with its result. Returns the tool use ID.
    @discardableResult
    mutating func use(_ tool: String, _ input: [String: Any], fails error: String? = nil, returns content: Any = "ok") -> String {
        reply(tool, input)
        let id = "t\(count)"
        wait(1...40)
        var row: [String: Any] = ["type": "user", "timestamp": stamp, "sessionId": "s", "message": ["role": "user", "content": [
            ["type": "tool_result", "tool_use_id": id, "is_error": error != nil, "content": error ?? content] as [String: Any]]] as [String: Any]]
        row["agentId"] = agent
        write(row)
        return id
    }

    mutating func say() { write(["type": "user", "timestamp": stamp, "sessionId": "s", "message": ["role": "user", "content": "words"]]) }
    mutating func compact() { wait(5...30); write(["type": "system", "subtype": "compact_boundary", "timestamp": stamp, "sessionId": "s"]); prompt = 25_000 }
    mutating func shell(_ command: String, fails error: String? = nil) -> String { use("Bash", ["command": command], fails: error) }

    /// Ordinary work that changes nothing: new files read, searches, a look around.
    mutating func lookAround(_ times: ClosedRange<Int> = 0...3) {
        for _ in 0..<number(times) {
            switch number(0...3) {
            case 0: use("Read", ["file_path": "/p/other\(count).swift"], returns: "text \(count)")
            case 1: use("Grep", ["pattern": "name\(count)"], returns: "\(count) matches")
            case 2: _ = shell("ls src | head -\(count)")
            default: reply()
            }
        }
    }

    private var stamp: String { clock.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true)) + "Z" }
    private mutating func write(_ row: [String: Any]) {
        lines.append(String(decoding: try! JSONSerialization.data(withJSONObject: row, options: .sortedKeys), as: UTF8.self))
    }
}

/// SplitMix64. The same seed always gives the same benchmark.
struct Generator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

// MARK: - Scoring

public struct Score: Equatable, Sendable {
    public var found = 0, falseAlarms = 0, missed = 0
    /// Of everything flagged, how much really was waste.
    public var precision: Double { found + falseAlarms == 0 ? 0 : Double(found) / Double(found + falseAlarms) }
    /// Of all the waste, how much was flagged.
    public var recall: Double { found + missed == 0 ? 0 : Double(found) / Double(found + missed) }
}

public struct Benchmark: Sendable {
    public struct Row: Sendable { public let scenario: Scenario; public var cases = 0, flagged = 0 }
    public private(set) var scores: [Finding.Kind: Score] = [:]
    public private(set) var rows: [Row] = []
    public var cases: Int { rows.reduce(0) { $0 + $1.cases } }

    public init(_ split: Scenario.Split, casesPerScenario: Int = 8) {
        for (index, scenario) in Scenario.all.enumerated() where scenario.split == split {
            var row = Row(scenario: scenario)
            for number in 0..<casesPerScenario {
                var session = Session(seed: UInt64(index * 1000 + number))
                session.say()
                session.lookAround(1...5)
                scenario.build(&session)
                session.lookAround(1...4)

                var ledger = Ledger()
                for line in session.lines { ledger.read(line: Data(line.utf8), fallbackSession: "s") }
                let findings = ledger.findings(session: "s")
                let correct = findings.filter { scenario.isWaste && $0.kind == scenario.kind && !session.waste.isDisjoint(with: $0.evidence) }

                row.cases += 1
                if findings.contains(where: { $0.kind == scenario.kind }) { row.flagged += 1 }
                if !correct.isEmpty { scores[scenario.kind, default: Score()].found += 1 }
                if scenario.isWaste && correct.isEmpty { scores[scenario.kind, default: Score()].missed += 1 }
                for finding in findings where !correct.contains(finding) { scores[finding.kind, default: Score()].falseAlarms += 1 }
            }
            rows.append(row)
        }
    }
}
