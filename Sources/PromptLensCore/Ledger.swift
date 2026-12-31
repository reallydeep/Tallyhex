// Ledger.swift: one record per model reply, checked against Claude Code's own totals.
import Foundation

public struct ApiCall: Equatable, Sendable {
    public let id: String
    public let sessionID: String
    public let model: String
    public let timestamp: Date
    public let tokens: TokenCounts
    public let isSubagent: Bool
    public let cost: Double?
    /// By use ID. Inputs are never kept.
    public var tools: [String: ToolUse] = [:]
    public var agent: String? = nil
    /// When the model started on this reply: the prompt, tool result or reply just before it.
    public var start: Date? = nil
    public var end: Date? = nil
    /// The main conversation or one subagent. Each has its own memory and cache.
    public var thread = ""
}

public struct ToolUse: Equatable, Sendable {
    public let name: String
    public let start: Date
    /// Tells two calls apart without keeping what they asked for. Hashes are random per launch and never saved.
    public var input = 0
    /// The file it names, as a hash. 0 when there is none.
    public var file = 0
    /// Might have changed a file, as far as the call shows.
    public var mayChangeFiles = false
    /// Waits for something outside, so failing again is expected.
    public var waits = false
    public init(name: String, start: Date) { self.name = name; self.start = start }
}

public struct ToolResult: Equatable, Sendable {
    public let end: Date
    public let failed: Bool
    /// Tells two results apart. Errors that differ only in numbers or IDs count as the same.
    public var content = 0
}

public enum CostCheck: Equatable, Sendable {
    /// Claude Code recorded no total for this session.
    case notChecked
    /// Our total explains the recorded one to within 1%.
    case matches
    /// Claude Code recorded more than its log itemizes, by this many dollars.
    case notItemized(Double)
    /// We calculated more than was recorded, so one of the two is wrong.
    case disagrees
}

public struct SessionCost: Equatable, Sendable {
    public let total: Double
    public let recorded: Double?
    public let calculatedAtRecord: Double
    public let check: CostCheck
}

public struct Ledger: Sendable {
    public private(set) var calls: [String: ApiCall] = [:]
    /// Lines that look like usage but could not be read. Shown to the user, so a log format change is noticed.
    public private(set) var unreadableLines = 0
    /// By tool use ID.
    public private(set) var results: [String: ToolResult] = [:]

    /// Claude Code's running total restarts each time a session is resumed, so totals are kept per run.
    private var recordedRuns: [String: [Int: Double]] = [:]
    private var lastMainReply: [String: Date] = [:]
    private var recordedThrough: [String: Date] = [:]
    /// The latest moment seen for a session's main thread, or for one of its subagents.
    private var clock: [String: Date] = [:]
    private var titles: [String: String] = [:]
    /// When the user wrote something, and when the conversation was compacted, per thread.
    private(set) var prompts: [String: [Date]] = [:]
    private(set) var compactions: [String: [Date]] = [:]
    private var folders: [String: String] = [:]

    public init() {}

    // MARK: Reading

    public mutating func read(line: Data, fallbackSession: String) {
        guard let row = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else {
            unreadableLines += 1
            return
        }
        let session = row["sessionId"] as? String ?? row["session_id"] as? String ?? fallbackSession

        if row["type"] as? String == "cost-state" {
            guard let run = row["startTime"] as? Int, let total = row["totalCostUSD"] as? Double else {
                unreadableLines += 1
                return
            }
            recordedRuns[session, default: [:]][run] = total
            recordedThrough[session] = lastMainReply[session]
            return
        }

        if row["type"] as? String == "ai-title" {
            titles[session] = row["aiTitle"] as? String
            return
        }
        let thread = session + "/" + (row["agentId"] as? String ?? "")
        if row["type"] as? String == "user" {
            readTimes(of: row, thread: thread)
            return
        }
        if row["subtype"] as? String == "compact_boundary" {
            if let time = (row["timestamp"] as? String).flatMap(Self.date) { compactions[thread, default: []].append(time) }
            return
        }

        guard let message = row["message"] as? [String: Any], message["role"] as? String == "assistant",
              let usage = message["usage"] as? [String: Any], message["model"] as? String != "<synthetic>" else { return }
        guard let id = message["id"] as? String, let model = message["model"] as? String,
              let time = (row["timestamp"] as? String).flatMap(Self.date) else {
            unreadableLines += 1
            return
        }

        let isSubagent = row["isSidechain"] as? Bool ?? false
        if !isSubagent { lastMainReply[session] = max(time, lastMainReply[session] ?? .distantPast) }

        let written = usage["cache_creation_input_tokens"] as? Int ?? 0
        let writtenFor1h = (usage["cache_creation"] as? [String: Any])?["ephemeral_1h_input_tokens"] as? Int ?? 0
        let tokens = TokenCounts(input: usage["input_tokens"] as? Int ?? 0, output: usage["output_tokens"] as? Int ?? 0,
                                 cacheRead: usage["cache_read_input_tokens"] as? Int ?? 0,
                                 cacheWrite5m: written - writtenFor1h, cacheWrite1h: writtenFor1h)
        // One reply can span several rows that share an ID and repeat the same usage. Each row may add a tool.
        var tools = calls[id]?.tools ?? [:]
        for block in message["content"] as? [[String: Any]] ?? [] where block["type"] as? String == "tool_use" {
            if let use = block["id"] as? String, let name = block["name"] as? String { tools[use] = ToolUse(name: name, start: time, arguments: block["input"] as? [String: Any] ?? [:]) }
        }
        if !isSubagent, folders[session] == nil, let folder = row["cwd"] as? String {
            folders[session] = URL(fileURLWithPath: folder).lastPathComponent
        }
        let start = calls[id].map(\.start) ?? clock[thread].map { min($0, time) }
        clock[thread] = max(time, clock[thread] ?? .distantPast)
        calls[id] = ApiCall(id: id, sessionID: session, model: model, timestamp: calls[id]?.timestamp ?? time, tokens: tokens,
                            isSubagent: isSubagent,
                            cost: Pricing.cost(model: model, tokens: tokens, fast: usage["speed"] as? String == "fast",
                                               usOnly: usage["inference_geo"] as? String == "us"),
                            tools: tools, agent: row["attributionAgent"] as? String,
                            start: start, end: max(time, calls[id]?.end ?? .distantPast), thread: thread)
    }

