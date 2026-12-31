// MainWindowView.swift — PromptLens
// A week of sessions. Each one opens as a statement: the amount, what caused it, and the timeline as evidence.
import SwiftUI
import PromptLensCore

struct MainWindowView: View {
    @ObservedObject var engine: UsageEngine
    @State private var selection: String?

    var body: some View {
        NavigationSplitView {
            SessionList(sessions: engine.snapshot.sessions, isLoadingWeek: !engine.hasWeek && engine.snapshot.state != .failed, selection: $selection)
                .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 360)
        } detail: {
            detail.frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.surface)
        }
        .task { await engine.loadWeek() }
        .onChange(of: engine.snapshot.sessions.map(\.id), initial: true) { _, ids in
            if selection.map(ids.contains) != true { selection = ids.first }
        }
    }

    @ViewBuilder private var detail: some View {
        if let session = engine.snapshot.sessions.first(where: { $0.id == selection }) {
            SessionDetail(session: session, ledger: engine.snapshot.ledger, updated: engine.snapshot.updated).id(session.id)
        } else if engine.snapshot.state == .failed {
            ContentUnavailableView {
                Text("Can't read the logs")
            } description: {
                Text("Check that the folder exists and PromptLens is allowed to open it.")
            } actions: {
                Button("Choose log folder") { NotificationCenter.default.post(name: .openSettings, object: nil) }
            }
        } else if engine.hasWeek {
            ContentUnavailableView("No sessions this week", systemImage: "hexagon", description: Text("Use Claude Code and your next session shows up here."))
        } else {
            ProgressView("Reading Claude Code logs")
        }
    }
}

// MARK: - List

private struct SessionList: View {
    let sessions: [SessionSummary]
    let isLoadingWeek: Bool
    @Binding var selection: String?

    private var days: [(day: Date, sessions: [SessionSummary])] {
        Dictionary(grouping: sessions) { Calendar.current.startOfDay(for: $0.end) }
            .map { (day: $0.key, sessions: $0.value) }.sorted { $0.day > $1.day }
    }

    var body: some View {
        List(selection: $selection) {
            ForEach(days, id: \.day) { day, sessions in
                Section(name(of: day)) {
                    ForEach(sessions) { session in
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(session.title).lineLimit(1).truncationMode(.tail)
                                Text(session.end.formatted(date: .omitted, time: .shortened)).font(.system(size: 11)).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            Text(session.cents.asDollars).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 3)
                        .help(session.title)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if isLoadingWeek && !sessions.isEmpty { Text("Reading older sessions").font(.system(size: 11.5)).foregroundStyle(.secondary) }
        }
    }

    private func name(of day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return "Today" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).month().day())
    }
}

// MARK: - Statement

struct SessionDetail: View {
    let session: SessionSummary
    let ledger: Ledger
    let updated: Date?
    @State private var details: Details?
    @State private var selection: String?
    @State private var evidence: Set<String> = []
    @AppStorage("billingMode") private var billingMode: BillingMode = .plan

    struct Details: Sendable {
        let statement: Statement
        let check: CostCheck
        let timeline: Timeline
        let findings: [Finding]
    }

    /// Built off the main thread, so a refresh never interrupts scrolling.
    private nonisolated static func build(_ session: String, from ledger: Ledger) async -> Details {
        Details(statement: ledger.statement(session: session), check: ledger.cost(session: session).check, timeline: ledger.timeline(session: session),
                findings: ledger.findings(session: session))
    }

    var body: some View {
        Group {
            if let details { page(details) } else { Color.clear }
        }
        .task(id: updated) { details = await Self.build(session.id, from: ledger) }
    }

    private func page(_ details: Details) -> some View {
        ScrollViewReader { page in ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.title).font(.system(size: 15, weight: .semibold)).accessibilityAddTraits(.isHeader)
                    Text("\(session.start.formatted(date: .abbreviated, time: .shortened)), \(session.end.timeIntervalSince(session.start).asDuration) from start to finish")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                    Text(billingMode.sessionCaption).font(.system(size: 12)).foregroundStyle(.secondary).padding(.top, 16)
                    Text(details.statement.totalCents.asDollars)
                        .font(.system(size: 44, weight: .semibold).monospacedDigit()).tracking(-1.2)
                    Label { Text(details.check.explanation) } icon: { Image(systemName: details.check.symbol).foregroundStyle(details.check.color) }
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                CauseTable(statement: details.statement)
                if !details.findings.isEmpty {
                    FindingsSection(findings: details.findings, timeline: details.timeline) { finding in
                        evidence = Set(finding.evidence)
                        // For an expired cache the reload matters. For repeats, start with the first.
                        selection = finding.kind == .cacheExpiry ? finding.evidence.last : finding.evidence.first
                        DispatchQueue.main.async { page.scrollTo("end", anchor: .bottom) }
                    }
                }
                TimelineSection(timeline: details.timeline, evidence: evidence, selection: $selection) {
                    // The details appear on the next layout pass.
                    DispatchQueue.main.async { page.scrollTo("end", anchor: .bottom) }
                }
                Color.clear.frame(height: 0).id("end").accessibilityHidden(true)
            }
            .textSelection(.enabled)
            .padding(28)
            .frame(maxWidth: 980, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        } }
    }
}

private struct CauseTable: View {
    let statement: Statement

    var body: some View {
        let largest = CGFloat(statement.lines.map(\.cents).max() ?? 1)
        VStack(alignment: .leading, spacing: 12) {
            Text("Where it went").font(.system(size: 14, weight: .semibold)).accessibilityAddTraits(.isHeader)
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 9) {
                GridRow {
                    Text("Cause")
                    Color.clear.frame(height: 1).accessibilityHidden(true)
                    Text("Uses").gridColumnAlignment(.trailing)
                    Text("Time").gridColumnAlignment(.trailing).help("Reply time plus tool time, including any wait for your answer or approval. Work done in parallel is counted separately.")
                    Text("Value").gridColumnAlignment(.trailing)
                }
                .font(.system(size: 11.5)).foregroundStyle(.secondary)
                Divider()
                ForEach(statement.lines, id: \.label) { line in
                    GridRow {
                        Text(line.label).lineLimit(1)
                        GeometryReader { Capsule().fill(Theme.accent).frame(width: max(4, $0.size.width * CGFloat(line.cents) / largest)) }
                            .frame(height: 5).accessibilityHidden(true)
                        Text(line.uses == 0 ? "" : line.uses.formatted()).foregroundStyle(.secondary)
                        Text(line.uses == 0 ? "" : line.elapsed.asDuration).foregroundStyle(.secondary)
                        Text(line.cents.asDollars)
                    }
                }
                Divider()
                GridRow {
                    Text("Total")
                    Color.clear.frame(height: 1).accessibilityHidden(true)
                    Text(statement.lines.reduce(0) { $0 + $1.uses }.formatted())
                    Text("")
                    Text(statement.totalCents.asDollars)
                }
                .fontWeight(.semibold)
            }
            .font(.system(size: 13).monospacedDigit())
            Text("Each reply's value goes to the tools it asked for, split evenly. Replies without a tool count as conversation.")
                .font(.system(size: 11.5)).foregroundStyle(.secondary)
        }
    }
}
