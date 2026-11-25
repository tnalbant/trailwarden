// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import AppKit
import SwiftUI
import TrailwardenCore

/// Settings › For your agents: the exact line each agent needs to use
/// Trailwarden over MCP, with a Copy button. Trailwarden never writes to an
/// agent's configuration files; the person pastes the line themselves.
struct AgentSetupSection: View {
    @State private var copied: MCPSetup.Client?

    private let serverPath = MCPSetup.resolveServerPath(
        bundledAt: Bundle.main.executableURL?
            .deletingLastPathComponent().appendingPathComponent("trailwarden-mcp").path)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: L(.agentsSection))
            Text(L(.agentsHint))
                .font(Tokens.Typography.font(.caption))
                .foregroundStyle(Tokens.Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let serverPath {
                ForEach(MCPSetup.Client.allCases, id: \.self) { client in
                    clientRow(client, serverPath: serverPath)
                }
            } else {
                Text(L(.agentsNoServer))
                    .font(Tokens.Typography.font(.caption))
                    .foregroundStyle(Tokens.Palette.accentText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func clientRow(_ client: MCPSetup.Client, serverPath: String) -> some View {
        let snippet = MCPSetup.snippet(for: client, serverPath: serverPath)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(Self.name(client))
                    .font(Tokens.Typography.font(.body, weight: .semibold))
                Text(Lf(.agentsConfigAt, [MCPSetup.configLocation(for: client)]))
                    .font(Tokens.Typography.font(.caption))
                    .foregroundStyle(Tokens.Palette.secondary)
                Spacer()
                Button(copied == client ? L(.agentsCopied) : L(.agentsCopy)) {
                    copy(snippet, for: client)
                }
                .controlSize(.small)
            }
            Text(snippet)
                .font(Tokens.Typography.font(.codeSmall))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private static func name(_ client: MCPSetup.Client) -> String {
        switch client {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .cursor: "Cursor"
        }
    }

    private func copy(_ text: String, for client: MCPSetup.Client) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = client
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            if copied == client {
                copied = nil
            }
        }
    }
}
