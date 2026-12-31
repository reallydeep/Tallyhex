// PopoverView.swift — PromptLens
// The main menu bar popover. Fully native SwiftUI.
import SwiftUI
import PromptLensCore

struct PopoverView: View {

    @ObservedObject var engine: UsageEngine
    @AppStorage("billingMode") private var billingMode: BillingMode = .plan

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.2)
            VStack(spacing: 10) {
                if let error = engine.logError { notice(error, color: .red) }
                valueCard
                contextHealthCard
                tokenUsageCard
                if engine.unreadableLines > 0 {
                    notice("\(engine.unreadableLines) log lines could not be read. Claude Code may have changed its format.", color: .orange)
                }
            }
            .padding(14)
        }
        .frame(width: 340)
        .background(.ultraThinMaterial)
    }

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

    // MARK: - Value

    var valueCard: some View {
        PLCard {
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel("Today")
                Text(billingMode.headline(engine.today.cost))
                    .font(.system(size: 18, weight: .semibold).monospacedDigit())
                Text("\(engine.today.sessions) sessions. Yesterday: \(engine.yesterday.cost, format: .currency(code: "USD"))")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
                if !engine.today.unpriced.isEmpty {
                    let calls = engine.today.unpriced.values.reduce(0, +)
                    Text("Price missing for \(engine.today.unpriced.keys.sorted().joined(separator: ", ")). \(calls) calls are left out of this total.")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                }
                if let session = engine.latestSession {
                    Divider().opacity(0.3)
                    HStack {
                        Text("Current session")
                        Spacer()
                        Text(session.total, format: .currency(code: "USD")).fontWeight(.medium)
                    }
                    .font(.system(size: 12).monospacedDigit())
                    Text(session.check.explanation)
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(session.check == .disagrees ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Context

    var contextHealthCard: some View {
        PLCard {
            HStack(spacing: 14) {
                if let context = engine.context, let window = context.window {
                    ContextRingView(percentage: min(100, Double(context.used) / Double(window) * 100), status: engine.contextHealthStatus)
                        .frame(width: 52, height: 52)
                }
                VStack(alignment: .leading, spacing: 3) {
                    SectionLabel("Context")
                    if let context = engine.context {
                        Text("\(context.used.formatted()) tokens").font(.system(size: 14, weight: .semibold).monospacedDigit())
                        if let window = context.window {
                            Text("of \(window.formatted())").font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                        }
                    } else {
                        Text("No session yet").font(.system(size: 14)).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if engine.context != nil { StatusPill(status: engine.contextHealthStatus) }
            }
        }
    }

    // MARK: - Tokens

    var tokenUsageCard: some View {
        PLCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel("Tokens today")
                let tokens = engine.today.tokens
                let written = tokens.cacheWrite5m + tokens.cacheWrite1h
                let largest = max(tokens.input, tokens.output, tokens.cacheRead, written, 1)
                TokenRowView(label: "Input", value: tokens.input, max: largest, color: .blue)
                TokenRowView(label: "Output", value: tokens.output, max: largest, color: .green)
                TokenRowView(label: "Cache read", value: tokens.cacheRead, max: largest, color: .purple)
                TokenRowView(label: "Cache write", value: written, max: largest, color: .orange)
            }
        }
    }

    // MARK: - Helpers

    func notice(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    func openSettings() {
        NotificationCenter.default.post(name: .openSettings, object: nil)
    }
}

extension CostCheck {
    var explanation: String {
        switch self {
        case .notChecked:            "Claude Code has not recorded a total to check against yet."
        case .matches:               "Within 1% of Claude Code's own total."
        case .notItemized(let usd):  "Includes \(usd.formatted(.currency(code: "USD"))) that Claude Code recorded but did not itemize."
        case .disagrees:             "Higher than Claude Code's own total. Treat this as an estimate."
        }
    }
}

// MARK: - Sub-components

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
            Text(value.formatted())
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .frame(width: 84, alignment: .trailing)
        }
    }
}
