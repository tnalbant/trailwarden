// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// One figure of a service's answer.
public enum BalanceFigure: Codable, Sendable, Equatable {
    /// How much of a rolling allowance is used. `minutes` is the window's length,
    /// `nil` when the service does not say.
    case window(minutes: Int?, usedPercent: Double, resetsAt: Date?)
    /// Money left on the account.
    case money(amount: Double, currency: String)
}

/// Why a service gave no figure.
public enum BalanceProblem: String, Error, Codable, Sendable {
    /// The service does not know the key.
    case badKey
    /// The key is good but not for this: no subscription, or another kind of key.
    case noAccess
    /// No answer: offline, too slow, or the service is busy.
    case unreachable
    /// An answer that does not look like the documented one.
    case unreadable
}

/// The services that tell what is left of an allowance or a balance.
///
/// Only those whose own documentation describes the request and that answer a
/// normal API key are here. OpenAI, Anthropic and Google show a balance only to
/// an organisation's admin key, or not at all.
public enum BalanceService: String, CaseIterable, Codable, Sendable, Identifiable {
    case opencodeGo = "opencode-go"
    case deepSeek = "deepseek"
    case openRouter = "openrouter"
    case kimi
    case miniMax = "minimax"
    case vercel
    case novita
    case synthetic

    public var id: String {
        rawValue
    }

    /// The product a key must belong to; a name, so it is not translated.
    public var name: String {
        switch self {
        case .opencodeGo: "opencode Go"
        case .deepSeek: "DeepSeek"
        case .openRouter: "OpenRouter"
        case .kimi: "Kimi API Platform"
        case .miniMax: "MiniMax M Plan"
        case .vercel: "Vercel AI Gateway"
        case .novita: "Novita AI"
        case .synthetic: "Synthetic"
        }
    }

    /// The one address a key is sent to. Constants on purpose: nothing at run
    /// time can point a key somewhere else.
    public var endpoint: URL {
        switch self {
        // opencode.ai/docs/go
        case .opencodeGo: Self.url("https://opencode.ai/inference/go/v1/usage")
        // api-docs.deepseek.com/api/get-user-balance
        case .deepSeek: Self.url("https://api.deepseek.com/user/balance")
        // openrouter.ai/docs/api/api-reference/credits/get-credits
        case .openRouter: Self.url("https://openrouter.ai/api/v1/credits")
        // platform.kimi.ai/docs/api/balance
        case .kimi: Self.url("https://api.moonshot.ai/v1/users/me/balance")
        // platform.minimax.io/docs/m-plan/usage-rules
        case .miniMax: Self.url("https://api.minimax.io/backend/account/token_plan/remains_percent")
        // vercel.com/docs/ai-gateway/sdks-and-apis/rest-api
        case .vercel: Self.url("https://ai-gateway.vercel.sh/v1/credits")
        // docs.novita.ai/api-reference/basic-get-user-balance
        case .novita: Self.url("https://api.novita.ai/openapi/v1/billing/balance/detail")
        // dev.synthetic.new/docs/synthetic/quotas
        case .synthetic: Self.url("https://api.synthetic.new/v2/quotas")
        }
    }

    /// Where the reader finds or makes a key, opened in their browser.
    public var keyPage: URL {
        switch self {
        case .opencodeGo: Self.url("https://opencode.ai/auth")
        case .deepSeek: Self.url("https://platform.deepseek.com/api_keys")
        case .openRouter: Self.url("https://openrouter.ai/settings/keys")
        case .kimi: Self.url("https://platform.kimi.ai/console/api-keys")
        case .miniMax: Self.url("https://platform.minimax.io/console/plan")
        case .vercel: Self.url("https://vercel.com/dashboard/ai-gateway/api-keys")
        case .novita: Self.url("https://novita.ai/settings/key-management")
        case .synthetic: Self.url("https://synthetic.new/user-settings/api")
        }
    }

    private static func url(_ text: StaticString) -> URL {
        guard let url = URL(string: "\(text)") else { preconditionFailure("not a URL: \(text)") }
        return url
    }

    /// A pasted key without the spaces around it, or `nil` when it cannot be one:
    /// a key goes into a header, where a line break would start another.
    public static func cleaned(key: String) -> String? {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (8 ... 512).contains(key.utf8.count),
              key.utf8.allSatisfy({ (0x21 ... 0x7E).contains($0) }) else { return nil }
        return key
    }

    // MARK: - Reading an answer

