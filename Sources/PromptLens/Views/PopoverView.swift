// PopoverView.swift — PromptLens
// The main menu bar popover. Fully native SwiftUI.
import SwiftUI

struct PopoverView: View {

    @StateObject private var engine = UsageEngine()

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                header
                Divider().opacity(0.2)
                VStack(spacing: 10) {
                    contextHealthCard
                    tokenUsageCard
                    rateLimitsCard
                    HStack(spacing: 10) { costCard; efficiencyCard }
                    insightCard
                    sessionComparisonCard
                }
                .padding(14)
            }
        }
        .frame(width: 340)
        .background(.ultraThinMaterial)
        .task { engine.startMonitoring() }
        .onDisappear { engine.stopMonitoring() }
    }

    // ─────────────────────────────────────────
    // MARK: - Header
    // ─────────────────────────────────────────

    var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "hexagon.fill")
                .font(.system(size: 14))
                .foregroundStyle(.purple)
            Text("PromptLens")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
            Spacer()
            if let ts = engine.lastRefreshed {
                Text(ts, style: .relative)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            refreshButton
            settingsButton
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    var refreshButton: some View {
        Button { Task { await engine.refresh() } } label: {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 12))
                .rotationEffect(.degrees(engine.isLoading ? 360 : 0))
                .animation(engine.isLoading
                           ? .linear(duration: 0.8).repeatForever(autoreverses: false)
                           : .default, value: engine.isLoading)
        }
        .buttonStyle(.plain)
        .padding(6)
    }

    var settingsButton: some View {
        Button { openSettings() } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 12))
        }
        .buttonStyle(.plain)
        .padding(6)
    }

    // ─────────────────────────────────────────
    // MARK: - Context Health
    // ─────────────────────────────────────────

    var contextHealthCard: some View {
        PLCard {
            HStack(spacing: 14) {
                ContextRingView(
                    percentage: engine.latestSession?.contextPercentage ?? 0,
                    status: engine.contextHealthStatus
                )
                .frame(width: 60, height: 60)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Context window")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                    if let s = engine.latestSession {
                        Text("\(Int(s.contextPercentage))% used")
                            .font(.system(size: 18, weight: .semibold))
                        Text("\(s.contextTokens.formatted(.number)) / \(s.maxContextTokens.formatted(.number)) tokens")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("No active session")
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                    }
                    StatusPill(status: engine.contextHealthStatus)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    if let session = engine.latestSession {
                        Text(session.model)
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                        Text("\(engine.activeSessions.count) sessions today")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
    }

    // ─────────────────────────────────────────
    // MARK: - Token Usage
    // ─────────────────────────────────────────

    var tokenUsageCard: some View {
        PLCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel("Token usage — today")
                let maxVal = max(engine.todayTotalInputTokens, engine.todayTotalOutputTokens, engine.todayTotalCacheReadTokens, 1)
                TokenRowView(label: "Input",       value: engine.todayTotalInputTokens,      max: maxVal, color: .blue)
                TokenRowView(label: "Output",      value: engine.todayTotalOutputTokens,     max: maxVal, color: .green)
                TokenRowView(label: "Cache read",  value: engine.todayTotalCacheReadTokens,  max: maxVal, color: .purple)
                TokenRowView(label: "Cache write", value: engine.todayTotalCacheWriteTokens, max: maxVal, color: .orange)
                Divider().opacity(0.3)
                HStack {
                    Text("Total")
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                    Text(formatTokens(engine.todayTotalTokens))
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                }
            }
        }
    }

    // ─────────────────────────────────────────
    // MARK: - Rate Limits
    // ─────────────────────────────────────────

    var rateLimitsCard: some View {
        PLCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel("Rate limits — Claude")
                if let claudeLimit = engine.rateLimits[.claude] {
                    RateLimitRow(
                        label: "5-hr burst",
                        usedPct: claudeLimit.burstUsedPercentage,
                        resetIn: claudeLimit.burstResetIn
                    )
                    RateLimitRow(
                        label: "7-day cap",
                        usedPct: claudeLimit.sustainedUsedPercentage,
                        resetIn: claudeLimit.sustainedResetIn
                    )
                } else {
                    Text("Set ANTHROPIC_API_KEY in Settings to track limits")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // ─────────────────────────────────────────
    // MARK: - Cost + Efficiency
    // ─────────────────────────────────────────

    var costCard: some View {
        PLCard {
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel("Cost today")
                Text(String(format: "$%.2f", engine.todayCost))
                    .font(.system(size: 22, weight: .semibold).monospacedDigit())
                Text(String(format: "~$%.0f/mo projected", engine.projectedDailyCost * 30))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Divider().opacity(0.3)
                if let delta = engine.sessionComparison.costDelta {
                    HStack(spacing: 3) {
                        Image(systemName: delta >= 0 ? "arrow.up" : "arrow.down")
                            .font(.system(size: 9))
                        Text(String(format: "$%.2f vs yesterday", abs(delta)))
                            .font(.system(size: 10))
                    }
                    .foregroundStyle(delta >= 0 ? .orange : .green)
                }
            }
        }
    }

    var efficiencyCard: some View {
        PLCard {
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel("Efficiency")
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(engine.efficiencyScore.score)")
                        .font(.system(size: 26, weight: .bold).monospacedDigit())
                        .foregroundStyle(gradeColor(engine.efficiencyScore.score))
                    Text("/100")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(gradeColor(engine.efficiencyScore.score))
                }
                Text("Grade \(engine.efficiencyScore.grade)")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Divider().opacity(0.3)
                let cacheRate = engine.todayTotalInputTokens > 0
                    ? Int(Double(engine.todayTotalCacheReadTokens) / Double(engine.todayTotalInputTokens + engine.todayTotalCacheReadTokens) * 100)
                    : 0
                Text("Cache hit: \(cacheRate)%")
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.purple)
            }
        }
    }

    // ─────────────────────────────────────────
    // MARK: - Insights
    // ─────────────────────────────────────────

    var insightCard: some View {
        PLCard {
            VStack(alignment: .leading, spacing: 0) {
                SectionLabel("Smart insights")
                    .padding(.bottom, 8)
                if engine.efficiencyScore.insights.isEmpty {
                    Text("Insights will appear once you start a session")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(engine.efficiencyScore.insights) { insight in
                        InsightRow(insight: insight)
                    }
                }
            }
        }
    }

    // ─────────────────────────────────────────
    // MARK: - Session Comparison
    // ─────────────────────────────────────────

    var sessionComparisonCard: some View {
        PLCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel("Today vs yesterday")
                let comp = engine.sessionComparison
                HStack {
                    ComparisonColumn(
                        label: "Tokens",
                        today: formatTokens(comp.today?.totalTokens ?? 0),
                        delta: comp.tokenDelta.map { Double($0) }
                    )
                    Divider().frame(height: 40).opacity(0.3)
                    ComparisonColumn(
                        label: "Cost",
                        today: String(format: "$%.2f", comp.today?.totalCostUSD ?? 0),
                        delta: comp.costDelta
                    )
                    Divider().frame(height: 40).opacity(0.3)
                    ComparisonColumn(
                        label: "Sessions",
                        today: "\(comp.today?.sessionCount ?? 0)",
                        delta: comp.sessionDelta.map { Double($0) }
                    )
                }
            }
        }
    }

    // ─────────────────────────────────────────
    // MARK: - Helpers
    // ─────────────────────────────────────────

    func formatTokens(_ n: Int) -> String { _formatTokens(n) }

    func gradeColor(_ score: Int) -> Color {
        switch score {
        case 80...: .green
        case 60...: .yellow
        case 40...: .orange
        default:    .red
        }
    }

    func openSettings() {
        NotificationCenter.default.post(name: .openSettings, object: nil)
    }
}

