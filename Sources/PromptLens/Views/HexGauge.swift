// HexGauge.swift — PromptLens
// The logo hexagon, filled clockwise from the top by how full the context window is.
import SwiftUI

struct HexGauge: View {
    let context: Snapshot.Context?
    let health: ContextHealthStatus
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fraction: Double? {
        guard let context, let window = context.window else { return nil }
        return min(1, Double(context.used) / Double(window))
    }
    private var color: Color {
        switch health {
        case .warning:  Theme.warning
        case .critical: Theme.danger
        default:        Theme.accent
        }
    }
    private var label: String {
        if let fraction { return fraction.formatted(.percent.precision(.fractionLength(0))) }
        return context?.used.formatted(.number.notation(.compactName)) ?? ""
    }
    private var spokenLabel: String {
        guard let context else { return "Context: no session yet" }
        guard let window = context.window else { return "Context: \(context.used.formatted()) tokens" }
        return "Context \(label) full, \(context.used.formatted()) of \(window.formatted()) tokens"
    }

    var body: some View {
        let stroke = StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round)
        ZStack {
            Hexagon().stroke(Theme.track, style: stroke)
            Hexagon().trim(from: 0, to: fraction ?? 0).stroke(color, style: stroke)
                .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.15), value: fraction)
            Text(label).font(.system(size: 12, weight: .semibold).monospacedDigit())
        }
        .frame(width: 50, height: 54)
        .help(spokenLabel)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
    }
}

struct Hexagon: Shape {
    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: 2.5, dy: 2.5)
        let corners = [CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.maxX, y: r.minY + r.height / 4), CGPoint(x: r.maxX, y: r.maxY - r.height / 4),
                       CGPoint(x: r.midX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY - r.height / 4), CGPoint(x: r.minX, y: r.minY + r.height / 4)]
        return Path { path in
            path.addLines(corners)
            path.closeSubpath()
        }
    }
}
