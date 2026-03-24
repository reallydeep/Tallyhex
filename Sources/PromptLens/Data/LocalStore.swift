// LocalStore.swift — PromptLens
// Lightweight SQLite-backed persistence. Privacy-first: no cloud, no telemetry.
import Foundation
import SQLite

actor LocalStore {

    private var db: Connection?

    // Tables
    private let dailySummaries = Table("daily_summaries")
    private let sessions       = Table("sessions")

    // DailySummary columns
    private let col_date           = Expression<Double>("date")
    private let col_inputTokens    = Expression<Int>("input_tokens")
    private let col_outputTokens   = Expression<Int>("output_tokens")
    private let col_cacheRead      = Expression<Int>("cache_read_tokens")
    private let col_cacheWrite     = Expression<Int>("cache_write_tokens")
    private let col_cost           = Expression<Double>("cost_usd")
    private let col_sessionCount   = Expression<Int>("session_count")
    private let col_provider       = Expression<String>("provider")

    // Session columns
    private let col_id             = Expression<String>("id")
    private let col_model          = Expression<String>("model")
    private let col_startTime      = Expression<Double>("start_time")
    private let col_endTime        = Expression<Double?>("end_time")
    private let col_contextTokens  = Expression<Int>("context_tokens")
    private let col_maxContext     = Expression<Int>("max_context")

    // ─────────────────────────────────────────
    // MARK: - Init
    // ─────────────────────────────────────────

    init() {
        Task { await setup() }
    }

    private func setup() {
        let url = dbURL()
        do {
            db = try Connection(url.path)
            try createTables()
        } catch {
            print("[PromptLens] LocalStore setup failed: \(error)")
        }
    }

    private func dbURL() -> URL {
        let support = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PromptLens", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        return support.appendingPathComponent("promptlens.db")
    }

    private func createTables() throws {
        guard let db else { return }
        try db.run(dailySummaries.create(ifNotExists: true) { t in
            t.column(col_date, primaryKey: true)
            t.column(col_inputTokens)
            t.column(col_outputTokens)
            t.column(col_cacheRead)
            t.column(col_cacheWrite)
            t.column(col_cost)
            t.column(col_sessionCount)
            t.column(col_provider)
        })

        try db.run(sessions.create(ifNotExists: true) { t in
            t.column(col_id, primaryKey: true)
            t.column(col_provider)
            t.column(col_model)
            t.column(col_startTime)
            t.column(col_endTime)
            t.column(col_contextTokens)
            t.column(col_maxContext)
        })
    }

    // ─────────────────────────────────────────
    // MARK: - Persist
    // ─────────────────────────────────────────

    func persist(summary: DailySummary, sessions sessionList: [Session]) async {
        guard let db else { return }
        let dayKey = Calendar.current.startOfDay(for: summary.date).timeIntervalSince1970
        do {
            try db.run(dailySummaries.insert(or: .replace,
                col_date         <- dayKey,
                col_inputTokens  <- summary.totalInputTokens,
                col_outputTokens <- summary.totalOutputTokens,
                col_cacheRead    <- summary.totalCacheReadTokens,
                col_cacheWrite   <- summary.totalCacheWriteTokens,
                col_cost         <- summary.totalCostUSD,
                col_sessionCount <- summary.sessionCount,
                col_provider     <- summary.provider.rawValue
            ))

            for session in sessionList {
                try db.run(sessions.insert(or: .replace,
                    col_id            <- session.id,
                    col_provider      <- session.provider.rawValue,
                    col_model         <- session.model,
                    col_startTime     <- session.startTime.timeIntervalSince1970,
                    col_endTime       <- session.endTime?.timeIntervalSince1970,
                    col_contextTokens <- session.contextTokens,
                    col_maxContext    <- session.maxContextTokens
                ))
            }
        } catch {
            print("[PromptLens] LocalStore persist error: \(error)")
        }
    }

    // ─────────────────────────────────────────
    // MARK: - Query
    // ─────────────────────────────────────────

    func summaries(lastDays: Int) -> [DailySummary] {
        guard let db else { return [] }
        let cutoff = Date().addingTimeInterval(-Double(lastDays) * 86400).timeIntervalSince1970
        do {
            return try db.prepare(dailySummaries.filter(col_date >= cutoff).order(col_date.desc)).map { row in
                DailySummary(
                    date:                    Date(timeIntervalSince1970: row[col_date]),
                    totalInputTokens:        row[col_inputTokens],
                    totalOutputTokens:       row[col_outputTokens],
                    totalCacheReadTokens:    row[col_cacheRead],
                    totalCacheWriteTokens:   row[col_cacheWrite],
                    totalCostUSD:            row[col_cost],
                    sessionCount:            row[col_sessionCount],
                    provider:                AIProvider(rawValue: row[col_provider]) ?? .claude
                )
            }
        } catch {
            return []
        }
    }
}
