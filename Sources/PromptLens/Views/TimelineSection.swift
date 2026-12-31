// TimelineSection.swift — PromptLens
// The session drawn in lanes. Every block is one record in the log, and selecting it shows which.
import SwiftUI
import PromptLensCore

struct TimelineSection: View {
    let timeline: Timeline
    /// Blocks behind the finding being looked at.
    let evidence: Set<String>
    @Binding var selection: String?
    /// Called when a block is selected, so the page can bring its details into view.
    let onSelect: () -> Void
    @State private var zoom: CGFloat = 1
    @State private var viewport: CGFloat = 600
    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let labelWidth: CGFloat = 150

    private var selected: TimelineEvent? { timeline.events.first { $0.id == selection } }
    /// Zooming in stops at 8 points per second, where even short tool calls are easy to click.
    private var largestZoom: CGFloat { max(1, timeline.length * 8 / viewport) }
    private var tileCount: Int { max(1, Int((viewport * zoom / TimelineTile.width).rounded(.up))) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("When it happened").font(.system(size: 14, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Zoom out", systemImage: "minus.magnifyingglass") { setZoom(zoom / 2) }
                    .keyboardShortcut("-", modifiers: .command).disabled(zoom <= 1)
                Button("Zoom in", systemImage: "plus.magnifyingglass") { setZoom(zoom * 2) }
                    .keyboardShortcut("=", modifiers: .command).disabled(zoom >= largestZoom)
            }
            .labelStyle(.iconOnly)
            if timeline.events.isEmpty {
                Text("The log has no timed events for this session.").font(.system(size: 13)).foregroundStyle(.secondary)
            } else {
                lanes
                footnote
                inspector
            }
        }
    }

