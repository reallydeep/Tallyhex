// Billing.swift: says what a dollar figure means for the way someone pays.
import Foundation

public enum BillingMode: String, CaseIterable, Sendable {
    /// `plan` is a flat subscription, so usage has a value but is not a bill.
    case plan, api

    public func headline(_ usd: Double) -> String {
        let amount = String(format: "$%.2f", usd)
        return self == .plan ? "Worth \(amount) at API prices" : "Spent \(amount)"
    }
}
