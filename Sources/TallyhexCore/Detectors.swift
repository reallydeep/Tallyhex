// Detectors.swift: finds usage that may not have been needed. Each finding points at the log records behind it.
import Foundation

public struct Finding: Equatable, Sendable, Identifiable {
    public enum Kind: String, CaseIterable, Sendable { case retryLoop, repeatedRead, cacheExpiry }
    public let kind: Kind
    /// Tool use or message IDs, oldest first.
    public let evidence: [String]
    /// Estimated API value of the part that may not have been needed. nil when a price is unknown.
    public let value: Double?
    /// How long the conversation was idle. Only for an expired cache.
    public var idle: TimeInterval = 0
    public var id: String { "\(kind.rawValue):\(evidence[0])" }
}

extension Ledger {
    static let fewestFailures = 3
    static let largeReload = 20_000

    /// Oldest first.
    public func findings(session: String) -> [Finding] {
        let threads = Dictionary(grouping: calls.values.filter { $0.sessionID == session }, by: \.thread)
        let found = threads.flatMap { thread, calls in
            let calls = calls.sorted { ($0.timestamp, $0.id) < ($1.timestamp, $1.id) }
            let expired = expiredCaches(in: calls, thread: thread)
            // A reload is already counted there, so a repeat in the same reply must not count it again.
            let reloads = Dictionary(expired.map { ($0.finding.evidence[1], $0.finding.value ?? 0) }, uniquingKeysWith: +)
            return repeats(in: calls, thread: thread, reloads: reloads) + expired
        }
        return found.sorted { ($0.start, $0.finding.id) < ($1.start, $1.finding.id) }.map(\.finding)
    }

    private typealias Found = (start: Date, finding: Finding)
    private enum Step { case prompt, compaction, finished(String, ToolUse, ToolResult, share: Double?) }

    /// Retry loops and repeated reads, found by replaying one thread in order.
    private func repeats(in calls: [ApiCall], thread: String, reloads: [String: Double]) -> [Found] {
        var steps: [(time: Date, step: Step)] = (prompts[thread] ?? []).map { ($0, .prompt) } + (compactions[thread] ?? []).map { ($0, .compaction) }
        for call in calls {
            for (id, tool) in call.tools {
                guard let result = results[id] else { continue }
                steps.append((result.end, .finished(id, tool, result, share: call.cost.map { ($0 - (reloads[call.id] ?? 0)) / Double(call.tools.count) })))
            }
        }
        steps.sort { $0.time < $1.time }

        struct Run { let start: Date, content: Int, file: Int; var ids: [String], shares: [Double?] }
        var failing: [Int: Run] = [:], seen: [Int: Run] = [:], found: [Found] = []
        /// The first use is never counted as waste.
        func close(_ run: Run?, as kind: Finding.Kind, atLeast count: Int) {
            guard let run, run.ids.count >= count else { return }
            let repeats = run.shares.dropFirst().compactMap { $0 }
            found.append((run.start, Finding(kind: kind, evidence: run.ids, value: repeats.count == run.ids.count - 1 ? repeats.reduce(0, +) : nil)))
        }
        func closeLoops(except input: Int? = nil) {
            for (key, run) in failing where key != input { close(run, as: .retryLoop, atLeast: Self.fewestFailures) }
            failing = failing.filter { $0.key == input }
        }
        func add(_ id: String, _ tool: ToolUse, _ result: ToolResult, _ share: Double?, to run: inout Run?) {
            if run == nil { run = Run(start: tool.start, content: result.content, file: tool.file, ids: [], shares: []) }
            run!.ids.append(id)
            run!.shares.append(share)
        }

        for (_, step) in steps {
            switch step {
            case .prompt:
                closeLoops()
            case .compaction:
                seen.values.forEach { close($0, as: .repeatedRead, atLeast: 2) }
                seen = [:]
            case .finished(let id, let tool, let result, let share):
                if tool.mayChangeFiles {
                    closeLoops(except: tool.input)
                    for (key, run) in seen where tool.file != 0 && run.file == tool.file {
                        close(run, as: .repeatedRead, atLeast: 2)
                        seen[key] = nil
                    }
                }
                if result.failed, !tool.waits {
                    if failing[tool.input]?.content != result.content {
                        close(failing.removeValue(forKey: tool.input), as: .retryLoop, atLeast: Self.fewestFailures)
                    }
                    add(id, tool, result, share, to: &failing[tool.input])
                } else if !result.failed {
                    failing[tool.input] = nil // trying again worked, so it was not wasted
                    if tool.name == "Read" {
                        if seen[tool.input]?.content != result.content { close(seen.removeValue(forKey: tool.input), as: .repeatedRead, atLeast: 2) }
                        add(id, tool, result, share, to: &seen[tool.input])
                    }
                }
            }
        }
        closeLoops()
        seen.values.forEach { close($0, as: .repeatedRead, atLeast: 2) }
        return found
    }

