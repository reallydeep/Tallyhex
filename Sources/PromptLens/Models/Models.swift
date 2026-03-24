// Models.swift — PromptLens
// All core data types. Zero external dependencies.
import Foundation

// ─────────────────────────────────────────
// MARK: - AI Provider
// ─────────────────────────────────────────

enum AIProvider: String, CaseIterable, Codable, Identifiable {
    case claude  = "claude"
    case openai  = "openai"
    case gemini  = "gemini"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claude:  "Claude"
        case .openai:  "OpenAI"
        case .gemini:  "Gemini"
        }
    }

    var iconName: String {
        switch self {
        case .claude:  "brain.head.profile"
        case .openai:  "sparkles"
        case .gemini:  "star.square"
        }
    }

    var models: [AIModel] {
        switch self {
        case .claude:
            return [
                AIModel(id: "claude-opus-4-6",    name: "Claude Opus 4.6",    contextWindow: 200_000, inputPer1M: 15.0,  outputPer1M: 75.0,  cacheReadPer1M: 1.50,  cacheWritePer1M: 18.75),
                AIModel(id: "claude-sonnet-4-6",  name: "Claude Sonnet 4.6",  contextWindow: 200_000, inputPer1M: 3.0,   outputPer1M: 15.0,  cacheReadPer1M: 0.30,  cacheWritePer1M: 3.75),
                AIModel(id: "claude-haiku-4-5",   name: "Claude Haiku 4.5",   contextWindow: 200_000, inputPer1M: 0.25,  outputPer1M: 1.25,  cacheReadPer1M: 0.03,  cacheWritePer1M: 0.30),
            ]
        case .openai:
            return [
                AIModel(id: "gpt-4o",             name: "GPT-4o",             contextWindow: 128_000, inputPer1M: 2.50,  outputPer1M: 10.0,  cacheReadPer1M: 1.25,  cacheWritePer1M: 0),
                AIModel(id: "gpt-4o-mini",        name: "GPT-4o Mini",        contextWindow: 128_000, inputPer1M: 0.15,  outputPer1M: 0.60,  cacheReadPer1M: 0.075, cacheWritePer1M: 0),
                AIModel(id: "o1",                 name: "o1",                 contextWindow: 200_000, inputPer1M: 15.0,  outputPer1M: 60.0,  cacheReadPer1M: 7.50,  cacheWritePer1M: 0),
                AIModel(id: "o3-mini",            name: "o3-mini",            contextWindow: 200_000, inputPer1M: 1.10,  outputPer1M: 4.40,  cacheReadPer1M: 0.55,  cacheWritePer1M: 0),
            ]
        case .gemini:
            return [
                AIModel(id: "gemini-2-5-pro",     name: "Gemini 2.5 Pro",     contextWindow: 1_000_000, inputPer1M: 1.25, outputPer1M: 5.0, cacheReadPer1M: 0.31, cacheWritePer1M: 0),
                AIModel(id: "gemini-2-5-flash",   name: "Gemini 2.5 Flash",   contextWindow: 1_000_000, inputPer1M: 0.075, outputPer1M: 0.30, cacheReadPer1M: 0.01, cacheWritePer1M: 0),
            ]
        }
    }
}

// ─────────────────────────────────────────
// MARK: - AI Model
// ─────────────────────────────────────────

struct AIModel: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let contextWindow: Int
    let inputPer1M: Double
    let outputPer1M: Double
    let cacheReadPer1M: Double
    let cacheWritePer1M: Double

    func estimatedCost(inputTokens: Int, outputTokens: Int,
                       cacheReadTokens: Int = 0, cacheWriteTokens: Int = 0) -> Double {
        let m = 1_000_000.0
        return Double(inputTokens)      / m * inputPer1M
             + Double(outputTokens)     / m * outputPer1M
             + Double(cacheReadTokens)  / m * cacheReadPer1M
             + Double(cacheWriteTokens) / m * cacheWritePer1M
    }
}

// ─────────────────────────────────────────
// MARK: - Token Usage (single API call)
// ─────────────────────────────────────────

struct TokenUsage: Codable, Identifiable {
    let id: UUID
    let inputTokens: Int
    let outputTokens: Int
    let cacheReadTokens: Int
    let cacheWriteTokens: Int
    let model: String
    let provider: AIProvider
    let timestamp: Date
    let sessionId: String
    let estimatedCostUSD: Double

    var totalTokens: Int { inputTokens + outputTokens }

    init(inputTokens: Int, outputTokens: Int,
         cacheReadTokens: Int = 0, cacheWriteTokens: Int = 0,
         model: String, provider: AIProvider,
         timestamp: Date = .now, sessionId: String,
         estimatedCostUSD: Double = 0) {
        self.id                  = UUID()
        self.inputTokens         = inputTokens
        self.outputTokens        = outputTokens
        self.cacheReadTokens     = cacheReadTokens
        self.cacheWriteTokens    = cacheWriteTokens
        self.model               = model
        self.provider            = provider
        self.timestamp           = timestamp
        self.sessionId           = sessionId
        self.estimatedCostUSD    = estimatedCostUSD
    }
}

// ─────────────────────────────────────────
// MARK: - Session (grouped conversation)
// ─────────────────────────────────────────

