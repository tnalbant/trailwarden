// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import SwiftUI
import TrailwardenCore

/// Settings › Remaining allowance: the keys. A key goes in once and is never
/// shown again; it can only be deleted or replaced.
struct BalanceSection: View {
    @ObservedObject var book: BalanceBook
    @State private var service: BalanceService?
    @State private var key = ""
    @State private var invalid = false

    private var open: [BalanceService] {
        BalanceService.allCases.filter { !book.services.contains($0) }
    }

    /// The picked service, or the first one still without a key.
    private var picked: BalanceService? {
        service.flatMap { open.contains($0) ? $0 : nil } ?? open.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: L(.balanceTitle))
            ForEach(book.services) { service in
                HStack(spacing: 10) {
                    Text(service.name)
                        .font(Tokens.Typography.font(.body, weight: .medium))
                        .frame(minWidth: Tokens.Metrics.scaled(140), alignment: .leading)
                    Text(L(.balanceKeySaved))
                        .font(Tokens.Typography.font(.codeSmall))
                        .foregroundStyle(Tokens.Palette.secondary)
                    Button(L(.balanceDeleteKey)) {
                        Task { await book.remove(service) }
                    }
                    .controlSize(.small)
                }
            }
            if let picked {
                addRow(picked)
            }
            if invalid || book.keychainFailed {
                Text(L(invalid ? .balanceKeyInvalid : .balanceKeychainFailed))
                    .font(Tokens.Typography.font(.caption, weight: .medium))
                    .foregroundStyle(Tokens.Palette.accentText)
            }
            Text(L(.balanceHint))
                .font(Tokens.Typography.font(.caption))
                .foregroundStyle(Tokens.Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .task { await book.reload() }
    }

    private func addRow(_ picked: BalanceService) -> some View {
        HStack(spacing: 8) {
            Picker(L(.balanceService), selection: Binding(get: { picked }, set: { service = $0 })) {
                ForEach(open) { service in
                    Text(service.name).tag(service)
                }
            }
            .labelsHidden()
            .fixedSize()
            SecureField(L(.balanceKey), text: $key)
                .textFieldStyle(.roundedBorder)
                .frame(width: 220)
                .onSubmit { save(picked) }
            Button(L(.balanceSaveKey)) { save(picked) }
                .disabled(key.isEmpty)
            Link(L(.balanceKeyPage), destination: picked.keyPage)
                .font(Tokens.Typography.font(.caption))
                .foregroundStyle(Tokens.Palette.accentText)
        }
        .controlSize(.small)
    }

    private func save(_ picked: BalanceService) {
        guard BalanceService.cleaned(key: key) != nil else {
            invalid = true
            return
        }
        invalid = false
        let pasted = key
        key = ""
        Task { await book.save(key: pasted, for: picked) }
    }
}