    private var lanes: some View {
        ScrollViewReader { scroller in
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(timeline.lanes, id: \.label) { lane in
                        Text(lane.label).lineLimit(1).truncationMode(.middle).frame(height: TimelineTile.laneHeight).help(lane.label)
                    }
                }
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .frame(width: Self.labelWidth, alignment: .leading)
                .accessibilityHidden(true)

                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 0) {
                        ForEach(0..<tileCount, id: \.self) { index in
                            TimelineTile(timeline: timeline, index: index, fullWidth: viewport * zoom, selection: selection, evidence: evidence)
                                .equatable()
                                .id(index)
                                .onTapGesture { select(at: $0, tile: index) }
                        }
                    }
                    .padding(.bottom, 12) // room for the scroll bar
                }
                .frame(height: TimelineTile.height(lanes: timeline.lanes.count) + 12)
                .background(GeometryReader { proxy in
                    Color.clear.onChange(of: proxy.size.width, initial: true) { _, width in viewport = max(100, width) }
                })
            }
            .onChange(of: selection) { old, new in
                showSelection(scroller, animated: !reduceMotion)
                if old == nil, new != nil { onSelect() }
            }
            .onChange(of: zoom) { _, _ in showSelection(scroller, animated: false) }
        }
        .padding(10)
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(isFocused ? Theme.accent : Theme.track, lineWidth: isFocused ? 2 : 1).allowsHitTesting(false))
        .focusable(interactions: .edit)
        .focusEffectDisabled()
        .focused($isFocused)
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, .home, .end], phases: [.down, .repeat]) { press in
            switch press.key {
            case .leftArrow:  selection = timeline.step(from: selection, by: -1)
            case .rightArrow: selection = timeline.step(from: selection, by: 1)
            case .upArrow:    selection = timeline.changeLane(from: selection, by: -1)
            case .downArrow:  selection = timeline.changeLane(from: selection, by: 1)
            case .home:       selection = timeline.events.first?.id
            default:          selection = timeline.events.last?.id
            }
            return .handled
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Timeline, \(timeline.events.count) events in \(timeline.lanes.count) lanes")
        .accessibilityValue(selected.map(spoken) ?? "Nothing selected")
        .accessibilityAdjustableAction { selection = timeline.step(from: selection, by: $0 == .increment ? 1 : -1) }
    }

    @ViewBuilder private var footnote: some View {
        let idle = timeline.breaks.reduce(0) { $0 + $1.duration }
        if idle > 0 {
            Text("\(timeline.breaks.count == 1 ? "The dashed line marks a stretch" : "Dashed lines mark \(timeline.breaks.count) stretches") where nothing started or finished, \(idle.asDuration) in all, drawn shorter than real time.")
                .font(.system(size: 11.5)).foregroundStyle(.secondary)
        }
    }

    // MARK: Inspector

    @ViewBuilder private var inspector: some View {
        if let event = selected {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                row("Selected", title(event))
                row("Started", event.start.formatted(date: .omitted, time: .standard))
                row("Took", event.end > event.start ? event.end.timeIntervalSince(event.start).asDuration : "No end time in the log")
                row("Value", value(event))
                if event.failed { row("Result", "Failed", color: Theme.danger) }
                row("Log record", event.id)
            }
            .font(.system(size: 13).monospacedDigit())
        } else {
            Text("Click a block, or press Tab and use the arrow keys, to see the log record behind it.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }

    private func row(_ name: String, _ value: String, color: Color = .primary) -> some View {
        GridRow {
            Text(name).foregroundStyle(.secondary).frame(width: Self.labelWidth, alignment: .leading)
            Text(value).foregroundStyle(color)
        }
        .accessibilityElement(children: .combine)
    }

    private func title(_ event: TimelineEvent) -> String {
        switch event.kind {
        case .reply:    "Reply from \(event.name)"
        case .subagent: "Subagent reply from \(event.name)"
        case .mcp, .tool: event.name
        }
    }

    private func value(_ event: TimelineEvent) -> String {
        switch event.kind {
        case .mcp, .tool: "Counted in the reply that asked for it"
        default: event.cost.map { $0.formatted(.currency(code: "USD").precision(.fractionLength(2...4))) + " at API prices" } ?? "No known price for this model"
        }
    }

    private func spoken(_ event: TimelineEvent) -> String {
        "\(title(event)), \(event.start.formatted(date: .omitted, time: .standard)), \(event.end.timeIntervalSince(event.start).asDuration)\(event.failed ? ", failed" : "")"
    }

    // MARK: Moving around

    private func setZoom(_ value: CGFloat) { zoom = min(max(1, value), largestZoom) }

    private func select(at point: CGPoint, tile: Int) {
        isFocused = true
        let x = CGFloat(tile) * TimelineTile.width + point.x
        selection = timeline.event(lane: Int(point.y / TimelineTile.laneHeight), at: x / (viewport * zoom), tolerance: 5 / (viewport * zoom))?.id
    }

    private func showSelection(_ scroller: ScrollViewProxy, animated: Bool) {
        guard zoom > 1, let selected else { return }
        let tile = min(tileCount - 1, Int(timeline.position(of: selected.start) * viewport * zoom / TimelineTile.width))
        withAnimation(animated ? .easeOut(duration: 0.2) : nil) { scroller.scrollTo(tile, anchor: .center) }
    }
}

/// One slice of the timeline. Only slices on screen exist, so zooming in never draws a huge image.
struct TimelineTile: View, Equatable {
    static let width: CGFloat = 160
    static let laneHeight: CGFloat = 24
    static func height(lanes: Int) -> CGFloat { CGFloat(lanes) * laneHeight + 20 }

    let timeline: Timeline
    let index: Int
    let fullWidth: CGFloat
    let selection: String?
    let evidence: Set<String>

    /// The last slice is cut where the session ends.
    private var tileWidth: CGFloat { min(Self.width, fullWidth - CGFloat(index) * Self.width) }

    var body: some View {
        Canvas { context, size in
            let left = CGFloat(index) * Self.width
            let x = { (position: Double) in CGFloat(position) * fullWidth - left }
            let lanesHeight = CGFloat(timeline.lanes.count) * Self.laneHeight

            for row in 1...max(1, timeline.lanes.count) {
                context.fill(Path(CGRect(x: 0, y: CGFloat(row) * Self.laneHeight - 0.5, width: size.width, height: 0.5)), with: .color(Theme.track))
            }
            for gap in timeline.breaks where x(gap.position) >= 0 && x(gap.position) < size.width {
                context.stroke(Path { $0.move(to: CGPoint(x: x(gap.position), y: 0)); $0.addLine(to: CGPoint(x: x(gap.position), y: lanesHeight)) },
                               with: .color(.secondary), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            for (row, lane) in timeline.lanes.enumerated() {
                for (event, span) in zip(lane.events, timeline.spans[row]) {
                    let start = x(span.lowerBound)
                    guard start < size.width + 4 else { break }
                    let end = max(start + 2, x(span.upperBound) - 0.5)
                    guard end > -4 else { continue }
                    let box = CGRect(x: start, y: CGFloat(row) * Self.laneHeight + 5, width: end - start, height: Self.laneHeight - 10)
                    let shape = Path(roundedRect: box, cornerRadius: min(3, box.width / 2), style: .continuous)
                    context.fill(shape, with: .color(color(event)))
                    if evidence.contains(event.id) {
                        context.stroke(Path(roundedRect: box.insetBy(dx: -2, dy: -2), cornerRadius: 4, style: .continuous), with: .color(Theme.warning), lineWidth: 1.5)
                    }
                    if event.id == selection {
                        context.stroke(Path(roundedRect: box.insetBy(dx: -2, dy: -2), cornerRadius: 4, style: .continuous), with: .color(.primary), lineWidth: 1.5)
                    }
                }
            }
            if tileWidth > 60, let time = timeline.date(at: (left + 1) / fullWidth) {
                context.draw(Text(time.formatted(date: .omitted, time: fullWidth / max(1, timeline.length) > 2 ? .standard : .shortened)).font(.system(size: 11)).foregroundStyle(.secondary),
                             at: CGPoint(x: 1, y: lanesHeight + 6), anchor: .topLeading)
            }
        }
        .frame(width: max(1, tileWidth), height: Self.height(lanes: timeline.lanes.count))
        .contentShape(Rectangle())
    }

    private func color(_ event: TimelineEvent) -> Color {
        if event.failed { return Theme.danger }
        switch event.kind {
        case .reply, .subagent: return Theme.accent
        case .tool, .mcp:       return .primary.opacity(0.42)
        }
    }
}
