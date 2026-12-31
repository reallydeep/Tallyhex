// Statement.swift: splits a total into causes that add up to the cent.
import Foundation

public enum Cause: Hashable, Sendable {
    case commandsAndEdits, readingAndSearch, mcp(String), subagent(String), otherTools, conversation
    /// Recorded in Claude Code's total, but missing from its log.
    case notItemized

    public init(tool: String) {
        if tool.hasPrefix("mcp__") {
            self = .mcp(tool.dropFirst(5).components(separatedBy: "__")[0])
            return
        }
        switch tool {
        case "Bash", "Edit", "MultiEdit", "Write", "NotebookEdit":                         self = .commandsAndEdits
        case "Read", "Grep", "Glob", "LS", "LSP", "WebSearch", "WebFetch", "ToolSearch":   self = .readingAndSearch
        default:                                                                           self = .otherTools
        }
    }

    public var label: String {
        switch self {
        case .commandsAndEdits:   return "Commands and edits"
        case .readingAndSearch:   return "Reading and search"
        case .subagent(let name): return name.isEmpty ? "Subagent" : "Subagent: \(name)"
        case .otherTools:         return "Other tools"
        case .conversation:       return "Conversation"
        case .notItemized:        return "Not itemized by Claude Code"
        case .mcp(let server):
            if server == "github" { return "GitHub (MCP)" }
            let name = server.replacingOccurrences(of: "claude_ai_", with: "").replacingOccurrences(of: #"[_-]+"#, with: " ", options: .regularExpression)
            return name.prefix(1).uppercased() + name.dropFirst() + " (MCP)"
        }
    }
}

public struct Statement: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        public let label: String
        public let cents: Int
    }
    /// Largest first.
    public let lines: [Line]
    public let totalCents: Int

    /// A reply's cost goes to the tools it asked for, split evenly. A reply with no tool counts as conversation.
    /// Replies without a known price are left out.
    public init(calls: [ApiCall], notItemized: Double = 0) {
        var dollars: [Cause: Double] = [:]
        for call in calls {
            guard let cost = call.cost else { continue }
            if call.isSubagent {
                dollars[.subagent(call.agent ?? ""), default: 0] += cost
            } else if call.tools.isEmpty {
                dollars[.conversation, default: 0] += cost
            } else {
                for tool in call.tools.values { dollars[Cause(tool: tool), default: 0] += cost / Double(call.tools.count) }
            }
        }
        if notItemized > 0 { dollars[.notItemized] = notItemized }

        // Round every line down, then give the leftover cents to the lines that lost the most.
        let exact = dollars.map { (label: $0.key.label, cents: $0.value * 100) }
        totalCents = Int(exact.reduce(0) { $0 + $1.cents }.rounded())
        var rounded = exact.map { (label: $0.label, cents: Int($0.cents), lost: $0.cents.truncatingRemainder(dividingBy: 1)) }
            .sorted { ($0.lost, $1.label) > ($1.lost, $0.label) }
        let leftover = totalCents - rounded.reduce(0) { $0 + $1.cents }
        for index in rounded.indices.prefix(max(0, leftover)) { rounded[index].cents += 1 }

        lines = rounded.filter { $0.cents > 0 }.map { Line(label: $0.label, cents: $0.cents) }
            .sorted { ($0.cents, $1.label) > ($1.cents, $0.label) }
    }

    /// At most `count` lines. The smallest are combined into "Everything else".
    public func top(_ count: Int) -> [Line] {
        guard lines.count > count else { return lines }
        let kept = lines.prefix(count - 1)
        return kept + [Line(label: "Everything else", cents: totalCents - kept.reduce(0) { $0 + $1.cents })]
    }
}

extension Ledger {
    /// Includes amounts Claude Code did not itemize, but only for sessions that happened entirely in this period.
    public func statement(from: Date, to: Date) -> Statement {
        let period = calls(from: from, to: to)
        let startedEarlier = Set(calls.values.filter { $0.timestamp < from }.map(\.sessionID))
        let endedLater = Set(calls.values.filter { $0.timestamp >= to }.map(\.sessionID))
        let missing = Set(period.map(\.sessionID)).subtracting(startedEarlier).subtracting(endedLater).reduce(0.0) {
            if case .notItemized(let usd) = cost(session: $1).check { return $0 + usd }
            return $0
        }
        return Statement(calls: period, notItemized: missing)
    }

    /// API value for each hour from `from`, up to and including the hour that holds `now`.
    public func hourly(from: Date, now: Date) -> [Double] {
        var bars = [Double](repeating: 0, count: max(0, Int(now.timeIntervalSince(from) / 3600)) + 1)
        for call in calls(from: from, to: from.addingTimeInterval(Double(bars.count) * 3600)) {
            bars[Int(call.timestamp.timeIntervalSince(from) / 3600)] += call.cost ?? 0
        }
        return bars
    }
}

/// What the popover should show.
public enum DisplayState: Equatable, Sendable {
    case loading, failed, empty, ready, stale(since: Date)

    public init(lastSuccess: Date?, lastReadFailed: Bool, hasCalls: Bool) {
        switch (lastSuccess, lastReadFailed) {
        case (let time?, true) where hasCalls: self = .stale(since: time)
        case (_, true):                        self = .failed
        case (nil, false):                     self = .loading
        case (_, false):                       self = hasCalls ? .ready : .empty
        }
    }
}
