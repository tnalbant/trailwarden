// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// The shapes a secret has. Specific ones first, so a known token is named for
/// what it is; then a value known only by its name (`API_TOKEN=…`); the generic
/// long blob last.
extension Redactor {
    struct Rule {
        let regex: NSRegularExpression
        let template: String
        /// Words of which a match holds at least one, as indexes into `hintWords`.
        /// A text without any cannot match, so the expression is skipped.
        let hints: [Int]
        /// What else a text must hold, for expressions no word gives away.
        var shape: SecretShape?
        /// With `keep`: the group that holds the secret; `template` replaces it alone.
        var valueGroup = 0
        /// Matches this returns `true` for are left alone.
        var keep: (@Sendable (Substring) -> Bool)?
    }

    /// Lowercased ASCII; looked for without case.
    private static let hintWords = [
        "-----begin ", "sk-", "ghp_", "gho_", "ghu_", "ghs_", "ghr_", "github_pat_", "glpat-", "akia", "asia",
        "aiza",
        "xox", "k_live_", "k_test_", "npm_", "hf_", "eyj", "bearer", "basic", "://", "sg.",
        "age-secret-key-1",
        "hooks.slack.com/", "/api/webhooks/", "curl", "mysql", "mariadb", "sshpass"
    ] + SecretShape.names + serviceTokenPrefixes.map { $0.lowercased() }

    /// Tokens told by their first letters alone.
    private static let serviceTokenPrefixes = [
        "whsec_", "dop_v1_", "lin_api_", "hvs.", "dckr_pat_", "gsk_", "xai-", "pypi-", "ya29.", "GOCSPX-",
        "ATATT3",
        "shpat_", "sbp_"
    ]

    static let hintScanner = LiteralScanner(hintWords)

    static func compile(
        _ pattern: String,
        _ template: String,
        hints: [String] = [],
        shape: SecretShape? = nil,
        valueGroup: Int = 0,
        keep: (@Sendable (Substring) -> Bool)? = nil) -> Rule?
    {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let indexes = hints.compactMap { hintWords.firstIndex(of: $0.lowercased()) }
        assert(indexes.count == hints.count, "a hint of \(template) is not in hintWords")
        return Rule(
            regex: regex,
            template: template,
            hints: indexes,
            shape: shape,
            valueGroup: valueGroup,
            keep: keep)
    }

    /// Shared by both levels.
    static let baseRules: [Rule] = (knownShapes + byPlace + byName + [
        // Long base64-ish blobs: certificates, encoded credentials, dumps.
        compile(
            "\\b([A-Za-z0-9+/]{64,}={0,2})",
            "[redacted:blob]",
            shape: .longRun,
            valueGroup: 1,
            keep: isPathLike)
    ]).compactMap(\.self)

    /// Differs whenever a shape or its mask does; an index remembers the one its
    /// records were masked with (`EventStore.maskAgainIfNeeded`).
    static let fingerprint: String = SHA256Hasher
        .hash(Data((["1"] + baseRules.flatMap { [$0.regex.pattern, $0.template] }).joined(separator: "\n")
                .utf8))
        .map { String(format: "%02x", $0) }
        .joined()

