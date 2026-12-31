// Theme.swift — PromptLens
// One violet accent on neutral surfaces. Amber and red are only for status.
import SwiftUI

enum Theme {
    static let accent  = adaptive(dark: 0xA99BD0, light: 0x66569B)
    static let surface = adaptive(dark: 0x1D1D20, light: 0xFAFAFB)
    static let track   = Color.primary.opacity(0.09)
    static let muted   = Color.primary.opacity(0.24)
    static let warning = adaptive(dark: 0xD9A95B, light: 0x8F5F0C)
    static let danger  = adaptive(dark: 0xDD8078, light: 0xB0453C)
    static let good    = adaptive(dark: 0x82B592, light: 0x2F7547)

    static let innerRadius: CGFloat = 18
    static let gap: CGFloat = 8

    private static func adaptive(dark: Int, light: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

extension View {
    /// Liquid Glass on macOS 26, a standard bordered button before that.
    @ViewBuilder func glassButton() -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) { buttonStyle(.glass) } else { buttonStyle(.bordered) }
        #else
        buttonStyle(.bordered)
        #endif
    }
}

extension Int {
    /// Cents as dollars.
    var asDollars: String { (Double(self) / 100).formatted(.currency(code: "USD")) }
}

extension TimeInterval {
    /// "41m 18s", or "0.4s" for anything short.
    var asDuration: String {
        if self < 10 { return formatted(.number.precision(.fractionLength(self < 0.05 ? 0 : 1))) + "s" }
        return Duration.seconds(self).formatted(.units(allowed: [.days, .hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2))
    }
}
