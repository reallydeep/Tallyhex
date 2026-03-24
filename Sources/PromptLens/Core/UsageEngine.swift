// UsageEngine.swift — PromptLens
// Single source of truth. Drives the entire UI via @Published state.
import Foundation
import Combine

@MainActor
final class UsageEngine: ObservableObject {

    // ─────────────────────────────────────────
    // MARK: - Published State
    // ─────────────────────────────────────────

    @Published var todayUsage:      [TokenUsage] = []
    @Published var yesterdayUsage:  [TokenUsage] = []
    @Published var activeSessions:  [Session]    = []
    @Published var rateLimits:      [AIProvider: RateLimit] = [:]
    @Published var efficiencyScore: EfficiencyScore = .empty
    @Published var isLoading:       Bool = false
    @Published var lastRefreshed:   Date?
    @Published var logError:        String?

    // ─────────────────────────────────────────
    // MARK: - Computed
    // ─────────────────────────────────────────

    var todayCost: Double {
        todayUsage.reduce(0) { $0 + $1.estimatedCostUSD }
    }

    var yesterdayCost: Double {
        yesterdayUsage.reduce(0) { $0 + $1.estimatedCostUSD }
    }

    var sessionComparison: SessionComparison {
        let cal = Calendar.current
        let today = buildSummary(from: todayUsage, date: Date())
        let yesterday = buildSummary(from: yesterdayUsage, date: cal.date(byAdding: .day, value: -1, to: Date()) ?? Date())
        return SessionComparison(today: today, yesterday: yesterday)
    }

    var latestSession: Session? { activeSessions.first }

    var contextHealthStatus: ContextHealthStatus {
        latestSession?.contextHealthStatus ?? .unknown
    }

    var todayTotalInputTokens:      Int { todayUsage.reduce(0) { $0 + $1.inputTokens } }
    var todayTotalOutputTokens:     Int { todayUsage.reduce(0) { $0 + $1.outputTokens } }
    var todayTotalCacheReadTokens:  Int { todayUsage.reduce(0) { $0 + $1.cacheReadTokens } }
    var todayTotalCacheWriteTokens: Int { todayUsage.reduce(0) { $0 + $1.cacheWriteTokens } }
    var todayTotalTokens:           Int { todayUsage.reduce(0) { $0 + $1.totalTokens } }

    /// Projected daily cost extrapolated from hours elapsed since midnight
    var projectedDailyCost: Double {
        let secondsSinceMidnight = Date().timeIntervalSince(Calendar.current.startOfDay(for: Date()))
        let hoursElapsed = secondsSinceMidnight / 3600
        guard hoursElapsed > 0 else { return 0 }
        return (todayCost / hoursElapsed) * 24
    }

    // ─────────────────────────────────────────
    // MARK: - Dependencies
    // ─────────────────────────────────────────

    private let logParser      = LogParser()
    private let localStore     = LocalStore()
    private let rateLimitPoller = RateLimitPoller()
    private let insightEngine  = InsightEngine()

    // ─────────────────────────────────────────
    // MARK: - Refresh Loop
    // ─────────────────────────────────────────

    private var refreshTask: Task<Void, Never>?
    private let refreshInterval: TimeInterval = 30

    func startMonitoring() {
        Task { await refresh() }
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(self?.refreshInterval ?? 30))
                await self?.refresh()
            }
        }
    }

    func stopMonitoring() {
        refreshTask?.cancel()
        refreshTask = nil
    }

    // ─────────────────────────────────────────
    // MARK: - Refresh
    // ─────────────────────────────────────────

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        logError  = nil
        defer { isLoading = false; lastRefreshed = Date() }

        // Run log parsing and rate limit fetching concurrently
        async let todayTask     = fetchTodayUsage()
        async let yesterdayTask = fetchYesterdayUsage()
        async let rateLimitTask = fetchRateLimits()

        let (today, yesterday, limits) = await (todayTask, yesterdayTask, rateLimitTask)

        todayUsage     = today
        yesterdayUsage = yesterday
        rateLimits     = limits
        activeSessions = buildSessions(from: today)
        efficiencyScore = insightEngine.score(sessions: activeSessions, usage: today)

        // Persist today's summary
        await localStore.persist(
            summary: buildSummary(from: today, date: Date()),
            sessions: activeSessions
        )
    }

    // ─────────────────────────────────────────
    // MARK: - Private: Data Fetching
    // ─────────────────────────────────────────

    private func fetchTodayUsage() async -> [TokenUsage] {
        let startOfDay = Calendar.current.startOfDay(for: Date())
        do {
            return try await logParser.parseAll(since: startOfDay)
        } catch {
            logError = "Could not read log files: \(error.localizedDescription)"
            return []
        }
    }

    private func fetchYesterdayUsage() async -> [TokenUsage] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        guard let yesterday = cal.date(byAdding: .day, value: -1, to: today) else { return [] }
        do {
            let all = try await logParser.parseAll(since: yesterday)
            return all.filter { $0.timestamp < today }
        } catch {
            return []
        }
    }

    private func fetchRateLimits() async -> [AIProvider: RateLimit] {
        var result: [AIProvider: RateLimit] = [:]
        for provider in AIProvider.allCases {
            if let limit = try? await rateLimitPoller.fetch(for: provider) {
                result[provider] = limit
            }
        }
        return result
    }

    // ─────────────────────────────────────────
    // MARK: - Private: Session Building
    // ─────────────────────────────────────────

    private func buildSessions(from usages: [TokenUsage]) -> [Session] {
        let grouped = Dictionary(grouping: usages, by: \.sessionId)
        return grouped.compactMap { (sessionId, sessionUsages) in
            let sorted   = sessionUsages.sorted { $0.timestamp < $1.timestamp }
            guard let first = sorted.first else { return nil }

            let model      = first.model
            let provider   = first.provider
            let maxContext = provider.models.first(where: { $0.id == model })?.contextWindow ?? 200_000

            // Context = running sum of (input + output) as a proxy for consumed context
            let contextTokens = sorted.reduce(0) { $0 + $1.inputTokens + $1.outputTokens }

            return Session(
                id:               sessionId,
                provider:         provider,
                model:            model,
                startTime:        first.timestamp,
                endTime:          sorted.last?.timestamp,
                usages:           sorted,
                contextTokens:    min(contextTokens, maxContext),
                maxContextTokens: maxContext
            )
        }
        .sorted { $0.startTime > $1.startTime }
    }

    private func buildSummary(from usages: [TokenUsage], date: Date) -> DailySummary {
        let provider = usages.first?.provider ?? .claude
        return DailySummary(
            date:                    date,
            totalInputTokens:        usages.reduce(0) { $0 + $1.inputTokens },
            totalOutputTokens:       usages.reduce(0) { $0 + $1.outputTokens },
            totalCacheReadTokens:    usages.reduce(0) { $0 + $1.cacheReadTokens },
            totalCacheWriteTokens:   usages.reduce(0) { $0 + $1.cacheWriteTokens },
            totalCostUSD:            usages.reduce(0) { $0 + $1.estimatedCostUSD },
            sessionCount:            Set(usages.map(\.sessionId)).count,
            provider:                provider
        )
    }
}
