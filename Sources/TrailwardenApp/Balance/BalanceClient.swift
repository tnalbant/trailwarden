// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation
import TrailwardenCore

/// Asks a service what is left of the reader's allowance. Next to the update
/// check this is the only file that talks to the network, and it does so for one
/// reason: the reader saved a key for the service and clicked "Ask now". There is
/// no schedule.
///
/// Each question is one GET to the address fixed in `BalanceService.endpoint`,
/// with the key in the header the service documents. Nothing about the agents,
/// this Mac or the reader is in it. A redirect is refused, so a key cannot be
/// handed on to another address.
///
/// `THREATMODEL.md` documents this; CI allows the network APIs here, in the
/// update check and nowhere else in `Sources/`.
enum BalanceClient {
    static func ask(_ service: BalanceService, key: String) async throws -> [BalanceFigure] {
        #if DEBUG
            // A folder of `<service>.json` answers, to try the screens without a
            // network or a real key.
            if let folder = ProcessInfo.processInfo.environment["TRAILWARDEN_BALANCE_ANSWERS"] {
                let file = URL(fileURLWithPath: folder).appendingPathComponent("\(service.rawValue).json")
                guard let body = try? Data(contentsOf: file) else { throw BalanceProblem.unreachable }
                return try service.figures(status: 200, body: body)
            }
        #endif
        var request = URLRequest(url: service.endpoint)
        request.timeoutInterval = 10
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        // The defaults would tell the reader's languages and the version of macOS.
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        request.setValue("Trailwarden", forHTTPHeaderField: "User-Agent")

        // Ephemeral: no cookies, no cache and no stored credentials on disk.
        let session = URLSession(configuration: .ephemeral, delegate: RefuseRedirects(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let answer: (Data, URLResponse)
        do {
            answer = try await session.data(for: request)
        } catch {
            throw BalanceProblem.unreachable
        }
        guard let http = answer.1 as? HTTPURLResponse else { throw BalanceProblem.unreadable }
        return try service.figures(status: http.statusCode, body: answer.0)
    }

    private final class RefuseRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _: URLSession,
            task _: URLSessionTask,
            willPerformHTTPRedirection _: HTTPURLResponse,
            newRequest _: URLRequest) async -> URLRequest?
        {
            nil
        }
    }
}
