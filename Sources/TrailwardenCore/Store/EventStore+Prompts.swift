// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

public extension EventStore {
    /// True when the session holds at least one user message, whatever window,
    /// agent filter or search is applied to the view. The turn view decides
    /// from this, not from the events a filtered query happens to return.
    func sessionHasUserMessage(_ sessionID: String) throws -> Bool {
        let statement = try database.prepare(
            "SELECT 1 FROM events WHERE session_id = ? AND role = 'user' LIMIT 1")
        try statement.bind([.text(sessionID)])
        return try statement.step()
    }
}