struct Session: Identifiable, Codable {
    let id: String              // matches Claude's session_id
    let provider: AIProvider
    let model: String
    let startTime: Date
    var endTime: Date?
    var usages: [TokenUsage]
    var contextTokens: Int      // running context window usage
    let maxContextTokens: Int

    var isActive: Bool          { endTime == nil }
    var duration: TimeInterval  { (endTime ?? .now).timeIntervalSince(startTime) }

    var contextPercentage: Double {
        guard maxContextTokens > 0 else { return 0 }
        return min(Double(contextTokens) / Double(maxContextTokens) * 100, 100)
    }

    var totalInputTokens:      Int { usages.reduce(0) { $0 + $1.inputTokens } }
    var totalOutputTokens:     Int { usages.reduce(0) { $0 + $1.outputTokens } }
    var totalCacheReadTokens:  Int { usages.reduce(0) { $0 + $1.cacheReadTokens } }
    var totalCacheWriteTokens: Int { usages.reduce(0) { $0 + $1.cacheWriteTokens } }
    var totalCost:             Double { usages.reduce(0) { $0 + $1.estimatedCostUSD } }

    var contextHealthStatus: ContextHealthStatus {
        switch contextPercentage {
        case ..<50:   .healthy
        case ..<75:   .moderate
        case ..<90:   .warning
        default:      .critical
        }
    }
}

// ─────────────────────────────────────────
// MARK: - Context Health
// ─────────────────────────────────────────

enum ContextHealthStatus: String, Codable {
    case healthy, moderate, warning, critical, unknown

    var label: String {
        switch self {
        case .healthy:  "Healthy"
        case .moderate: "Moderate"
        case .warning:  "Warning"
        case .critical: "Critical"
        case .unknown:  "—"
        }
    }

    var systemImageName: String {
        switch self {
        case .healthy:  "checkmark.circle.fill"
        case .moderate: "circle.fill"
        case .warning:  "exclamationmark.triangle.fill"
        case .critical: "xmark.circle.fill"
        case .unknown:  "minus.circle"
        }
    }
}

// ─────────────────────────────────────────
// MARK: - Rate Limit
// ─────────────────────────────────────────

struct RateLimit: Codable {
    let provider: AIProvider
    let burstRemaining: Int
    let burstLimit: Int
    let burstResetAt: Date
    let sustainedRemaining: Int
    let sustainedLimit: Int
    let sustainedResetAt: Date
    let fetchedAt: Date

    var burstUsedPercentage: Double {
        guard burstLimit > 0 else { return 0 }
        return Double(burstLimit - burstRemaining) / Double(burstLimit) * 100
    }

    var sustainedUsedPercentage: Double {
        guard sustainedLimit > 0 else { return 0 }
        return Double(sustainedLimit - sustainedRemaining) / Double(sustainedLimit) * 100
    }

    var burstResetIn: TimeInterval { burstResetAt.timeIntervalSince(.now) }
    var sustainedResetIn: TimeInterval { sustainedResetAt.timeIntervalSince(.now) }

    /// Formatted countdown: "2h 14m" or "3d 7h"
    static func formatTimeInterval(_ interval: TimeInterval) -> String {
        guard interval > 0 else { return "Resetting…" }
        let days    = Int(interval) / 86400
        let hours   = (Int(interval) % 86400) / 3600
        let minutes = (Int(interval) % 3600)  / 60
        if days > 0    { return "\(days)d \(hours)h" }
        if hours > 0   { return "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }
}

// ─────────────────────────────────────────
// MARK: - Efficiency Score
// ─────────────────────────────────────────

struct EfficiencyScore {
    let score: Int              // 0 – 100
    let cacheScore: Double
    let outputRatioScore: Double
    let sessionScore: Double
    let insights: [Insight]
    let suggestions: [String]

    var grade: String {
        switch score {
        case 90...: "A"
        case 80...: "B"
        case 70...: "C"
        case 60...: "D"
        default:    "F"
        }
    }

    static var empty: EfficiencyScore {
        EfficiencyScore(score: 0, cacheScore: 0, outputRatioScore: 0, sessionScore: 0,
                        insights: [], suggestions: ["Start coding to generate your first score"])
    }

    struct Insight: Identifiable {
        let id = UUID()
        let icon: String        // SF Symbol
        let message: String
        let severity: Severity

        enum Severity { case info, warning, critical }
    }
}

// ─────────────────────────────────────────
// MARK: - Daily Summary (for comparison)
// ─────────────────────────────────────────

struct DailySummary: Codable {
    let date: Date
    let totalInputTokens:      Int
    let totalOutputTokens:     Int
    let totalCacheReadTokens:  Int
    let totalCacheWriteTokens: Int
    let totalCostUSD:          Double
    let sessionCount:          Int
    let provider:              AIProvider

    var totalTokens: Int { totalInputTokens + totalOutputTokens }
}

struct SessionComparison {
    let today:     DailySummary?
    let yesterday: DailySummary?

    var tokenDelta: Int? {
        guard let t = today, let y = yesterday else { return nil }
        return t.totalTokens - y.totalTokens
    }
    var costDelta: Double? {
        guard let t = today, let y = yesterday else { return nil }
        return t.totalCostUSD - y.totalCostUSD
    }
    var sessionDelta: Int? {
        guard let t = today, let y = yesterday else { return nil }
        return t.sessionCount - y.sessionCount
    }
}
