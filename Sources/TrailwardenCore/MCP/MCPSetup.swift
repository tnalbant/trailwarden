// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// The line each agent needs to launch `trailwarden-mcp`. Trailwarden only
/// shows these lines (with a Copy button); it never writes to an agent's
/// configuration files.
public enum MCPSetup {
    public enum Client: CaseIterable, Sendable {
        case claudeCode, codex, cursor
    }

    /// System locations checked after the app bundle, in order.
    public static let systemServerPaths = [
        "/opt/homebrew/bin/trailwarden-mcp",
        "/usr/local/bin/trailwarden-mcp"
    ]

    public static func snippet(for client: Client, serverPath: String) -> String {
        switch client {
        case .claudeCode:
            "claude mcp add --scope user trailwarden -- \(shellQuoted(serverPath))"
        case .codex:
            "[mcp_servers.trailwarden]\ncommand = \"\(escapedString(serverPath))\""
        case .cursor:
            "{ \"mcpServers\": { \"trailwarden\": { \"command\": \"\(escapedString(serverPath))\" } } }"
        }
    }

    /// Where the agent keeps its MCP list. Shown as text, never opened or written.
    public static func configLocation(for client: Client) -> String {
        switch client {
        case .claudeCode: "~/.claude.json"
        case .codex: "~/.codex/config.toml"
        case .cursor: "~/.cursor/mcp.json"
        }
    }

    /// The bundled server if present, else the first system location that exists.
    public static func resolveServerPath(
        bundledAt bundled: String?,
        exists: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }) -> String?
    {
        ([bundled].compactMap(\.self) + systemServerPaths).first(where: exists)
    }

    private static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Escapes for a TOML basic string and a JSON string alike.
    private static func escapedString(_ value: String) -> String {
        var out = ""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04X", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out
    }
}
