// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import SwiftUI
import TrailwardenCore

/// What the services with a saved key say is left, and the button that asks
/// them. Not there at all until the reader saved a key in Settings.
struct BalanceCard: View {
    @AppStorage(LocalizationStore.defaultsKey) private var language = AppLanguage.system.rawValue
    @ObservedObject var book: BalanceBook

    var body: some View {
        // A stack, not a `Group`: SwiftUI never starts the `.task` of an empty
        // `Group`, and this is empty until the task has run.
        VStack(alignment: .leading, spacing: QuotaCard.gap) {
            if !book.services.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(text: L(.balanceTitle), trailing: L(.balanceOnClick))
                    ForEach(book.services) { service in
                        rows(service)
                    }
                    HStack(spacing: 10) {
                        Button(L(book.isAsking ? .balanceAsking : .balanceAsk)) {
                            Task { await book.ask() }
                        }
                        .disabled(book.isAsking)
                        if book.keychainFailed {
                            problem(L(.balanceKeychainFailed))
                        }
                    }
                    .controlSize(.small)
                }
                Hairline()
            }
        }
        .padding(.bottom, book.services.isEmpty ? 0 : QuotaCard.gap)
        .task { await book.reload() }
    }

    @ViewBuilder
    private func rows(_ service: BalanceService) -> some View {
        let reading = book.log.latest(service)
        if let reading {
            ForEach(reading.figures.indices, id: \.self) { index in
                row(service, reading.figures[index], readAt: reading.readAt)
            }
        }
        if let problem = book.problems[service] {
            HStack(spacing: 10) {
                if reading == nil {
                    name(service, caption: nil)
                }
                self.problem(problem.text)
            }
        } else if reading == nil {
            HStack(spacing: 10) {
                name(service, caption: nil)
                Text(L(.balanceNotAsked))
                    .font(Tokens.Typography.font(.callout))
                    .foregroundStyle(Tokens.Palette.secondary)
            }
        }
    }

    private func row(_ service: BalanceService, _ figure: BalanceFigure, readAt: Date) -> some View {
        HStack(spacing: 10) {
            switch figure {
            case let .window(minutes, percent, resets):
                name(service, caption: minutes.map(QuotaFormat.length) ?? L(.balancePlan))
                FullnessBar(percent: percent)
                // A window nothing was used of has not started, so its reset time
                // only says how long it is.
                timing(percent > 0 ? resets.map { QuotaFormat.reset($0) } : nil, readAt: readAt)
            case let .money(amount, currency):
                name(service, caption: L(.balanceAccount))
                Text(money(amount, currency))
                    .font(Tokens.Typography.font(.body, weight: .medium))
                    .foregroundStyle(amount > 0 ? Tokens.Palette.ink : Tokens.Palette.accentText)
                Spacer(minLength: 8)
                timing(
                    book.log.runsOut(service, currency: currency).map {
                        Lf(.balanceRunsOut, [DateText.date($0, locale: LocalizationStore.current.locale)])
                    },
                    readAt: readAt)
            }
        }
    }

    /// "$12.34 left"; below zero there is nothing left to speak of.
    private func money(_ amount: Double, _ currency: String) -> String {
        let text = NumberText.money(amount, currency: currency, locale: LocalizationStore.current.locale)
        return amount < 0 ? text : Lf(.balanceLeft, [text])
    }

    private func name(_ service: BalanceService, caption: String?) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(service.name)
                .font(Tokens.Typography.font(.body, weight: .medium))
            if let caption {
                Text(caption)
                    .font(Tokens.Typography.font(.caption))
                    .foregroundStyle(Tokens.Palette.secondary)
            }
        }
        .frame(minWidth: Tokens.Metrics.scaled(140), alignment: .leading)
    }

    private func timing(_ first: String?, readAt: Date) -> some View {
        Text([first, Lf(.quotaAsOf, [QuotaFormat.date(readAt)])].compactMap(\.self).joined(separator: "\n"))
            .font(Tokens.Typography.font(.caption))
            .foregroundStyle(Tokens.Palette.secondary)
            .multilineTextAlignment(.trailing)
            .fixedSize(horizontal: false, vertical: true)
            .frame(minWidth: Tokens.Metrics.scaled(150), alignment: .trailing)
    }

    private func problem(_ text: String) -> some View {
        Text(text)
            .font(Tokens.Typography.font(.callout))
            .foregroundStyle(Tokens.Palette.accentText)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private extension BalanceProblem {
    var text: String {
        switch self {
        case .badKey: L(.balanceBadKey)
        case .noAccess: L(.balanceNoAccess)
        case .unreachable: L(.balanceUnreachable)
        case .unreadable: L(.balanceUnreadable)
        }
    }
}