    /// Prompts and tool results are read only for when they arrived, whether a tool failed, and whether two results are the same. Their text is not kept.
    private mutating func readTimes(of row: [String: Any], thread: String) {
        guard let time = (row["timestamp"] as? String).flatMap(Self.date) else { return }
        clock[thread] = max(time, clock[thread] ?? .distantPast)
        let content = (row["message"] as? [String: Any])?["content"], blocks = content as? [[String: Any]] ?? []
        if row["isMeta"] as? Bool != true, content is String || blocks.contains(where: { $0["type"] as? String == "text" }) {
            prompts[thread, default: []].append(time)
        }
        for block in blocks where block["type"] as? String == "tool_result" {
            guard let use = block["tool_use_id"] as? String else { continue }
            let failed = block["is_error"] as? Bool ?? false
            results[use] = ToolResult(end: time, failed: failed, content: Fingerprint.of(block["content"] ?? "", ignoringNumbers: failed))
        }
    }

    private static func date(_ text: String) -> Date? {
        (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text)) ?? (try? Date.ISO8601FormatStyle().parse(text))
    }

    // MARK: Asking

    /// Calls from `from` up to, but not including, `to`.
    public func calls(from: Date, to: Date) -> [ApiCall] {
        calls.values.filter { $0.timestamp >= from && $0.timestamp < to }.sorted { $0.timestamp < $1.timestamp }
    }

    public func title(session: String) -> String { titles[session] ?? folders[session] ?? "Untitled session" }

    public func sessionIDs() -> Set<String> { Set(calls.values.map(\.sessionID)) }

    public func latestSessionID() -> String? { lastMainReply.max { $0.value < $1.value }?.key }

    public func cost(session: String) -> SessionCost {
        let all = calls.values.filter { $0.sessionID == session }
        let sum = { (calls: [ApiCall]) in calls.reduce(0) { $0 + ($1.cost ?? 0) } }
        guard let runs = recordedRuns[session], let through = recordedThrough[session] else {
            return SessionCost(total: sum(all), recorded: nil, calculatedAtRecord: 0, check: .notChecked)
        }
        let covered = all.filter { $0.timestamp <= through }
        let recorded = runs.values.reduce(0, +), calculated = sum(covered), gap = recorded - calculated

        let check: CostCheck
        if covered.contains(where: { $0.cost == nil }) { check = .notChecked }
        else if abs(gap) <= recorded * 0.01 { check = .matches }
        else { check = gap > 0 ? .notItemized(gap) : .disagrees }

        return SessionCost(total: max(recorded, calculated) + sum(all.filter { $0.timestamp > through }),
                           recorded: recorded, calculatedAtRecord: calculated, check: check)
    }

    /// Size of the latest main prompt. Subagents have their own context, so they do not count.
    public func context(session: String) -> (used: Int, window: Int?)? {
        guard let last = calls.values.filter({ $0.sessionID == session && !$0.isSubagent }).max(by: { $0.timestamp < $1.timestamp })
        else { return nil }
        return (last.tokens.prompt, Pricing.contextWindow(model: last.model))
    }
}
