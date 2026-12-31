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
    /// Replies left out of today's total, by model, because the price is unknown.
    var unpriced: [String: Int] = [:]
    var unreadableLines = 0

    var contextHealth: ContextHealthStatus {
        guard let context, let window = context.window else { return .unknown }
        return ContextHealthStatus(fraction: Double(context.used) / Double(window))
    }
}

@MainActor
final class UsageEngine: ObservableObject {

    @Published private(set) var snapshot = Snapshot()

    private var reader: LogReader?
    private var readerPath: String?
    private var lastSuccess: Date?
    private var isRefreshing = false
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

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let now = Date()
        let midnight = Calendar.current.startOfDay(for: now)
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: midnight)!
        do {
            let ledger = try await currentReader().refresh(modifiedSince: yesterday)
            lastSuccess = now
            var next = Snapshot(state: DisplayState(lastSuccess: now, lastReadFailed: false, hasCalls: !ledger.calls.isEmpty))
            next.today = ledger.statement(from: midnight, to: .distantFuture)
            next.hours = ledger.hourly(from: midnight, now: now)
            if let id = ledger.latestSessionID() {
                next.session = ledger.cost(session: id)
                next.context = ledger.context(session: id).map { .init(used: $0.used, window: $0.window) }
            }
            let missing = ledger.calls(from: midnight, to: .distantFuture).filter { $0.cost == nil }
            next.unpriced = Dictionary(grouping: missing, by: \.model).mapValues(\.count)
            next.unreadableLines = ledger.unreadableLines
            snapshot = next
        } catch {
            snapshot.state = DisplayState(lastSuccess: lastSuccess, lastReadFailed: true, hasCalls: snapshot.session != nil)
        }
    }

    private func currentReader() -> LogReader {
        let override = UserDefaults.standard.string(forKey: "logDirectoryOverride") ?? ""
        let path = override.isEmpty ? NSHomeDirectory() + "/.claude/projects" : NSString(string: override).expandingTildeInPath
        if let reader, readerPath == path { return reader }
        let new = LogReader(root: URL(fileURLWithPath: path))
        reader = new
        readerPath = path
        lastSuccess = nil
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
