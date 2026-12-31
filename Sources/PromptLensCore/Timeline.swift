// Timeline.swift: what happened in a session and when. Every event is one record in the log.
import Foundation

public struct TimelineEvent: Equatable, Sendable, Identifiable {
    public enum Kind: Sendable { case reply, tool, mcp, subagent }
    /// The message ID or tool use ID in the log.
    public let id: String
    public let kind: Kind
    public let name: String
    public let start: Date
    public let end: Date
    public let failed: Bool
    /// API value of a reply. nil for tools, which have no price of their own, and for unpriced replies.
    public let cost: Double?
}

public struct Timeline: Equatable, Sendable {
    public struct Lane: Equatable, Sendable { public let label: String; public let events: [TimelineEvent] }
    public struct Break: Equatable, Sendable { public let position: Double; public let duration: TimeInterval }

    /// The model first, then each kind of work in the order it first appeared.
    public let lanes: [Lane]
    /// All events, oldest first.
    public let events: [TimelineEvent]
    /// Stretches where nothing started or finished. They are squeezed so they do not flatten everything else.
    public let breaks: [Break]
    /// Seconds of drawn time, with idle stretches squeezed.
    public let length: TimeInterval
    /// Where each lane's events are drawn, from 0 to 1, in the same order. Worked out once, so scrolling only draws.
    public private(set) var spans: [[ClosedRange<Double>]] = []
    /// Real moments and where they are drawn, in seconds. Everything between two marks is even.
    private let marks: [Mark]
    private struct Mark: Equatable { let date: Date; let offset: TimeInterval }

    static let longestIdle: TimeInterval = 300

    public init(lanes: [Lane]) {
        self.lanes = lanes
        events = lanes.flatMap(\.events).sorted { ($0.start, $0.id) < ($1.start, $1.id) }
        guard let first = events.first else {
            breaks = []; length = 0; marks = []
            return
        }

        let moments = events.flatMap { [$0.start, $0.end] }.sorted(), last = moments.last!
        let idle = zip(moments, moments.dropFirst()).filter { $1.timeIntervalSince($0) > Self.longestIdle }.map { (start: $0, end: $1) }
        let active = last.timeIntervalSince(first.start) - idle.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
        let squeezed = max(active, 1) * min(0.04, 0.25 / Double(max(1, idle.count)))

        var marks = [Mark(date: first.start, offset: 0)], middles: [TimeInterval] = []
        for gap in idle {
            let offset = marks.last!.offset + gap.start.timeIntervalSince(marks.last!.date)
            marks += [Mark(date: gap.start, offset: offset), Mark(date: gap.end, offset: offset + squeezed)]
            middles.append(offset + squeezed / 2)
        }
        let total = marks.last!.offset + last.timeIntervalSince(marks.last!.date)
        marks.append(Mark(date: last, offset: total))
        self.marks = marks
        length = total
        breaks = zip(idle, middles).map { Break(position: $1 / total, duration: $0.end.timeIntervalSince($0.start)) }
        spans = lanes.map { $0.events.map { position(of: $0.start)...position(of: $0.end) } }
    }