    private static let knownShapes: [Rule?] = [
        // PEM key material, header to footer — or to the end of the text when the
        // footer is missing: previews are cut to a few hundred characters, and a
        // key printed by `cat ~/.ssh/id_rsa` loses its footer in the cut.
        compile(
            "-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\\s\\S]*?(?:-----END [A-Z0-9 ]*PRIVATE KEY-----|\\z)",
            "[redacted:private-key]",
            hints: ["-----BEGIN "]),
        compile("\\bAGE-SECRET-KEY-1[0-9A-Z]{50,}", "[redacted:private-key]", hints: ["AGE-SECRET-KEY-1"]),
        compile("\\bsk-[A-Za-z0-9_-]{16,}", "[redacted:openai-key]", hints: ["sk-"]),
        compile(
            "\\b(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}",
            "[redacted:github-token]",
            hints: ["ghp_", "gho_", "ghu_", "ghs_", "ghr_"]),
        compile("\\bgithub_pat_[A-Za-z0-9_]{20,}", "[redacted:github-token]", hints: ["github_pat_"]),
        compile("\\bglpat-[A-Za-z0-9_-]{20,}", "[redacted:gitlab-token]", hints: ["glpat-"]),
        compile("\\bA(?:KIA|SIA)[0-9A-Z]{16}\\b", "[redacted:aws-key]", hints: ["akia", "asia"]),
        compile("\\bAIza[0-9A-Za-z_-]{35}", "[redacted:google-key]", hints: ["aiza"]),
        compile("\\bxox[baprs]-[A-Za-z0-9-]{10,}", "[redacted:slack-token]", hints: ["xox"]),
        compile("\\b[sr]k_live_[A-Za-z0-9]{16,}", "[redacted:stripe-key]", hints: ["k_live_"]),
        // A test key moves no money: R27 does not warn about one.
        compile("\\b[sr]k_test_[A-Za-z0-9]{16,}", "[redacted:stripe-test-key]", hints: ["k_test_"]),
        compile("\\bnpm_[A-Za-z0-9]{36}\\b", "[redacted:npm-token]", hints: ["npm_"]),
        compile("\\bhf_[A-Za-z0-9]{30,}", "[redacted:huggingface-token]", hints: ["hf_"]),
        // `<bot id>:<35 letters>`, also right after `bot` in an address.
        compile(
            "(?<![0-9])[0-9]{8,10}:[A-Za-z0-9_-]{35}(?![A-Za-z0-9_-])",
            "[redacted:telegram-token]",
            shape: .botToken),
        compile("\\bSG\\.[A-Za-z0-9_-]{16,}\\.[A-Za-z0-9_-]{16,}", "[redacted:sendgrid-key]", hints: ["sg."]),
        compile(
            "\\b(?:\(serviceTokenPrefixes.map(NSRegularExpression.escapedPattern).joined(separator: "|")))"
                + "[A-Za-z0-9_+/=.-]{20,}",
            "[redacted:token]",
            hints: serviceTokenPrefixes),
        // JSON Web Tokens: three base64url parts, the first always a JSON header.
        compile(
            "\\beyJ[A-Za-z0-9_-]{8,}\\.[A-Za-z0-9_-]{8,}\\.[A-Za-z0-9_-]{8,}",
            "[redacted:jwt]",
            hints: ["eyj"])
    ]

    /// Known by where they stand.
    private static let byPlace: [Rule?] = [
        // `Authorization: Bearer x` as a header line, a JSON field or a curl flag.
        compile(
            "(?i)(authorization[\"']?\\s*[:=]\\s*[\"']?\\s*(?:bearer|basic)\\s+)(?!\\[redacted)[A-Za-z0-9._~+/=-]+",
            "$1[redacted:bearer]",
            hints: ["bearer", "basic"]),
        // A password inside a URL: scheme://user:secret@host. The password may
        // itself hold `@` or `/`, so it runs to the `@` that is followed by a
        // host (and optional port) and then the end of the authority.
        compile(
            "(://[^/\\s:@'\"]*:)[^\\s'\"]{1,256}?@(?=[A-Za-z0-9.\\-\\[\\]:]+(?:[/?#\\s'\"]|$))",
            "$1[redacted:password]@",
            hints: ["://"]),
        // The key of a Sentry address: https://<32 hex>@host.
        compile("(://)[0-9a-f]{32}(?=@)", "$1[redacted:key]", hints: ["://"]),
        // An address that lets anybody who has it post.
        compile(
            "(\\bhooks\\.slack\\.com/(?:services|workflows|triggers)/|\\bdiscord(?:app)?\\.com/api/webhooks/)"
                + "(?!\\[redacted)[A-Za-z0-9/_-]{8,}",
            "$1[redacted:webhook]",
            hints: ["hooks.slack.com/", "/api/webhooks/"]),
        compile(
            "(\\bcurl\\b[^;&|\\n]*?\\s(?:-[a-zA-Z]*u|--user)[=\\s]*[\"']?[^\\s:\"'$/]+:)(?![\\[$/])[^\\s\"'\\\\]+",
            "$1[redacted:password]",
            hints: ["curl"]),
        compile(
            "(\\b(?:mysql(?:dump|admin)?|mariadb(?:-dump)?)\\b[^;&|\\n]*?\\s-p[\"']?)(?![\\[$])[^\\s\"'\\\\]+",
            "$1[redacted:password]",
            hints: ["mysql", "mariadb"]),
        compile(
            "(\\bsshpass\\s+(?:-[a-zA-Z]+\\s+)*?-p\\s*[\"']?)(?![\\[$])[^\\s\"'\\\\]+",
            "$1[redacted:password]",
            hints: ["sshpass"])
    ]

