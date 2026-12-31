// PopoverView.swift — PromptLens
// The menu bar popover: what today was worth, where it went, and whether the total checks out.
import SwiftUI
import PromptLensCore

struct PopoverView: View {
    @ObservedObject var engine: UsageEngine

    var body: some View {
        PopoverContent(snapshot: engine.snapshot,
                       refresh: { Task { await engine.refresh() } },
                       openSettings: { NotificationCenter.default.post(name: .openSettings, object: nil) },
                       openWindow: { NotificationCenter.default.post(name: .openMainWindow, object: nil) })
    }
}

struct PopoverContent: View {
    let snapshot: Snapshot
    let refresh: () -> Void
    let openSettings: () -> Void
    let openWindow: () -> Void
    @AppStorage("billingMode") private var billingMode: BillingMode = .plan
    @AppStorage(Dismissed.key) private var dismissed = Dismissed()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                switch snapshot.state {
                case .loading:
                    skeleton
                case .failed:
                    message("Can't read the logs", "Check that the folder exists and PromptLens is allowed to open it.", color: Theme.danger)
                case .empty:
                    message("Nothing since yesterday", "Use Claude Code and your next session shows up here.", color: .primary)
                case .ready:
                    statement(stale: nil)
                case .stale(let since):
                    statement(stale: since)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous))
            .accessibilityElement(children: .contain) // one group, read by priority: total, hours, causes, context, session
            footer
        }
        .padding(Theme.gap)
        .frame(width: 346)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Statement

    @ViewBuilder private func statement(stale: Date?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(billingMode.todayCaption + (stale.map { ", as of \($0.formatted(date: .omitted, time: .shortened))" } ?? ""))
                        .font(.system(size: 11.5)).foregroundStyle(.secondary)
                    Text(snapshot.today.totalCents.asDollars)
                        .font(.system(size: 37, weight: .semibold).monospacedDigit()).tracking(-1)
                        .foregroundStyle(stale == nil ? .primary : .secondary)
                        .contentTransition(reduceMotion ? .identity : .numericText())
                }
                .accessibilityElement(children: .combine)
                .accessibilitySortPriority(4)
                Spacer()
                HexGauge(context: snapshot.context, health: snapshot.contextHealth)
                    .accessibilitySortPriority(1)
            }
            if snapshot.today.totalCents > 0 { HourBars(hours: snapshot.hours).accessibilitySortPriority(3) }
        }
        .padding(16)

        if stale != nil { note("The logs can't be read right now. These are the last numbers.") }
        if !snapshot.unpriced.isEmpty { note(unpricedText) }
        if snapshot.unreadableLines > 0 { note("\(snapshot.unreadableLines) log lines could not be read. Claude Code may have changed its format.") }

        if !snapshot.today.lines.isEmpty {
            Divider()
            CauseList(lines: snapshot.today.top(4)).padding(16).accessibilitySortPriority(2)
        }
        if let session = snapshot.session {
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Latest session").fontWeight(.semibold)
                    Spacer()
                    Text(session.total.inCents.asDollars).fontWeight(.semibold).monospacedDigit()
                }
                Label { Text(session.check.explanation) } icon: { Image(systemName: session.check.symbol).foregroundStyle(session.check.color) }
                    .font(.system(size: 11.5)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.system(size: 13))
            .padding(16)
            .accessibilityElement(children: .combine)

            let findings = snapshot.findings.filter { !dismissed.ids.contains($0.id) }
            if !findings.isEmpty {
                HStack(alignment: .firstTextBaseline) {
                    Label { Text(findings.count == 1 ? findings[0].title : "\(findings.count) things worth checking").fixedSize(horizontal: false, vertical: true) }
                        icon: { Image(systemName: "exclamationmark.triangle").foregroundStyle(Theme.warning) }
                    Spacer()
                    Button("See why", action: openWindow).buttonStyle(.link).tint(Theme.accent).foregroundStyle(Theme.accent)
                }
                .font(.system(size: 12.5))
                .padding(.horizontal, 16).padding(.bottom, 16)
            }
        }
    }

    private var unpricedText: String {
        let count = snapshot.unpriced.values.reduce(0, +)
        return "No price for \(snapshot.unpriced.keys.sorted().formatted()). \(count == 1 ? "1 reply is" : "\(count) replies are") left out of the total, not counted as free."
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5)).foregroundStyle(Theme.warning)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16).padding(.bottom, 14)
    }

    // MARK: - Other states

    private func message(_ title: String, _ detail: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(color)
            Text(detail).font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button(action: openSettings) { Text("Choose log folder").foregroundStyle(Color(nsColor: .labelColor)) }.glassButton().padding(.top, 10)
        }
        .padding(16)
    }

    private var skeleton: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array([CGSize(width: 110, height: 10), CGSize(width: 150, height: 32), CGSize(width: 298, height: 42), CGSize(width: 298, height: 10),
                           CGSize(width: 220, height: 10)].enumerated()), id: \.offset) { _, size in
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.track).frame(width: size.width, height: size.height)
            }
        }
        .padding(16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Reading Claude Code logs")
    }

    private var footer: some View {
        HStack {
            Button(action: openWindow) { Text("All sessions").foregroundStyle(Color(nsColor: .labelColor)) }.glassButton()
            Spacer()
            Button(action: refresh) { Text("Refresh").foregroundStyle(Color(nsColor: .labelColor)) }.glassButton()
            Button(action: openSettings) { Text("Settings").foregroundStyle(Color(nsColor: .labelColor)) }.glassButton()
        }
        .padding(.horizontal, 6).padding(.top, 9).padding(.bottom, 3)
    }
}

