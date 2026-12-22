// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation
import TrailwardenCore

/// The services the reader saved a key for, what they last answered, and the
/// question itself. Shared by Settings, where the keys are, and Insights, where
/// the figures are.
@MainActor
final class BalanceBook: ObservableObject {
    @Published private(set) var services: [BalanceService] = []
    @Published private(set) var log = BalanceLog()
    @Published private(set) var problems: [BalanceService: BalanceProblem] = [:]
    @Published private(set) var isAsking = false
    /// The Keychain did not take, give or delete a key.
    @Published private(set) var keychainFailed = false

    private let file = try? BalanceLog.defaultURL()

    func reload() async {
        let file = file
        let (saved, log) = await Task.detached(priority: .utility) {
            (KeyVault.services(), file.map(BalanceLog.load) ?? BalanceLog())
        }.value
        services = BalanceService.allCases.filter(saved.contains)
        self.log = log
    }

    /// Saves a pasted key; `false` when it cannot be one or was not taken.
    @discardableResult
    func save(key: String, for service: BalanceService) async -> Bool {
        guard let key = BalanceService.cleaned(key: key) else { return false }
        let saved = await keychain { try KeyVault.save(key, for: service) }
        if saved {
            problems[service] = nil
        }
        await reload()
        return saved
    }

    /// Deletes a key and what its service answered.
    func remove(_ service: BalanceService) async {
        guard await keychain({ try KeyVault.delete(service) }) else { return }
        problems[service] = nil
        log.forget(service)
        store()
        await reload()
    }

    /// Asks every service with a key, once, side by side.
    func ask() async {
        guard !isAsking else { return }
        isAsking = true
        keychainFailed = false
        defer { isAsking = false }
        await withTaskGroup(of: (BalanceService, Result<[BalanceFigure], Error>).self) { group in
            for service in services {
                group.addTask {
                    do {
                        let key = try KeyVault.key(for: service)
                        return try await (service, .success(BalanceClient.ask(service, key: key)))
                    } catch {
                        return (service, .failure(error))
                    }
                }
            }
            for await (service, result) in group {
                switch result {
                case let .success(figures):
                    problems[service] = nil
                    log.add(BalanceReading(service: service, readAt: Date(), figures: figures))
                case let .failure(problem as BalanceProblem):
                    problems[service] = problem
                case .failure:
                    keychainFailed = true
                }
            }
        }
        store()
    }

    private func store() {
        guard let file else { return }
        try? log.save(to: file)
    }

    private func keychain(_ work: @escaping @Sendable () throws -> Void) async -> Bool {
        let worked = await Task.detached(priority: .userInitiated) { (try? work()) != nil }.value
        keychainFailed = !worked
        return worked
    }
}