    /// What an answer says, or the problem it stands for.
    public func figures(status: Int, body: Data) throws -> [BalanceFigure] {
        switch status {
        case 200 ..< 300: break
        case 401: throw BalanceProblem.badKey
        case 402, 403: throw BalanceProblem.noAccess
        case 408, 429, 500...: throw BalanceProblem.unreachable
        default: throw BalanceProblem.unreadable
        }
        guard let json = try? JSONSerialization.jsonObject(with: body) else {
            throw BalanceProblem.unreadable
        }
        let figures = try figures(in: Answer(json))
        guard !figures.isEmpty else { throw BalanceProblem.unreadable }
        return figures
    }

    private func figures(in answer: Answer) throws -> [BalanceFigure] {
        switch self {
        case .opencodeGo:
            [("rolling", 300), ("weekly", 10080), ("monthly", 43200)].compactMap { name, minutes in
                let window = answer["usage"][name]
                return window["percent"].number.map {
                    .window(minutes: minutes, usedPercent: max(0, $0), resetsAt: window["resetsAt"].date)
                }
            }
        case .deepSeek:
            answer["balance_infos"].list.compactMap { info in
                info["currency"].text.flatMap { Self.money(info["total_balance"], $0) }
            }
        case .openRouter:
            if let bought = answer["data"]["total_credits"].number,
               let used = answer["data"]["total_usage"].number
            {
                [.money(amount: bought - used, currency: "USD")]
            } else {
                []
            }
        case .kimi:
            [Self.money(answer["data"]["available_balance"])].compactMap(\.self)
        case .miniMax:
            try miniMax(answer)
        case .vercel:
            [
                Self.money(answer["balance"]),
                Self.window(
                    300,
                    used: answer["token_pass"]["window"]["used"],
                    of: answer["token_pass"]["window"]["limit"],
                    resets: answer["token_pass"]["window"]["resets_at"].date)
            ].compactMap(\.self)
        case .novita:
            // In ten-thousandths of a dollar.
            [Self.money(answer["availableBalance"], divisor: 10000)].compactMap(\.self)
        case .synthetic:
            [Self.window(
                nil,
                used: answer["subscription"]["requests"],
                of: answer["subscription"]["limit"],
                resets: answer["subscription"]["renewsAt"].date)].compactMap(\.self)
        }
    }

    /// MiniMax answers 200 also to a wrong key and puts its own code inside.
    private func miniMax(_ answer: Answer) throws -> [BalanceFigure] {
        switch answer["base_resp"]["status_code"].number {
        case 0: break
        case 1016: throw BalanceProblem.badKey
        case 1003: throw BalanceProblem.noAccess
        default: throw BalanceProblem.unreadable
        }
        return answer["model_remains"].list.prefix(1).flatMap { pool in
            [("current_interval", "end_time", 300), ("current_weekly", "weekly_end_time", 10080)]
                .compactMap { name, end, minutes in
                    // 3 is a window without a limit.
                    guard pool["\(name)_status"].number != 3 else { return nil }
                    return Self.window(
                        minutes,
                        used: pool["\(name)_used_percent"],
                        of: pool["\(name)_total_percent"],
                        resets: pool[end].number.map { Date(timeIntervalSince1970: $0 / 1000) })
                }
        }
    }

    private static func money(
        _ amount: Answer,
        _ currency: String = "USD",
        divisor: Double = 1) -> BalanceFigure?
    {
        amount.number.map { .money(amount: $0 / divisor, currency: currency) }
    }

    private static func window(
        _ minutes: Int?,
        used: Answer,
        of limit: Answer,
        resets: Date?) -> BalanceFigure?
    {
        guard let used = used.number, let limit = limit.number, limit > 0 else { return nil }
        return .window(minutes: minutes, usedPercent: max(0, used / limit * 100), resetsAt: resets)
    }
}

/// A value somewhere in a JSON answer. Asking for something that is not there
/// gives nothing instead of failing.
private struct Answer {
    private let value: Any?

    init(_ value: Any?) {
        self.value = value
    }

    subscript(key: String) -> Answer {
        Answer((value as? [String: Any])?[key])
    }

    var list: [Answer] {
        (value as? [Any] ?? []).map(Answer.init)
    }

    var text: String? {
        value as? String
    }

    /// A number, also one written as text ("110.00", "8%").
    var number: Double? {
        let number = (value as? NSNumber)?.doubleValue
            ?? text.flatMap { Double($0.hasSuffix("%") ? String($0.dropLast()) : $0) }
        return number.flatMap { $0.isFinite ? $0 : nil }
    }

    var date: Date? {
        CodexParser.date(from: value, formatter: CodexParser.fractionalFormatter())
    }
}