// MARK: - Parts

struct HourBars: View {
    let hours: [Double]

    /// Starts at the first active hour, but always shows at least 8 hours when the day is long enough.
    private var firstHour: Int { min(hours.firstIndex { $0 > 0 } ?? 0, max(0, hours.count - 8)) }
    private var firstHourLabel: String {
        Calendar.current.date(bySettingHour: firstHour, minute: 0, second: 0, of: Date())!.formatted(.dateTime.hour())
    }

    var body: some View {
        let largest = max(hours.max() ?? 0, 0.01)
        VStack(spacing: 5) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(hours.enumerated()).dropFirst(firstHour), id: \.offset) { hour, value in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(hour == hours.count - 1 ? Theme.accent : Theme.muted)
                        .frame(maxWidth: .infinity).frame(height: max(3, 46 * value / largest))
                }
            }
            .frame(height: 46, alignment: .bottom)
            HStack {
                Text(firstHourLabel)
                Spacer()
                Text("Now")
            }
            .font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Busiest hour: \(largest.inCents.asDollars). This hour: \((hours.last ?? 0).inCents.asDollars)")
    }
}

struct CauseList: View {
    let lines: [Statement.Line]

    var body: some View {
        let largest = CGFloat(lines.map(\.cents).max() ?? 1)
        VStack(alignment: .leading, spacing: 11) {
            Text("Where it went").font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader)
            ForEach(lines, id: \.label) { line in
                VStack(spacing: 5) {
                    HStack {
                        Text(line.label).foregroundStyle(.secondary).lineLimit(1)
                        Spacer()
                        Text(line.cents.asDollars).monospacedDigit()
                    }
                    .font(.system(size: 13))
                    Capsule().fill(Theme.track).frame(height: 5).overlay(alignment: .leading) {
                        GeometryReader { Capsule().fill(Theme.accent).frame(width: max(5, $0.size.width * CGFloat(line.cents) / largest)) }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .help("Each reply's value goes to the tools it asked for, split evenly. Replies without a tool count as conversation.")
    }
}

extension CostCheck {
    var explanation: String {
        switch self {
        case .notChecked:            "Claude Code has not recorded a total to check yet."
        case .matches:               "Within 1% of Claude Code's own total."
        case .notItemized(let usd):  "Includes \(usd.formatted(.currency(code: "USD"))) that Claude Code recorded but did not itemize."
        case .disagrees:             "Higher than Claude Code's own total. Treat this as an estimate."
        }
    }
    var symbol: String {
        switch self {
        case .matches:    "checkmark"
        case .disagrees:  "exclamationmark.triangle"
        default:          "info.circle"
        }
    }
    var color: Color {
        switch self {
        case .matches:    Theme.good
        case .disagrees:  Theme.warning
        default:          .secondary
        }
    }
}
