// UsageEngine.swift — PromptLens
// Reads the logs on a timer and publishes one snapshot for the whole interface.
import Foundation
import PromptLensCore

struct Snapshot {
    struct Context: Equatable { let used: Int; let window: Int? }

    var state = DisplayState.loading
    var today = Statement(calls: [])
    /// API value per hour since midnight.
    var hours: [Double] = []
    var session: SessionCost?
    var context: Context?
    /// Possible waste in the latest session.
    var findings: [Finding] = []
    /// Replies left out of today's total, by model, because the price is unknown.
    var unpriced: [String: Int] = [:]
    var unreadableLines = 0
    /// Most recent first. Covers the last two days until the main window asks for the week.
    var sessions: [SessionSummary] = []
    var ledger = Ledger()
    var updated: Date?

    var contextHealth: ContextHealthStatus {
        guard let context, let window = context.window else { return .unknown }
        return ContextHealthStatus(fraction: Double(context.used) / Double(window))
    }
}

@MainActor
final class UsageEngine: ObservableObject {

    @Published private(set) var snapshot = Snapshot()
    /// True once the whole week has been read.
    @Published private(set) var hasWeek = false

    private var reader: LogReader?
    private var readerPath: String?
    private var lastSuccess: Date?
    private var isRefreshing = false
    private var wantsWeek = false
    private var refreshTask: Task<Void, Never>?

    var contextHealthStatus: ContextHealthStatus { snapshot.contextHealth }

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

    /// The main window lists a week. The popover alone needs only today, so the older logs are read when the window first opens.
    func loadWeek() async {
        wantsWeek = true
        while isRefreshing { try? await Task.sleep(for: .milliseconds(50)) }
        await refresh()
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        let week = wantsWeek

        let now = Date()
        let midnight = Calendar.current.startOfDay(for: now)
        let since = Calendar.current.date(byAdding: .day, value: week ? -6 : -1, to: midnight)!
        do {
            let ledger = try await currentReader().refresh(modifiedSince: since)
            lastSuccess = now
            snapshot = await Self.summarize(ledger, midnight: midnight, since: since, now: now)
            hasWeek = week
        } catch {
            snapshot.state = DisplayState(lastSuccess: lastSuccess, lastReadFailed: true, hasCalls: snapshot.session != nil)
        }
    }

    /// Runs off the main thread, so a large week never holds up the interface.
    private nonisolated static func summarize(_ ledger: Ledger, midnight: Date, since: Date, now: Date) async -> Snapshot {
        var next = Snapshot(state: DisplayState(lastSuccess: now, lastReadFailed: false, hasCalls: !ledger.calls.isEmpty))
        next.today = ledger.statement(from: midnight, to: .distantFuture)
        next.hours = ledger.hourly(from: midnight, now: now)
        if let id = ledger.latestSessionID() {
            next.session = ledger.cost(session: id)
            next.findings = ledger.findings(session: id)
            next.context = ledger.context(session: id).map { .init(used: $0.used, window: $0.window) }
        }
        let missing = ledger.calls(from: midnight, to: .distantFuture).filter { $0.cost == nil }
        next.unpriced = Dictionary(grouping: missing, by: \.model).mapValues(\.count)
        next.unreadableLines = ledger.unreadableLines
        next.sessions = ledger.sessions(from: since)
        next.ledger = ledger
        next.updated = now
        return next
    }

    private func currentReader() -> LogReader {
        let override = UserDefaults.standard.string(forKey: "logDirectoryOverride") ?? ""
        let path = override.isEmpty ? NSHomeDirectory() + "/.claude/projects" : NSString(string: override).expandingTildeInPath
        if let reader, readerPath == path { return reader }
        let new = LogReader(root: URL(fileURLWithPath: path))
        reader = new
        readerPath = path
        lastSuccess = nil
        hasWeek = false
        snapshot = Snapshot()
        return new
    }
}

enum ContextHealthStatus {
    case healthy, warning, critical, unknown

    init(fraction: Double) {
        switch fraction {
        case ..<0.75: self = .healthy
        case ..<0.90: self = .warning
        default:      self = .critical
        }
    }
}
