// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

public extension EventStore {
    /// `TRAILWARDEN_DB=<path>` points the app, the CLI and the MCP server at
    /// another index — a demo, or a copy for a bug report — so trying something
    /// out never writes into the real one. An explicit `--db` still wins.
    static var environmentOverride: URL? {
        guard let path = ProcessInfo.processInfo.environment["TRAILWARDEN_DB"], !path.isEmpty else {
            return nil
        }
        return URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
    }

    /// Whether a live scan of the real agent folders may write into this index.
    /// An index opened with `TRAILWARDEN_DB` is someone else's — the demo, or a
    /// copy for a bug report — so the live guard and `trailwarden watch` stay
    /// off for it unless `TRAILWARDEN_LIVE=1` asks for that. Every live start
    /// goes through here, so no path can skip it.
    static func liveScanAllowed(
        environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool
    {
        let overridden = !(environment["TRAILWARDEN_DB"] ?? "").isEmpty
        return !overridden || environment["TRAILWARDEN_LIVE"] == "1"
    }

    /// The `meta` key `scripts/seed-demo.py` sets on the index it invents.
    internal static let demoIndexKey = "demo_index"

    /// An index made by `scripts/seed-demo.py`. Screenshots are taken from it,
    /// so `TranscriptScanner` never reads real transcripts into it, however it
    /// was opened.
    var isDemoIndex: Bool {
        (try? metaValue(Self.demoIndexKey)) == "1"
    }
}

/// A scan into a demo index: it would mix real transcripts into invented ones.
public struct DemoIndexRefusal: Error, CustomStringConvertible {
    public init() {}

    public var description: String {
        "this is a demo index (scripts/seed-demo.py); it never takes real transcripts. "
            + "Scan into a different index instead."
    }
}
