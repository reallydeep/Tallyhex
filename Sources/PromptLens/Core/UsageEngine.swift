// UsageEngine.swift — PromptLens
// Single source of truth. Drives the entire UI via @Published state.
import Foundation
import PromptLensCore

@MainActor
final class UsageEngine: ObservableObject {

    struct Day: Equatable {
        var tokens = TokenCounts()
        var cost = 0.0
        var sessions = 0
        /// Calls left out of `cost`, by model, because their price is unknown.
        var unpriced: [String: Int] = [:]

        init(_ calls: [ApiCall] = []) {
            for call in calls {
                tokens.input += call.tokens.input
                tokens.output += call.tokens.output
                tokens.cacheRead += call.tokens.cacheRead
                tokens.cacheWrite5m += call.tokens.cacheWrite5m
                tokens.cacheWrite1h += call.tokens.cacheWrite1h
                if let usd = call.cost { cost += usd } else { unpriced[call.model, default: 0] += 1 }
            }
            sessions = Set(calls.map(\.sessionID)).count
        }
    }

    struct Context: Equatable { let used: Int; let window: Int? }

    @Published private(set) var today = Day()
    @Published private(set) var yesterday = Day()
    @Published private(set) var latestSession: SessionCost?
    @Published private(set) var context: Context?
    @Published private(set) var unreadableLines = 0
    @Published private(set) var isLoading = false
    @Published private(set) var lastRefreshed: Date?
    @Published private(set) var logError: String?

    var contextHealthStatus: ContextHealthStatus {
        guard let context, let window = context.window else { return .unknown }
        return ContextHealthStatus(fraction: Double(context.used) / Double(window))
    }

    private var reader: LogReader?
    private var readerPath: String?
    private var refreshTask: Task<Void, Never>?

    func startMonitoring() {
        guard refreshTask == nil else { return }
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                let seconds = UserDefaults.standard.integer(forKey: "refreshIntervalSeconds")
                try? await Task.sleep(for: .seconds(max(10, seconds == 0 ? 30 : seconds)))
            }
        }
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        let startOfToday = Calendar.current.startOfDay(for: Date())
        let startOfYesterday = Calendar.current.date(byAdding: .day, value: -1, to: startOfToday)!
        do {
            let ledger = try await currentReader().refresh(modifiedSince: startOfYesterday)
            today = Day(ledger.calls(from: startOfToday, to: .distantFuture))
            yesterday = Day(ledger.calls(from: startOfYesterday, to: startOfToday))
            let session = ledger.latestSessionID()
            latestSession = session.map { ledger.cost(session: $0) }
            context = session.flatMap { ledger.context(session: $0) }.map { Context(used: $0.used, window: $0.window) }
            unreadableLines = ledger.unreadableLines
            logError = nil
            lastRefreshed = Date()
        } catch {
            logError = "Could not read Claude Code logs. Check the folder in Settings."
        }
    }

    private func currentReader() -> LogReader {
        let override = UserDefaults.standard.string(forKey: "logDirectoryOverride") ?? ""
        let path = override.isEmpty ? NSHomeDirectory() + "/.claude/projects" : NSString(string: override).expandingTildeInPath
        if let reader, readerPath == path { return reader }
        let new = LogReader(root: URL(fileURLWithPath: path))
        reader = new
        readerPath = path
        return new
    }
}

enum ContextHealthStatus {
    case healthy, moderate, warning, critical, unknown

    init(fraction: Double) {
        switch fraction {
        case ..<0.50: self = .healthy
        case ..<0.75: self = .moderate
        case ..<0.90: self = .warning
        default:      self = .critical
        }
    }

    var label: String {
        switch self {
        case .healthy:  "Healthy"
        case .moderate: "Moderate"
        case .warning:  "Warning"
        case .critical: "Critical"
        case .unknown:  "Size unknown"
        }
    }
}