    /// The end of a name that says its value is a secret: `API_TOKEN` is one,
    /// `TOKEN_COUNT` and `PASSWORD_FILE` are not.
    private static let secretName =
        "(?:token|secret|passwd|password|passphrase|api[_-]?key|access[_-]?key|private[_-]?key|credentials?)"

    /// Known only by the name they are given.
    private static let byName: [Rule?] = [
        // NAME=value, as a shell or an .env file has it: any value counts.
        compile(
            "(?<![A-Za-z0-9])[A-Z0-9_]*(?:TOKEN|SECRET|PASSWD|PASSWORD|PASSPHRASE|API_?KEY|ACCESS_?KEY|PRIVATE_?KEY"
                + "|CREDENTIALS?)=\\\\?[\"']?([^\\s\"'`;&|)\\\\$(<{\\[%*][^\\s\"'`;&|)\\\\]{5,})",
            "[redacted:secret]",
            hints: SecretShape.names,
            shape: .namedValue,
            valueGroup: 1,
            keep: isPlainValue),
        // "name": "value" and name = "value": a value that is more than words.
        compile(
            "(?i)\(secretName)\\\\*[\"']?\\s*(?:[:=]|=>)\\s*\\\\*[\"']([^\\s\"'`\\\\$(<{\\[%*][^\\s\"'`\\\\]{7,})\\\\*[\"']",
            "[redacted:secret]",
            hints: SecretShape.names,
            shape: .namedValue,
            valueGroup: 1,
            keep: { isPlainValue($0) || isWords($0) }),
        // name: value without quotes: long, with letters and digits.
        compile(
            "(?i)\(secretName)\\\\*[\"']?\\s*[:=]\\s*([A-Za-z0-9_+/=~-]{16,})(?=[\\s,;&)}\\]\\\\]|$)",
            "[redacted:secret]",
            hints: SecretShape.names,
            shape: .namedValue,
            valueGroup: 1,
            keep: { isPlainValue($0) || !hasLettersAndDigits($0) || isPathLike($0) }),
        // --password value, --api-key=value.
        compile(
            "(?i)(?<!\\S)--?[a-z-]*\(secretName)[=\\s]\\s*\\\\?[\"']?([^\\s\"'`;&|)\\\\$(<{\\[%*-][^\\s\"'`;&|)\\\\]{5,})",
            "[redacted:secret]",
            hints: SecretShape.names,
            valueGroup: 1,
            keep: { isPlainValue($0) || isWords($0) })
    ]

    // MARK: - What is no secret

    /// A path, an address, a placeholder or a literal: nothing to hide.
    @Sendable private static func isPlainValue(_ value: Substring) -> Bool {
        let text = value.lowercased()
        let starts = [
            "/users/", "/home/", "/tmp/", "/etc/", "/var/", "/opt/", "/usr/", "/private/", "/run/", "~/",
            "./",
            "../",
            "http://", "https://", "file://", "op://", "your", "xxx", "changeme", "change-me", "change_me",
            "placeholder",
            "example", "process.env", "os.environ", "undefined", "string", "required", "optional", "[redacted"
        ]
        return starts.contains { text.hasPrefix($0) }
    }

    /// Letters with `.`, `_`, `-` or `/` between them: a name, not a secret.
    @Sendable private static func isWords(_ value: Substring) -> Bool {
        value.unicodeScalars
            .allSatisfy { CharacterSet.letters.contains($0) || "._-/:".unicodeScalars.contains($0) }
    }

    @Sendable private static func hasLettersAndDigits(_ value: Substring) -> Bool {
        value.utf8.contains { (0x30 ... 0x39).contains($0) } && value.utf8
            .contains { (0x41 ... 0x7A).contains($0) }
    }
}
