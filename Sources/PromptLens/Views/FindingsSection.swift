// FindingsSection.swift — PromptLens
// Possible waste, in plain words, each with a way to see the evidence and a way to say it was fine.
import SwiftUI
import PromptLensCore

struct FindingsSection: View {
    let findings: [Finding]
    let timeline: Timeline
    let show: (Finding) -> Void
    @AppStorage(Dismissed.key) private var dismissed = Dismissed()

    var body: some View {
        let open = findings.filter { !dismissed.ids.contains($0.id) }
        VStack(alignment: .leading, spacing: 12) {
            Text("Worth checking").font(.system(size: 14, weight: .semibold)).accessibilityAddTraits(.isHeader)
            ForEach(open) { finding in
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(finding.title).font(.system(size: 13, weight: .medium))
                        Text(finding.detail(tool: tool(of: finding))).font(.system(size: 12)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 12)
                    Text(finding.value.map { "about \($0.inCents.asDollars)" } ?? "price unknown").font(.system(size: 13).monospacedDigit())
                    Button("Show") { show(finding) }.accessibilityLabel("Show on the timeline: \(finding.title)")
                    Button("Not a problem") { dismissed.ids.insert(finding.id) }.accessibilityLabel("Not a problem: \(finding.title)")
                }
                Divider()
            }
            HStack(spacing: 6) {
                Text(open.isEmpty ? "Everything here was marked as not a problem." : "Estimates at API prices. The rules miss some waste on purpose, to avoid false alarms.")
                if open.count < findings.count {
                    Button("Show \(findings.count - open.count) hidden") { dismissed.ids.subtract(findings.map(\.id)) }.buttonStyle(.link).foregroundStyle(Theme.accent)
                }
            }
            .font(.system(size: 11.5)).foregroundStyle(.secondary)
        }
    }

    private func tool(of finding: Finding) -> String {
        timeline.events.first { $0.id == finding.evidence[0] }?.name ?? "The tool"
    }
}

extension Finding {
    var title: String {
        switch kind {
        case .retryLoop:    "Same failure \(evidence.count) times"
        case .repeatedRead: "Same file read \(evidence.count) times"
        case .cacheExpiry:  "Cache expired during a \(idle.asDuration) break"
        }
    }

    func detail(tool: String) -> String {
        switch kind {
        case .retryLoop:    "\(tool) failed with the same error each time, and no file change was seen in between."
        case .repeatedRead: "The content was the same each time."
        case .cacheExpiry:  "The conversation had to be written to the cache again, which costs far more than reusing it. Compacting before a long break makes this smaller."
        }
    }
}

/// Findings the user marked as fine. Holds only IDs.
struct Dismissed: RawRepresentable {
    static let key = "dismissedFindings"
    var ids: Set<String> = []

    init() {}
    init(rawValue: String) { ids = Set(rawValue.split(separator: "\n").map(String.init)) }
    var rawValue: String { ids.sorted().joined(separator: "\n") }
}
