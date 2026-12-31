// Billing.swift: says what a dollar figure means for the way someone pays.
import Foundation

public enum BillingMode: String, CaseIterable, Sendable {
    /// `plan` is a flat subscription, so usage has a value but is not a bill.
    case plan, api

    public var todayCaption: String { self == .plan ? "Worth today at API prices" : "Spent today" }
}
