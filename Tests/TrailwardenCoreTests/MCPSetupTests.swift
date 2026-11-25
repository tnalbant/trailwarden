// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation
import TrailwardenCore
import XCTest

final class MCPSetupTests: XCTestCase {
    private let spaced = "/Applications/Trail Warden.app/Contents/MacOS/trailwarden-mcp"

    func testClaudeSnippetQuotesThePath() {
        let line = MCPSetup.snippet(for: .claudeCode, serverPath: spaced)
        XCTAssertEqual(line, "claude mcp add --scope user trailwarden -- '\(spaced)'")
        let quoted = MCPSetup.snippet(for: .claudeCode, serverPath: "/opt/it's/trailwarden-mcp")
        XCTAssertEqual(quoted, "claude mcp add --scope user trailwarden -- '/opt/it'\\''s/trailwarden-mcp'")
    }

    func testCodexSnippetIsValidTOML() {
        let path = "/opt/a \"b\"/c\\d/trailwarden-mcp"
        let lines = MCPSetup.snippet(for: .codex, serverPath: path).split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines[0], "[mcp_servers.trailwarden]")
        let prefix = "command = \""
        XCTAssertTrue(lines[1].hasPrefix(prefix))
        XCTAssertTrue(lines[1].hasSuffix("\""))
        let body = String(lines[1].dropFirst(prefix.count).dropLast())
        XCTAssertEqual(body, "/opt/a \\\"b\\\"/c\\\\d/trailwarden-mcp")
        XCTAssertEqual(
            MCPSetup.snippet(for: .codex, serverPath: spaced).split(separator: "\n")[1],
            "command = \"\(spaced)\"")
    }

    func testCursorSnippetIsValidJSON() throws {
        let path = "/opt/a \"b\"/c\\d/trailwarden-mcp"
        let text = MCPSetup.snippet(for: .cursor, serverPath: path)
        let object = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
        let servers = object?["mcpServers"] as? [String: Any]
        let entry = servers?["trailwarden"] as? [String: Any]
        XCTAssertEqual(entry?["command"] as? String, path)
    }

    func testConfigLocations() {
        XCTAssertEqual(MCPSetup.configLocation(for: .codex), "~/.codex/config.toml")
        XCTAssertEqual(MCPSetup.configLocation(for: .cursor), "~/.cursor/mcp.json")
        XCTAssertFalse(MCPSetup.configLocation(for: .claudeCode).isEmpty)
    }
}