// ─────────────────────────────────────────
// MARK: - Helpers
// ─────────────────────────────────────────

private func _formatTokens(_ n: Int) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.groupingSeparator = ","
    return formatter.string(from: NSNumber(value: n)) ?? "\(n)"
}

// ─────────────────────────────────────────
// MARK: - Sub-components
// ─────────────────────────────────────────

struct PLCard<Content: View>: View {
    let content: () -> Content
    init(@ViewBuilder content: @escaping () -> Content) { self.content = content }
    var body: some View {
        content()
            .padding(12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
    }
}

struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .kerning(0.4)
    }
}

struct ContextRingView: View {
    let percentage: Double
    let status: ContextHealthStatus

    var ringColor: Color {
        switch status {
        case .healthy:  .green
        case .moderate: .yellow
        case .warning:  .orange
        case .critical: .red
        case .unknown:  .gray
        }
    }

    var body: some View {
        ZStack {
            Circle().stroke(ringColor.opacity(0.15), lineWidth: 6)
            Circle()
                .trim(from: 0, to: percentage / 100)
                .stroke(ringColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut(duration: 0.6), value: percentage)
            Text("\(Int(percentage))%")
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
        }
    }
}

struct StatusPill: View {
    let status: ContextHealthStatus
    var pillColor: Color {
        switch status {
        case .healthy:  .green
        case .moderate: .yellow
        case .warning:  .orange
        case .critical: .red
        case .unknown:  .gray
        }
    }
    var body: some View {
        Text(status.label)
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(pillColor.opacity(0.15))
            .foregroundStyle(pillColor)
            .clipShape(Capsule())
    }
}

