// InsightEngine.swift — PromptLens
// Produces the Efficiency Score and BA-style prompt insights.
import Foundation

final class InsightEngine {

    // ─────────────────────────────────────────
    // MARK: - Score Weights
    // ─────────────────────────────────────────

    private let wCache:   Double = 0.35   // cache hit rate — highest signal
    private let wOutput:  Double = 0.25   // output-to-input ratio
    private let wContext: Double = 0.25   // session context utilization
    private let wCost:    Double = 0.15   // cost efficiency vs baseline

    // ─────────────────────────────────────────
    // MARK: - Public
    // ─────────────────────────────────────────

    func score(sessions: [Session], usage: [TokenUsage]) -> EfficiencyScore {
        guard !usage.isEmpty else { return .empty }

        let cacheScore   = scoreCacheUtilization(usage: usage) * 100
        let outputScore  = scoreOutputRatio(usage: usage) * 100
        let sessionScore = scoreContextUtilization(sessions: sessions) * 100
        let costScore    = scoreCostEfficiency(usage: usage) * 100

        let total = Int(
            cacheScore   * wCache  +
            outputScore  * wOutput +
            sessionScore * wContext +
            costScore    * wCost
        ).clamped(0, 100)

        let insights    = buildInsights(usage: usage, sessions: sessions,
                                        cacheScore: cacheScore, outputScore: outputScore)
        let suggestions = buildSuggestions(score: total, usage: usage, sessions: sessions)

        return EfficiencyScore(
            score:            total,
            cacheScore:       cacheScore,
            outputRatioScore: outputScore,
            sessionScore:     sessionScore,
            insights:         insights,
            suggestions:      suggestions
        )
    }

    // ─────────────────────────────────────────
    // MARK: - Individual Scorers (0 – 1)
    // ─────────────────────────────────────────

    /// Reward high cache-read / total-input ratios.
    private func scoreCacheUtilization(usage: [TokenUsage]) -> Double {
        let totalInput     = usage.reduce(0) { $0 + $1.inputTokens }
        let totalCacheRead = usage.reduce(0) { $0 + $1.cacheReadTokens }
        guard totalInput + totalCacheRead > 0 else { return 0.5 }
        return Double(totalCacheRead) / Double(totalInput + totalCacheRead)
    }

    /// Ideal output ratio: 20–60% of input. Penalise verbose over-generation.
    private func scoreOutputRatio(usage: [TokenUsage]) -> Double {
        let totalIn  = usage.reduce(0) { $0 + $1.inputTokens }
        let totalOut = usage.reduce(0) { $0 + $1.outputTokens }
        guard totalIn > 0 else { return 0.5 }
        let ratio     = Double(totalOut) / Double(totalIn)
        let idealLow  = 0.20
        let idealHigh = 0.60
        switch ratio {
        case idealLow...idealHigh: return 1.0
        case ..<idealLow:          return ratio / idealLow
        default:                   return max(0, 1 - (ratio - idealHigh) * 1.5)
        }
    }

    /// Sessions using 30–80% of context are most efficient (not wasted, not bloated).
    private func scoreContextUtilization(sessions: [Session]) -> Double {
        guard !sessions.isEmpty else { return 0.5 }
        let avg = sessions.map(\.contextPercentage).reduce(0, +) / Double(sessions.count)
        let idealLow  = 30.0
        let idealHigh = 80.0
        switch avg {
        case idealLow...idealHigh: return 1.0
        case ..<idealLow:          return avg / idealLow
        default:                   return max(0, 1 - (avg - idealHigh) * 0.04)
        }
    }

    /// Simple cost proxy — rewards low cost-per-output-token.
    private func scoreCostEfficiency(usage: [TokenUsage]) -> Double {
        let totalOutput = usage.reduce(0) { $0 + $1.outputTokens }
        let totalCost   = usage.reduce(0) { $0 + $1.estimatedCostUSD }
        guard totalOutput > 0, totalCost > 0 else { return 0.6 }
        let costPerKOutput = totalCost / Double(totalOutput) * 1000
        // Below $0.05 / 1k output tokens → full score. Above $0.50 → zero.
        return (0.50 - costPerKOutput.clamped(0.0, 0.50)) / 0.50
    }