    /// A large part of the prompt was cached, the cache timed out during a break, and it had to be written again.
    private func expiredCaches(in calls: [ApiCall], thread: String) -> [Found] {
        var lifetime: TimeInterval = 300, found: [Found] = []
        for (last, next) in zip(calls, calls.dropFirst()) {
            if last.tokens.cacheWrite1h > 0 { lifetime = 3600 } else if last.tokens.cacheWrite5m > 0 { lifetime = 300 }
            // Without a prompt or result in between, the reply's own time is the first sign of life.
            let from = last.end ?? last.timestamp, resumed = next.start.flatMap { $0 > from ? $0 : nil } ?? next.timestamp
            let idle = resumed.timeIntervalSince(from)
            let written = next.tokens.cacheWrite5m + next.tokens.cacheWrite1h
            guard idle >= lifetime, next.model == last.model, written >= Self.largeReload, next.tokens.cacheRead < last.tokens.prompt / 2,
                  !(compactions[thread] ?? []).contains(where: { $0 >= from && $0 <= next.timestamp }) else { continue }

            // Only what had been cached before could have been read instead of written.
            let reloaded = min(written, last.tokens.prompt - next.tokens.cacheRead)
            let write = next.tokens.cacheWrite1h > 0 ? TokenCounts(cacheWrite1h: reloaded) : TokenCounts(cacheWrite5m: reloaded)
            let extra = Pricing.cost(model: next.model, tokens: write).flatMap { paid in
                Pricing.cost(model: next.model, tokens: TokenCounts(cacheRead: reloaded)).map { paid - $0 }
            }
            found.append((resumed, Finding(kind: .cacheExpiry, evidence: [last.id, next.id], value: extra, idle: idle)))
        }
        return found
    }
}

// MARK: - Comparing without keeping

enum Fingerprint {
    static func of(_ value: Any, ignoringNumbers: Bool = false) -> Int {
        var hasher = Hasher()
        add(value, to: &hasher, ignoringNumbers)
        return hasher.finalize()
    }

    private static func add(_ value: Any, to hasher: inout Hasher, _ ignoringNumbers: Bool) {
        switch value {
        case let text as String:
            hasher.combine(ignoringNumbers ? text.replacingOccurrences(of: #"\b[0-9a-f]{7,}\b|\d+(\.\d+)?"#, with: "#", options: .regularExpression) : text)
        case let list as [Any]:
            hasher.combine(list.count)
            for item in list { add(item, to: &hasher, ignoringNumbers) }
        case let fields as [String: Any]:
            for key in fields.keys.sorted() {
                hasher.combine(key)
                add(fields[key]!, to: &hasher, ignoringNumbers)
            }
        default:
            hasher.combine(value as? NSNumber)
        }
    }
}

extension ToolUse {
    init(name: String, start: Date, arguments: [String: Any]) {
        self.init(name: name, start: start)
        input = Fingerprint.of([name, arguments.filter { $0.key != "description" }] as [Any])
        if let path = arguments["file_path"] as? String { file = Fingerprint.of(path) }
        let command = arguments["command"] as? String ?? ""
        switch name {
        case "Edit", "MultiEdit", "Write", "NotebookEdit": mayChangeFiles = true
        case "Bash":
            mayChangeFiles = !Shell.onlyLooks(command)
            waits = command.range(of: #"\b(sleep|watch|wait|until)\b"#, options: .regularExpression) != nil
        default: break
        }
    }
}

enum Shell {
    private static let looking: Set<String> = ["cat", "cd", "cut", "diff", "echo", "file", "find", "grep", "head", "jq", "less", "ls", "pwd", "rg",
                                               "sort", "stat", "tail", "tree", "type", "uniq", "wc", "which"]
    private static let gitLooking: Set<String> = ["blame", "diff", "log", "ls-files", "rev-parse", "show", "status"]

    /// True only for commands known to leave files alone. Anything unfamiliar counts as a possible change.
    static func onlyLooks(_ command: String) -> Bool {
        let quiet = command.replacingOccurrences(of: #"[0-9&]?>\s*(&[0-9]|/dev/null)"#, with: "", options: .regularExpression)
        guard !quiet.contains(">"), !quiet.contains("-delete"), !quiet.contains("-exec"), !quiet.contains("$("), !quiet.contains("`") else { return false }
        return quiet.components(separatedBy: CharacterSet(charactersIn: ";|&\n")).allSatisfy { part in
            let words = part.split(separator: " ").map(String.init)
            guard let first = words.first else { return true }
            return looking.contains(first) || (first == "git" && words.count > 1 && gitLooking.contains(words[1]))
        }
    }
}
