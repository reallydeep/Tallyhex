import Foundation
@testable import PromptLensCore

/// Builds synthetic log lines in the shape Claude Code writes. No real session data.
enum Log {
    static func reply(_ id: String, model: String = "claude-opus-5-6", session: String? = "s1", legacySession: String? = nil,
                      at time: String = "2027-01-04T10:00:00.000Z", input: Int = 0, output: Int = 0, cacheRead: Int = 0,
                      write5m: Int = 0, write1h: Int = 0, sidechain: Bool = false, speed: String = "standard",
                      tools: [String] = [], toolInput: [String: Any] = [:], agent: String? = nil, folder: String? = nil) -> String {
        var row: [String: Any] = [
            "type": "assistant", "timestamp": time, "isSidechain": sidechain,
            "message": ["id": id, "role": "assistant", "model": model,
                        // A tool written as "Read#2" gets the use ID "2", so a test can repeat or vary it.
                        "content": tools.map { ["type": "tool_use", "id": "\(id)-\($0)", "name": $0.components(separatedBy: "#")[0], "input": toolInput] as [String: Any] }, "usage": [
                "input_tokens": input, "output_tokens": output, "cache_read_input_tokens": cacheRead,
                "cache_creation_input_tokens": write5m + write1h, "speed": speed,
                "cache_creation": ["ephemeral_5m_input_tokens": write5m, "ephemeral_1h_input_tokens": write1h]
            ] as [String: Any]] as [String: Any]
        ]
        row["sessionId"] = session
        row["session_id"] = legacySession
        row["attributionAgent"] = agent
        row["agentId"] = agent
        row["cwd"] = folder
        return json(row)
    }

    static func prompt(at time: String, session: String = "s1", agent: String? = nil) -> String {
        var row: [String: Any] = ["type": "user", "timestamp": time, "sessionId": session, "message": ["role": "user", "content": "private words"]]
        row["agentId"] = agent
        return json(row)
    }

    static func result(of toolUse: String, at time: String, failed: Bool = false, content: Any = "private output", session: String = "s1", agent: String? = nil) -> String {
        var row: [String: Any] = ["type": "user", "timestamp": time, "sessionId": session, "message": ["role": "user", "content": [
            ["type": "tool_result", "tool_use_id": toolUse, "is_error": failed, "content": content] as [String: Any]]] as [String: Any]]
        row["agentId"] = agent
        return json(row)
    }

    static func compaction(at time: String, session: String = "s1") -> String {
        json(["type": "system", "subtype": "compact_boundary", "timestamp": time, "sessionId": session])
    }

    static func title(_ text: String, session: String = "s1") -> String { json(["type": "ai-title", "aiTitle": text, "sessionId": session]) }

    static func recorded(_ usd: Double, start: Int, session: String = "s1") -> String {
        json(["type": "cost-state", "sessionId": session, "startTime": start, "totalCostUSD": usd])
    }

    static func ledger(_ lines: [String]) -> Ledger {
        var ledger = Ledger()
        lines.forEach { ledger.read(line: Data($0.utf8), fallbackSession: "file") }
        return ledger
    }

    private static func json(_ object: [String: Any]) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: object, options: .sortedKeys), as: UTF8.self)
    }
}

func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