    // ─────────────────────────────────────────
    // MARK: - Insight Generation
    // ─────────────────────────────────────────

    private func buildInsights(usage: [TokenUsage], sessions: [Session],
                               cacheScore: Double, outputScore: Double) -> [EfficiencyScore.Insight] {
        var insights: [EfficiencyScore.Insight] = []

        // Cache insight
        let cacheRead = usage.reduce(0) { $0 + $1.cacheReadTokens }
        let totalIn   = usage.reduce(0) { $0 + $1.inputTokens }
        if cacheRead == 0 {
            insights.append(.init(icon: "archivebox", message: "No cache reads detected — add cache_control to system prompts to save tokens.", severity: .warning))
        } else {
            let rate = Double(cacheRead) / Double(max(1, totalIn + cacheRead)) * 100
            if rate > 40 {
                insights.append(.init(icon: "bolt.fill", message: "Cache hit rate \(Int(rate))% — saving \(formatTokens(cacheRead)) tokens per day.", severity: .info))
            } else {
                insights.append(.init(icon: "arrow.triangle.2.circlepath", message: "Cache hit rate only \(Int(rate))% — move static context into cacheable blocks.", severity: .warning))
            }
        }

        // Context bloat
        if let bloated = sessions.first(where: { $0.contextPercentage > 85 }) {
            insights.append(.init(icon: "exclamationmark.triangle.fill",
                                   message: "Session at \(Int(bloated.contextPercentage))% context — start a fresh session to preserve response quality.",
                                   severity: .critical))
        }

        // Output verbosity
        let totalOut = usage.reduce(0) { $0 + $1.outputTokens }
        if totalIn > 0 {
            let ratio = Double(totalOut) / Double(totalIn)
            if ratio > 0.8 {
                insights.append(.init(icon: "text.bubble", message: "Output verbosity is high (\(Int(ratio * 100))% of input). Specify a length or use 'be concise' in prompts.", severity: .warning))
            }
        }

        // Cost spike signal
        let cost = usage.reduce(0) { $0 + $1.estimatedCostUSD }
        if cost > 10 {
            insights.append(.init(icon: "dollarsign.circle", message: String(format: "$%.2f today — consider batching tasks or using a smaller model for drafts.", cost), severity: .warning))
        }

        return Array(insights.prefix(4))
    }

    private func buildSuggestions(score: Int, usage: [TokenUsage], sessions: [Session]) -> [String] {
        var suggestions: [String] = []

        if usage.allSatisfy({ $0.cacheReadTokens == 0 }) {
            suggestions.append("Add `\"cache_control\": {\"type\": \"ephemeral\"}` to large, static system prompt blocks.")
        }

        if sessions.contains(where: { $0.contextPercentage > 85 }) {
            suggestions.append("Start a fresh Claude Code session when context exceeds 80% to maintain quality.")
        }

        let avgOutputRatio = usage.isEmpty ? 0 : Double(usage.reduce(0) { $0 + $1.outputTokens }) / Double(max(1, usage.reduce(0) { $0 + $1.inputTokens }))
        if avgOutputRatio > 0.7 {
            suggestions.append("Append \"Reply in 2–3 sentences unless code is needed.\" to long-running sessions.")
        }

        if score < 70 {
            suggestions.append("Break large tasks into focused sub-prompts — smaller context = higher cache efficiency.")
            suggestions.append("Use `claude-haiku-4-5` for exploratory tasks; reserve Opus/Sonnet for complex reasoning.")
        }

        return Array(suggestions.prefix(3))
    }

    // ─────────────────────────────────────────
    // MARK: - Helpers
    // ─────────────────────────────────────────

    private func formatTokens(_ n: Int) -> String {
        n >= 1000 ? "\(n / 1000)k" : "\(n)"
    }
}

// ─────────────────────────────────────────
// MARK: - Comparable Clamp Helper
// ─────────────────────────────────────────

extension Comparable {
    func clamped(_ lo: Self, _ hi: Self) -> Self {
        min(max(self, lo), hi)
    }
}