    /// Where a moment sits, from 0 at the start to 1 at the end.
    public func position(of date: Date) -> Double {
        guard length > 0, let first = marks.first, let last = marks.last, date > first.date else { return 0 }
        guard date < last.date else { return 1 }
        var low = 0, high = marks.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if marks[middle].date <= date { low = middle } else { high = middle }
        }
        let span = marks[high].date.timeIntervalSince(marks[low].date)
        let share = span > 0 ? date.timeIntervalSince(marks[low].date) / span : 0
        return (marks[low].offset + share * (marks[high].offset - marks[low].offset)) / length
    }

    /// The moment drawn at a position. Inside a squeezed stretch, time runs faster.
    public func date(at position: Double) -> Date? {
        guard let first = marks.first, let last = marks.last else { return nil }
        let offset = min(max(position, 0), 1) * length
        guard let next = marks.firstIndex(where: { $0.offset >= offset }), next > 0 else { return offset > 0 ? last.date : first.date }
        let a = marks[next - 1], b = marks[next], span = b.offset - a.offset
        return a.date.addingTimeInterval(span > 0 ? (offset - a.offset) / span * b.date.timeIntervalSince(a.date) : 0)
    }

    // MARK: Finding events

    /// The next or previous event in time. Stops at the ends.
    public func step(from id: String?, by offset: Int) -> String? {
        guard !events.isEmpty else { return nil }
        guard let index = events.firstIndex(where: { $0.id == id }) else { return events[0].id }
        return events[min(max(index + offset, 0), events.count - 1)].id
    }

    /// The event closest in time, `offset` lanes away.
    public func changeLane(from id: String?, by offset: Int) -> String? {
        guard let lane = lanes.firstIndex(where: { $0.events.contains { $0.id == id } }),
              let start = lanes[lane].events.first(where: { $0.id == id })?.start else { return step(from: nil, by: 0) }
        guard lanes.indices.contains(lane + offset) else { return id }
        return lanes[lane + offset].events.min { abs($0.start.timeIntervalSince(start)) < abs($1.start.timeIntervalSince(start)) }?.id
    }

    /// The event under a click, or the nearest one within `tolerance`.
    public func event(lane: Int, at position: Double, tolerance: Double) -> TimelineEvent? {
        guard lanes.indices.contains(lane) else { return nil }
        let distances = zip(lanes[lane].events, spans[lane]).map { ($0, max($1.lowerBound - position, position - $1.upperBound, 0)) }
        // Later events are drawn on top, so they win a tie.
        return distances.reversed().min { $0.1 < $1.1 }.flatMap { $0.1 <= tolerance ? $0.0 : nil }
    }
}

public struct SessionSummary: Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let start: Date
    public let end: Date
    public let cents: Int
}

extension Ledger {
    /// Sessions with activity since `from`, most recent first.
    public func sessions(from: Date) -> [SessionSummary] {
        Dictionary(grouping: calls.values, by: \.sessionID).compactMap { id, calls in
            let end = calls.map { $0.end ?? $0.timestamp }.max()!
            guard end >= from else { return nil }
            return SessionSummary(id: id, title: title(session: id), start: calls.map { $0.start ?? $0.timestamp }.min()!, end: end,
                                  cents: cost(session: id).total.inCents)
        }
        .sorted { ($0.end, $0.id) > ($1.end, $1.id) }
    }

    public func timeline(session: String) -> Timeline {
        var lanes: [String: [TimelineEvent]] = [:]
        for call in calls.values where call.sessionID == session {
            let agentLane = Cause.subagent(call.agent ?? "").label
            lanes[call.isSubagent ? agentLane : "Model", default: []].append(
                TimelineEvent(id: call.id, kind: call.isSubagent ? .subagent : .reply, name: call.model, start: call.start ?? call.timestamp,
                              end: call.end ?? call.timestamp, failed: false, cost: call.cost))
            for (id, tool) in call.tools {
                lanes[call.isSubagent ? agentLane : Cause(tool: tool.name).label, default: []].append(
                    TimelineEvent(id: id, kind: tool.name.hasPrefix("mcp__") ? .mcp : .tool, name: tool.name, start: tool.start,
                                  end: max(tool.start, results[id]?.end ?? tool.start), failed: results[id]?.failed ?? false, cost: nil))
            }
        }
        return Timeline(lanes: lanes.map { label, events in Timeline.Lane(label: label, events: events.sorted { ($0.start, $0.id) < ($1.start, $1.id) }) }
            .sorted { a, b in
                if (a.label == "Model") != (b.label == "Model") { return a.label == "Model" }
                return (a.events[0].start, a.label) < (b.events[0].start, b.label)
            })
    }
}
