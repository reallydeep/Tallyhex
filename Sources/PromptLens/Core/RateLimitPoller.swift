// RateLimitPoller.swift — PromptLens
// Makes a lightweight API call to read rate limit headers. Data stays local.
import Foundation
import Security

actor RateLimitPoller {

    // ─────────────────────────────────────────
    // MARK: - Public
    // ─────────────────────────────────────────

    func fetch(for provider: AIProvider) async throws -> RateLimit {
        switch provider {
        case .claude:  return try await fetchClaudeRateLimit()
        case .openai:  return try await fetchOpenAIRateLimit()
        case .gemini:  return try await fetchGeminiRateLimit()
        }
    }

    // ─────────────────────────────────────────
    // MARK: - Claude
    // Claude Code sets the ANTHROPIC_API_KEY env var; read from keychain in production.
    // ─────────────────────────────────────────

    private func fetchClaudeRateLimit() async throws -> RateLimit {
        guard let apiKey = keychainRead(key: "promptlens.anthropic_api_key")
                            ?? ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"],
              !apiKey.isEmpty else {
            throw PLError.missingAPIKey(provider: .claude)
        }

        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        // Minimal 1-token probe to read response headers cheaply
        let body: [String: Any] = [
            "model": "claude-haiku-4-5-20251001",
            "max_tokens": 1,
            "messages": [["role": "user", "content": "."]]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 10

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw PLError.invalidResponse
        }

        let headers = http.allHeaderFields as? [String: String] ?? [:]

        // Parse Anthropic rate-limit headers
        let burstRemaining     = Int(headers["anthropic-ratelimit-requests-remaining"] ?? "0") ?? 0
        let burstLimit         = Int(headers["anthropic-ratelimit-requests-limit"]     ?? "0") ?? 0
        let burstResetStr      = headers["anthropic-ratelimit-requests-reset"] ?? ""
        let sustainedRemaining = Int(headers["anthropic-ratelimit-tokens-remaining"]  ?? "0") ?? 0
        let sustainedLimit     = Int(headers["anthropic-ratelimit-tokens-limit"]      ?? "0") ?? 0
        let sustainedResetStr  = headers["anthropic-ratelimit-tokens-reset"]          ?? ""

        let burstResetAt     = parseDate(burstResetStr)     ?? Date().addingTimeInterval(5 * 3600)
        let sustainedResetAt = parseDate(sustainedResetStr) ?? Date().addingTimeInterval(7 * 86400)

        return RateLimit(
            provider:            .claude,
            burstRemaining:      burstRemaining,
            burstLimit:          burstLimit,
            burstResetAt:        burstResetAt,
            sustainedRemaining:  sustainedRemaining,
            sustainedLimit:      sustainedLimit,
            sustainedResetAt:    sustainedResetAt,
            fetchedAt:           Date()
        )
    }

    // ─────────────────────────────────────────
    // MARK: - OpenAI
    // ─────────────────────────────────────────

    private func fetchOpenAIRateLimit() async throws -> RateLimit {
        guard let apiKey = keychainRead(key: "promptlens.openai_api_key")
                            ?? ProcessInfo.processInfo.environment["OPENAI_API_KEY"],
              !apiKey.isEmpty else {
            throw PLError.missingAPIKey(provider: .openai)
        }

        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!)
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 10

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw PLError.invalidResponse
        }

        let headers = http.allHeaderFields as? [String: String] ?? [:]

        let burstRemaining     = Int(headers["x-ratelimit-remaining-requests"] ?? "0") ?? 0
        let burstLimit         = Int(headers["x-ratelimit-limit-requests"]     ?? "0") ?? 0
        let sustainedRemaining = Int(headers["x-ratelimit-remaining-tokens"]   ?? "0") ?? 0
        let sustainedLimit     = Int(headers["x-ratelimit-limit-tokens"]       ?? "0") ?? 0

        return RateLimit(
            provider:            .openai,
            burstRemaining:      burstRemaining,
            burstLimit:          max(burstLimit, 1),
            burstResetAt:        Date().addingTimeInterval(60),
            sustainedRemaining:  sustainedRemaining,
            sustainedLimit:      max(sustainedLimit, 1),
            sustainedResetAt:    Date().addingTimeInterval(60),
            fetchedAt:           Date()
        )
    }

    // ─────────────────────────────────────────
    // MARK: - Gemini (placeholder)
    // ─────────────────────────────────────────

    private func fetchGeminiRateLimit() async throws -> RateLimit {
        // Gemini exposes limits differently — currently returns generous defaults
        return RateLimit(
            provider:            .gemini,
            burstRemaining:      60,
            burstLimit:          60,
            burstResetAt:        Date().addingTimeInterval(60),
            sustainedRemaining:  1_000_000,
            sustainedLimit:      1_000_000,
            sustainedResetAt:    Date().addingTimeInterval(86400),
            fetchedAt:           Date()
        )
    }

    // ─────────────────────────────────────────
    // MARK: - Helpers
    // ─────────────────────────────────────────

    private func keychainRead(key: String) -> String? {
        let query: [CFString: Any] = [
            kSecClass:       kSecClassGenericPassword,
            kSecAttrAccount: key,
            kSecReturnData:  true,
            kSecMatchLimit:  kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8),
              !value.isEmpty else { return nil }
        return value
    }

    private func parseDate(_ str: String) -> Date? {
        guard !str.isEmpty else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: str) ?? ISO8601DateFormatter().date(from: str)
    }
}

// ─────────────────────────────────────────
// MARK: - PromptLens Errors
// ─────────────────────────────────────────

enum PLError: LocalizedError {
    case missingAPIKey(provider: AIProvider)
    case invalidResponse
    case logReadFailure(reason: String)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey(let p):    "No API key found for \(p.displayName). Set it in Settings."
        case .invalidResponse:         "Received an unexpected API response."
        case .logReadFailure(let r):   "Log read failed: \(r)"
        }
    }
}
