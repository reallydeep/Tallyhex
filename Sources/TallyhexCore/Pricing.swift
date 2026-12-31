// Pricing.swift: API list prices, in USD per million tokens.
import Foundation

public struct TokenCounts: Equatable, Sendable {
    public var input = 0, output = 0, cacheRead = 0, cacheWrite5m = 0, cacheWrite1h = 0

    /// Everything sent to the model, cached or not.
    public var prompt: Int { input + cacheRead + cacheWrite5m + cacheWrite1h }

    public init(input: Int = 0, output: Int = 0, cacheRead: Int = 0, cacheWrite5m: Int = 0, cacheWrite1h: Int = 0) {
        self.input = input; self.output = output; self.cacheRead = cacheRead
        self.cacheWrite5m = cacheWrite5m; self.cacheWrite1h = cacheWrite1h
    }
}

public enum Pricing {
    /// Prices checked against https://platform.claude.com/docs/en/about-claude/pricing on this date.
    public static let checkedOn = "2026-12-31"

    private struct Rate {
        let input, output, cacheRead: Double
        var fastMultiplier: Double? = nil
        var window: Int? = 1_000_000
        // Cache writes cost 1.25x input for 5 minutes and 2x input for 1 hour on every model.
    }

    private static let rates: [String: Rate] = [
        "claude-fable-5-2":  Rate(input: 8, output: 40, cacheRead: 0.20, fastMultiplier: 2),
        "claude-fable-5-1":  Rate(input: 10, output: 50, cacheRead: 0.25),
        "claude-fable-5":    Rate(input: 10, output: 50, cacheRead: 1),
        "claude-opus-5-6":   Rate(input: 4, output: 20, cacheRead: 0.20, fastMultiplier: 2),
        "claude-opus-5-5":   Rate(input: 4, output: 20, cacheRead: 0.20, fastMultiplier: 2),
        "claude-opus-5":     Rate(input: 5, output: 25, cacheRead: 0.50, fastMultiplier: 2),
        "claude-opus-4-8":   Rate(input: 5, output: 25, cacheRead: 0.50),
        "claude-opus-4-7":   Rate(input: 5, output: 25, cacheRead: 0.50),
        "claude-opus-4-6":   Rate(input: 5, output: 25, cacheRead: 0.50),
        "claude-opus-4-5":   Rate(input: 5, output: 25, cacheRead: 0.50, window: 200_000),
        "claude-sonnet-5-6": Rate(input: 2, output: 10, cacheRead: 0.10),
        "claude-sonnet-5-5": Rate(input: 2, output: 10, cacheRead: 0.10),
        "claude-sonnet-5":   Rate(input: 2, output: 10, cacheRead: 0.20),
        "claude-sonnet-4-6": Rate(input: 3, output: 15, cacheRead: 0.30),
        "claude-sonnet-4-5": Rate(input: 3, output: 15, cacheRead: 0.30, window: 200_000),
        "claude-haiku-4-5":  Rate(input: 1, output: 5, cacheRead: 0.10, window: 200_000)
    ]

    /// Haiku 5.5 is priced by prompt length. Its context size is not confirmed, so it is left unknown.
    private static func haiku55(promptTokens: Int) -> Rate {
        promptTokens > 100_000
            ? Rate(input: 0.50, output: 2.50, cacheRead: 0.05, window: nil)
            : Rate(input: 0.10, output: 0.50, cacheRead: 0.01, window: nil)
    }

    private static func rate(model: String, promptTokens: Int) -> Rate? {
        let name = model.replacingOccurrences(of: #"-\d{8}$"#, with: "", options: .regularExpression)
        return name == "claude-haiku-5-5" ? haiku55(promptTokens: promptTokens) : rates[name]
    }

    /// nil means the price is unknown. It never means free.
    public static func cost(model: String, tokens t: TokenCounts, fast: Bool = false, usOnly: Bool = false) -> Double? {
        guard let rate = rate(model: model, promptTokens: t.prompt) else { return nil }
        var usd = Double(t.input) * rate.input + Double(t.output) * rate.output + Double(t.cacheRead) * rate.cacheRead
        usd += (Double(t.cacheWrite5m) * 1.25 + Double(t.cacheWrite1h) * 2) * rate.input
        if fast {
            guard let multiplier = rate.fastMultiplier else { return nil }
            usd *= multiplier
        }
        return usd * (usOnly ? 1.1 : 1) / 1_000_000
    }

    public static func contextWindow(model: String) -> Int? { rate(model: model, promptTokens: 0)?.window }
}
