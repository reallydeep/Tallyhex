// LogParser.swift — PromptLens
// Reads Claude Code's local JSONL files. Never sends data externally.
import Foundation

// ─────────────────────────────────────────
// MARK: - Raw Claude Log Entry
// ─────────────────────────────────────────

private struct ClaudeLogEntry: Decodable {
    let timestamp:  String?
    let type:       String?
    let sessionId:  String?
    let costUSD:    Double?
    let message:    Message?

    struct Message: Decodable {
        let role:   String?
        let model:  String?
        let usage:  Usage?

        struct Usage: Decodable {
            let inputTokens:               Int?
            let outputTokens:              Int?
            let cacheCreationInputTokens:  Int?
            let cacheReadInputTokens:      Int?

            enum CodingKeys: String, CodingKey {
                case inputTokens              = "input_tokens"
                case outputTokens             = "output_tokens"
                case cacheCreationInputTokens = "cache_creation_input_tokens"
                case cacheReadInputTokens     = "cache_read_input_tokens"
            }
        }
    }

    enum CodingKeys: String, CodingKey {
        case timestamp, type, message
        case sessionId = "session_id"
        case costUSD   = "cost_usd"
    }
}

// ─────────────────────────────────────────
// MARK: - Log Parser
// ─────────────────────────────────────────

actor LogParser {

    // Supported log directories — in priority order.
    // Claude Code ≥ 2.x stores per-project sessions under ~/.claude/projects/**/*.jsonl
    // Older versions used ~/.claude/logs/*.jsonl
    private var logDirectories: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            home.appendingPathComponent(".claude/projects"),     // Claude Code ≥ 2.x (nested)
            home.appendingPathComponent(".claude/logs"),         // Claude Code legacy
            home.appendingPathComponent(".config/claude/logs"),  // Alt Claude path
        ]
    }

    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        return d
    }()

    private let isoFull: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private let isoBasic: ISO8601DateFormatter = ISO8601DateFormatter()

    // ─────────────────────────────────────────
    // MARK: - Public API
    // ─────────────────────────────────────────

    /// Parse all available logs, optionally filtered by date.
    func parseAll(since: Date? = nil) async throws -> [TokenUsage] {
        let files = findLogFiles()
        guard !files.isEmpty else { return [] }

        var all: [TokenUsage] = []
        for file in files {
            let usages = try parseFile(at: file, since: since)
            all.append(contentsOf: usages)
        }
        return all.sorted { $0.timestamp < $1.timestamp }
    }

    /// Parse a single JSONL file.
    func parseFile(at url: URL, since: Date? = nil) throws -> [TokenUsage] {
        let raw = try String(contentsOf: url, encoding: .utf8)
        let lines = raw.components(separatedBy: .newlines).filter { !$0.isEmpty }

        var results: [TokenUsage] = []

        for line in lines {
            guard let data = line.data(using: .utf8) else { continue }

            do {
                let entry = try decoder.decode(ClaudeLogEntry.self, from: data)
                guard let usage = entry.message?.usage,
                      entry.message?.role == "assistant",
                      let model = entry.message?.model
                else { continue }

                let ts = parseTimestamp(entry.timestamp) ?? Date()
                if let since, ts < since { continue }

                // Estimate cost using model pricing
                let provider = AIProvider.claude
                let modelPricing = provider.models.first(where: { $0.id == model })
                let inputT   = usage.inputTokens              ?? 0
                let outputT  = usage.outputTokens             ?? 0
                let cacheR   = usage.cacheReadInputTokens     ?? 0
                let cacheW   = usage.cacheCreationInputTokens ?? 0

                let cost: Double
                if let pricing = modelPricing {
                    cost = pricing.estimatedCost(inputTokens: inputT, outputTokens: outputT,
                                                  cacheReadTokens: cacheR, cacheWriteTokens: cacheW)
                } else {
                    // Fall back to cost_usd from log if available
                    cost = entry.costUSD ?? 0
                }

                let tokenUsage = TokenUsage(
                    inputTokens:      inputT,
                    outputTokens:     outputT,
                    cacheReadTokens:  cacheR,
                    cacheWriteTokens: cacheW,
                    model:            model,
                    provider:         .claude,
                    timestamp:        ts,
                    sessionId:        entry.sessionId ?? UUID().uuidString,
                    estimatedCostUSD: cost
                )
                results.append(tokenUsage)

            } catch {
                // Malformed line — skip silently; logs often contain partial writes
                continue
            }
        }

        return results
    }

    // ─────────────────────────────────────────
    // MARK: - File Discovery
    // ─────────────────────────────────────────

    func findLogFiles() -> [URL] {
        let fm = FileManager.default
        var found: [URL] = []

        for dir in logDirectories {
            guard fm.fileExists(atPath: dir.path) else { continue }

            // Use a recursive enumerator so nested project subdirectories are covered
            guard let enumerator = fm.enumerator(
                at: dir,
                includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            let jsonlFiles = enumerator.compactMap { $0 as? URL }
                .filter { $0.pathExtension == "jsonl" }
            found.append(contentsOf: jsonlFiles)
        }

        // Sort by modification date, newest first
        return found.sorted { a, b in
            let aDate = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let bDate = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return aDate > bDate
        }
    }

    // ─────────────────────────────────────────
    // MARK: - Helpers
    // ─────────────────────────────────────────

    private func parseTimestamp(_ str: String?) -> Date? {
        guard let str else { return nil }
        return isoFull.date(from: str) ?? isoBasic.date(from: str)
    }
}
