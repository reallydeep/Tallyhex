// Billing.swift: says what a dollar figure means for the way someone pays.
import Foundation

public enum BillingMode: String, CaseIterable, Sendable {
    /// `plan` is a flat subscription, so usage has a value but is not a bill.
    case plan, api

    public var todayCaption: String { self == .plan ? "Worth today at API prices" : "Spent today" }
    public var sessionCaption: String { self == .plan ? "Worth at API prices" : "Spent" }
}

extension Double {
    /// Dollars as whole cents. Half a cent always rounds up, so the same amount never shows two ways.
    public var inCents: Int { Int((self * 100 + 1e-7).rounded()) }
}