struct TokenRowView: View {
    let label: String; let value: Int; let max: Int; let color: Color
    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label).font(.system(size: 12)).foregroundStyle(.secondary)
            Spacer()
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2).fill(color.opacity(0.12)).frame(height: 4)
                    RoundedRectangle(cornerRadius: 2).fill(color)
                        .frame(width: max > 0 ? g.size.width * CGFloat(value) / CGFloat(max) : 0, height: 4)
                        .animation(.easeOut, value: value)
                }
            }
            .frame(width: 70, height: 4)
            Text(_formatTokens(value))
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .frame(width: 70, alignment: .trailing)
        }
    }
}

struct RateLimitRow: View {
    let label: String; let usedPct: Double; let resetIn: TimeInterval
    var barColor: Color {
        switch usedPct {
        case ..<50: .green
        case ..<75: .yellow
        case ..<90: .orange
        default:    .red
        }
    }
    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text(label).font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "%.0f%%", usedPct))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                Text("· resets \(RateLimit.formatTimeInterval(resetIn))")
                    .font(.system(size: 10)).foregroundStyle(.tertiary)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3).fill(barColor.opacity(0.1)).frame(height: 5)
                    RoundedRectangle(cornerRadius: 3).fill(barColor)
                        .frame(width: g.size.width * CGFloat(usedPct / 100), height: 5)
                        .animation(.easeOut, value: usedPct)
                }
            }
            .frame(height: 5)
        }
    }
}

struct InsightRow: View {
    let insight: EfficiencyScore.Insight
    var color: Color {
        switch insight.severity {
        case .info:     .blue
        case .warning:  .orange
        case .critical: .red
        }
    }
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: insight.icon)
                .font(.system(size: 11))
                .foregroundStyle(color)
                .frame(width: 16, alignment: .center)
                .padding(.top, 1)
            Text(insight.message)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 5)
        .overlay(alignment: .bottom) {
            Divider().opacity(0.2)
        }
    }
}

struct ComparisonColumn: View {
    let label: String; let today: String; let delta: Double?
    var body: some View {
        VStack(spacing: 2) {
            Text(label).font(.system(size: 10)).foregroundStyle(.tertiary)
            Text(today).font(.system(size: 14, weight: .semibold).monospacedDigit())
            if let delta {
                HStack(spacing: 2) {
                    Image(systemName: delta >= 0 ? "arrow.up" : "arrow.down").font(.system(size: 8))
                    Text(delta >= 0 ? "more" : "less").font(.system(size: 9))
                }
                .foregroundStyle(delta >= 0 ? .orange : .green)
            }
        }
        .frame(maxWidth: .infinity)
    }
}
