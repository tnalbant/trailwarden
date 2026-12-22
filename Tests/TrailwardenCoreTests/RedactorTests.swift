// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// Every fixture here is deliberately synthetic: long runs of one character that
/// match the pattern but could never be somebody's real credential. The home
/// directory is `/Users/demo`, so the file carries no personal path either.
final class RedactorTests: XCTestCase {
    private let normal = Redactor(level: .normal)
    private let strict = Redactor(level: .strict)

    private let openAIKey = "sk-" + String(repeating: "a", count: 32)
    private let gitHubKey = "ghp_" + String(repeating: "b", count: 36)
    private let gitHubPat = "github_pat_" + String(repeating: "c", count: 30)
    private let awsKey = "AKIA" + String(repeating: "D", count: 16)
    private let slackKey = "xoxb-" + String(repeating: "1", count: 16)

    func testEveryRuleCompiled() {
        // A pattern that fails to compile would silently disappear from the
        // masking pass, so the count is asserted, not assumed.
        XCTAssertEqual(Redactor.baseRules.count, 29)
        XCTAssertEqual(Redactor.strictRules.count, 2)
        XCTAssertEqual(Redactor.ruleCount, 31)
    }

    func testOpenAIKey() {
        XCTAssertEqual(
            normal.redact("export OPENAI_API_KEY=\(openAIKey)"),
            "export OPENAI_API_KEY=[redacted:openai-key]")
    }

    func testGitHubTokens() {
        XCTAssertEqual(
            normal.redact("token \(gitHubKey) done"),
            "token [redacted:github-token] done")
        XCTAssertEqual(normal.redact(gitHubPat), "[redacted:github-token]")
    }

    func testAWSKey() {
        XCTAssertEqual(
            normal.redact("aws_access_key_id = \(awsKey)"),
            "aws_access_key_id = [redacted:aws-key]")
    }

    func testSlackToken() {
        XCTAssertEqual(normal.redact(slackKey), "[redacted:slack-token]")
    }

    func testPrivateKeyBlockIsRemovedWhole() {
        // Built from pieces so the file itself never contains a key marker.
        let begin = "-----BEGIN RSA " + "PRIVATE KEY-----"
        let end = "-----END RSA " + "PRIVATE KEY-----"
        let text = "before\n\(begin)\nMIIEowIBAAKCAQEA\n\(end)\nafter"

        XCTAssertEqual(normal.redact(text), "before\n[redacted:private-key]\nafter")
    }

    func testBearerHeader() {
        // The token has to look like one, otherwise the rule never fires and a
        // "nothing changed" assertion would pass for the wrong reason.
        let token = String(repeating: "e", count: 40)
        XCTAssertEqual(
            normal.redact("Authorization: Bearer \(token)"),
            "Authorization: Bearer [redacted:bearer]")
        XCTAssertEqual(
            strict.redact("authorization: bearer \(token)"),
            "authorization: bearer [redacted:bearer]")
    }

    func testLongBlob() {
        let blob = String(repeating: "A", count: 80)
        XCTAssertEqual(normal.redact("cert \(blob) end"), "cert [redacted:blob] end")
    }

    func testLongPathIsNotABlob() {
        let path = "/Users/demo/Desktop/ExampleApp/Sources/ExampleAppCore/Protocol/FrameDecoder.swift"
        XCTAssertEqual(normal.redact("cat \(path)"), "cat \(path)")
        // A real base64 blob with an incidental slash is still masked.
        let blob = "MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAu1SU1LfVLPHCozMxH2Mo4lgOEePzNm0tRgeLezV/ZRT"
        XCTAssertEqual(normal.redact("key \(blob)"), "key [redacted:blob]")
    }

    func testTheLiteralPrefilterNeverHidesAMatch() {
        // The words a rule waits for are found whatever their case, and next to
        // letters that are not ASCII.
        XCTAssertEqual(normal.redact("ğüş İ " + slackKey), "ğüş İ [redacted:slack-token]")
        XCTAssertEqual(
            normal.redact("AUTHORIZATION: BEARER abc.def"),
            "AUTHORIZATION: BEARER [redacted:bearer]")
        // Every base rule with a hint, on its own fixture, behind a long line.
        let filler = String(repeating: "ordinary text ", count: 2000)
        for secret in [openAIKey, gitHubKey, gitHubPat, awsKey, slackKey] {
            XCTAssertFalse(normal.redact(filler + secret).contains(secret))
        }
    }

    /// A shape is looked for before its expression runs: it may let too much
    /// through, never hold a match back.
    func testTheShapeCheckNeverHidesAMatch() {
        let value = String(repeating: "a1B2", count: 5)
        let names = SecretShape.names + SecretShape.names.map { $0.uppercased() } + ["Api_Key", "myToken"]
        let signs = ["=", ":", " = ", "\": ", "\\\": ", "' => ", "\t:\n", "\u{00A0}=\u{2003}"]
        var texts = names.flatMap { name in signs.map { "x \(name)\($0)\"\(value)\" y" } }
        texts += names.map { "\($0)=\(value)" }
        texts += [63, 64, 65, 200].flatMap { count in
            ["", "=", "é", "/"].map { $0 + String(repeating: "aB3/", count: count).prefix(count) + "==" }
        }
        texts += [7, 8, 10, 11].flatMap { count in
            [34, 35, 36].map { "bot" + String(repeating: "7", count: count) + ":"
                + String(repeating: "A", count: $0) + "/send"
            }
        }
        var matched: [SecretShape: Int] = [:]
        for rule in Redactor.baseRules {
            guard let shape = rule.shape else { continue }
            for text in texts
                where rule.regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
            {
                matched[shape, default: 0] += 1
                XCTAssertTrue(shape.mayBe(in: text), "\(shape) hides \(text)")
            }
        }
        XCTAssertEqual(matched.count, 3, "every shape is tried on a text that holds it")
    }

    func testTheShapeCheckPassesOverOrdinaryRecords() {
        let record = #"{"type":"token_count","info":{"total_token_usage":{"input_tokens":1200},"at":"10:15:00"}}"#
        for shape in [SecretShape.longRun, .botToken, .namedValue] {
            XCTAssertFalse(shape.mayBe(in: record), "\(shape)")
        }
    }

    func testAPrivateKeyCutBeforeItsFooterIsStillMasked() {
        // Previews are capped at 500 characters, so `cat ~/.ssh/id_rsa` keeps the
        // header and the first lines of the key, never the footer.
        let begin = "-----BEGIN OPENSSH " + "PRIVATE KEY-----"
        let body = String(repeating: "b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQ\n", count: 8)
        let cut = String("\(begin)\n\(body)".prefix(300))
        XCTAssertEqual(normal.redact("output: " + cut), "output: [redacted:private-key]")
    }

    func testMoreTokenShapes() {
        // Built from pieces: none of these is a real credential, and the file
        // itself must not trip a secret scanner.
        let cases: [(String, String)] = [
            ("AI" + "za" + String(repeating: "Q", count: 35), "[redacted:google-key]"),
            ("gl" + "pat-" + String(repeating: "g", count: 20), "[redacted:gitlab-token]"),
            ("sk" + "_live_" + String(repeating: "s", count: 24), "[redacted:stripe-key]"),
            ("np" + "m_" + String(repeating: "n", count: 36), "[redacted:npm-token]"),
            ("h" + "f_" + String(repeating: "h", count: 34), "[redacted:huggingface-token]"),
            (
                "ey" + "JhbGciOiJIUzI1NiJ9." + String(repeating: "p", count: 20) + "."
                    + String(repeating: "s", count: 20),
                "[redacted:jwt]")
        ]
        for (secret, label) in cases {
            XCTAssertEqual(normal.redact("value \(secret) end"), "value \(label) end", label)
        }
    }

    func testServiceKeysOfOtherShapes() {
        func run(_ letter: String, _ count: Int) -> String { String(repeating: letter, count: count) }
        let telegram = "1234567890:" + run("T", 35)
        let cases: [(String, String)] = [
            ("send \(telegram) now", "send [redacted:telegram-token] now"),
            (
                "https://api.telegram.org/bot\(telegram)/getMe",
                "https://api.telegram.org/bot[redacted:telegram-token]/getMe"),
            ("AS" + "IA" + run("D", 16), "[redacted:aws-key]"),
            ("S" + "G." + run("a", 22) + "." + run("b", 43), "[redacted:sendgrid-key]"),
            ("py" + "pi-" + run("p", 60), "[redacted:token]"),
            ("wh" + "sec_" + run("w", 32), "[redacted:token]"),
            ("GOC" + "SPX-" + run("g", 28), "[redacted:token]"),
            ("ya" + "29." + run("y", 60), "[redacted:token]"),
            ("AGE-SECRET-" + "KEY-1" + run("Q", 58), "[redacted:private-key]"),
            (
                "https://hooks.slack.com/services/" + "T0/B0/" + run("x", 24),
                "https://hooks.slack.com/services/[redacted:webhook]"),
            (
                "https://discord.com/api/webhooks/" + "123456789/" + run("d", 60),
                "https://discord.com/api/webhooks/[redacted:webhook]"),
            (
                "https://" + run("0", 32) + "@o1.ingest.example.test/2",
                "https://[redacted:key]@o1.ingest.example.test/2"),
            (
                "redis://:" + "hunter22@cache.example.test:6379",
                "redis://:[redacted:password]@cache.example.test:6379"),
            (
                "curl -u admin:" + "hunter22 https://example.test",
                "curl -u admin:[redacted:password] https://example.test"),
            ("mysql -u root -p" + "hunter22 app", "mysql -u root -p[redacted:password] app"),
            ("sshpass -p '" + "hunter22' ssh host", "sshpass -p '[redacted:password]' ssh host")
        ]
        for (text, masked) in cases {
            XCTAssertEqual(normal.redact(text), masked)
        }
    }

    /// A secret of no known shape is known by the name it is given.
    func testANamedSecretIsMasked() {
        let value = "hunter" + "22xyz"
        for (text, masked) in [
            ("export API_TOKEN=\(value)", "export API_TOKEN=[redacted:secret]"),
            ("DB_PASSWORD='\(value)' ./run", "DB_PASSWORD='[redacted:secret]' ./run"),
            ("DB_PASSWORD=correcthorse ./run", "DB_PASSWORD=[redacted:secret] ./run"),
            (
                #"{"password": "\#(value)", "user": "demo"}"#,
                #"{"password": "[redacted:secret]", "user": "demo"}"#),
            (#"{\"clientSecret\":\"\#(value)\"}"#, #"{\"clientSecret\":\"[redacted:secret]\"}"#),
            ("let apiKey = \"\(value)\"", "let apiKey = \"[redacted:secret]\""),
            ("aws_secret_access_key = \(value)\(value)", "aws_secret_access_key = [redacted:secret]"),
            ("password: \(value)\(value)", "password: [redacted:secret]"),
            ("tool --password \(value) --user demo", "tool --password [redacted:secret] --user demo"),
            ("tool --api-key=\(value)", "tool --api-key=[redacted:secret]")
        ] {
            XCTAssertEqual(normal.redact(text), masked)
        }
    }

    func testANameThatHoldsNoSecretStaysReadable() {
        for text in [
            "TOKEN_COUNT=1234567890", "MAX_TOKENS=4096", "PASSWORD_FILE=/run/secrets/db",
            "AUTH_MODE=password1",
            "let tokenizer = Tokenizer2(vocabulary: file1)", "API_KEY=$OPENAI_KEY", "API_KEY=${KEY:-none}",
            "TOKEN=$(gh auth token) make", "TOKEN=`cat file`", "SSH_PRIVATE_KEY=~/.ssh/deploy",
            "SECRET=/etc/app/key1",
            "API_KEY=your-key-here", "PASSWORD=changeme", "apiKey: process.env.API_KEY2", "password: String",
            #""password": "settings.password.label""#, "var token: Token? = nil",
            "let secret = makeSecret2(from: x)",
            "use the --password option", "--token <token1>", "docker login --password-stdin",
            "curl -u demo https://example.test",
            "TOKEN=[redacted:github-token]", "mysql -p app", "the token: it is read once", "12345678:done",
            "\"input_tokens\": 1234567890123456789", "TOKEN_URL=https://example.test/oauth2"
        ] {
            XCTAssertEqual(normal.redact(text), text)
        }
    }

    /// Masking what is masked already changes nothing: old records are masked again
    /// whenever the shapes grow.
    func testMaskingTwiceIsMaskingOnce() {
        let value = "hunter" + "22xyz"
        for text in [
            "API_TOKEN=\(value) curl -u a:\(value) https://x:\(value)@example.test", "--password \(value)",
            #"{"secret":"\#(value)"}"#, "KEY=\(openAIKey) \(slackKey)", "Authorization: Bearer \(value)"
        ] {
            let once = normal.redact(text)
            XCTAssertFalse(once.contains(value))
            XCTAssertEqual(normal.redact(once), once)
        }
    }

    func testBearerInJSONAndInAURL() {
        let token = String(repeating: "t", count: 40)
        XCTAssertEqual(
            normal.redact(#"{"Authorization": "Bearer "# + token + #""}"#),
            #"{"Authorization": "Bearer [redacted:bearer]"}"#)
        XCTAssertEqual(
            normal.redact("git clone https://deploy:" + "hunter2secret@example.test/repo.git"),
            "git clone https://deploy:[redacted:password]@example.test/repo.git")
    }

    func testAURLPasswordWithAnAtOrASlashIsMaskedWhole() {
        // Built from parts so secret scanners do not read the fixture as a
        // real connection string.
        let scheme = "postgres" + "://"
        XCTAssertEqual(
            normal.redact("psql " + scheme + "app:" + "p@ss" + "@db.example.test:5432/main"),
            "psql " + scheme + "app:[redacted:password]" + "@db.example.test:5432/main")
        XCTAssertEqual(
            normal.redact("curl https://bot:" + "p/ss@example.test/a@b"),
            "curl https://bot:[redacted:password]@example.test/a@b")
        XCTAssertEqual(
            normal.redact("ssh://git@example.test:22/repo and https://example.test/u:x@y"),
            "ssh://git@example.test:22/repo and https://example.test/u:x@y",
            "no user:password part, nothing to mask")
    }

    func testABase64CredentialWithSlashesIsNotAPath() {
        // Random base64 with four slashes: short segments, but dense with digits
        // and capitals — the old "looks like a path" check let this through.
        let blob = "MIIEvQIBADANBgkqhkiG9w0BAQEFAASC/BKcwggSjAgEAAoIBAQC7Vx3K9/q2Lm8Ndf5RtY1zP0aJ"
            + "/7HcXb3WkQ9eT2uV6sR8gY4L/1pM0nZoE5iFhD3jKw"
        XCTAssertEqual(normal.redact("key \(blob)"), "key [redacted:blob]")
        let relative = "Sources/TrailwardenCore/Localization/RuleLocalizationEntries/GeneratedTables/rules.swift"
        XCTAssertEqual(normal.redact("sed -n 1,80p \(relative)"), "sed -n 1,80p \(relative)")
    }

    func testEmailOnlyMaskedAtStrictLevel() {
        XCTAssertEqual(
            normal.redact("mail dev@example.com now"),
            "mail dev@example.com now")
        XCTAssertEqual(
            strict.redact("mail dev@example.com now"),
            "mail [redacted:email] now")
    }

    func testHomePathIsShortened() {
        XCTAssertEqual(normal.shortenHome("/Users/demo/dev/trailwarden"), "~/dev/trailwarden")
        XCTAssertEqual(normal.shortenHome("/opt/homebrew/bin/swift"), "/opt/homebrew/bin/swift")
    }

    func testOrdinaryCommandsAreUntouched() {
        let text = "rm -rf ./build && swift test --filter Store"
        XCTAssertEqual(normal.redact(text), text)
        XCTAssertEqual(strict.redact(text), text)
    }

    func testSeveralSecretsInOneLine() {
        XCTAssertEqual(
            normal.redact("\(awsKey) and \(gitHubKey)"),
            "[redacted:aws-key] and [redacted:github-token]")
    }

    func testEventRedactionKeepsIdentityAndAbsolutePathsInStore() {
        let token = String(repeating: "f", count: 40)
        let event = makeEvent(
            command: "curl -H 'Authorization: Bearer \(token)' https://x.test",
            paths: ["/Users/demo/.ssh/id_rsa"],
            preview: "key \(openAIKey)")
        let stored = normal.redact(event)

        XCTAssertEqual(stored.id, event.id)
        XCTAssertEqual(stored.kind, event.kind)
        XCTAssertEqual(stored.tool, event.tool)
        XCTAssertEqual(stored.command, "curl -H 'Authorization: Bearer [redacted:bearer]' https://x.test")
        XCTAssertEqual(stored.preview, "key [redacted:openai-key]")
        XCTAssertEqual(stored.paths, ["/Users/demo/.ssh/id_rsa"], "the store keeps the real path")
        XCTAssertFalse(stored.rawJSON?.contains(openAIKey) ?? false, "the raw line is masked too")
    }

    func testExportRedactionShortensPaths() {
        let exported = normal.redactForExport(makeEvent(paths: ["/Users/demo/.ssh/id_rsa"]))
        XCTAssertEqual(exported.paths, ["~/.ssh/id_rsa"])
    }

    // MARK: - Helper

    private func makeEvent(
        command: String? = "ls",
        paths: [String] = [],
        preview: String? = "hello") -> Event
    {
        Event(
            id: "event-1",
            ts: Date(timeIntervalSince1970: 1_700_000_000),
            agent: .claudeCode,
            sessionId: "session-1",
            kind: .toolCall,
            cwd: "/Users/demo/dev/demo",
            gitBranch: "main",
            tool: "Bash",
            command: command,
            paths: paths,
            preview: preview,
            risk: [],
            rawJSON: "{\"note\":\"\(openAIKey)\"}")
    }
}

/// Masking on the way into the index: raw records are cut to what it keeps.
final class RedactForIndexTests: XCTestCase {
    private let key = "sk-" + String(repeating: "a", count: 32)

    private func event(_ agent: Agent, raw: String) -> Event {
        Event(
            id: "e", ts: Date(timeIntervalSince1970: 1), agent: agent, sessionId: "s", kind: .toolCall,
            tool: "Bash", command: "echo \(key)", risk: [], rawJSON: raw)
    }

    func testARecordIsCutOnlyForAgentsWhoseRecordNothingReadsWhole() {
        let raw = String(repeating: "word ", count: 60000)
        let masked = Redactor().redactForIndex([event(.codex, raw: raw), event(.claudeCode, raw: raw)])
        XCTAssertEqual(masked[0].rawJSON, EventStore.cappedRawJSON(raw))
        XCTAssertEqual(masked[1].rawJSON, raw)
        XCTAssertEqual(masked.map(\.command), Array(repeating: "echo [redacted:openai-key]", count: 2))
    }

    /// The shortcut must show exactly what masking the whole record would.
    func testCuttingFirstShowsTheSameTextAsMaskingFirst() {
        let filler = String(repeating: "word ", count: 60000)
        let blob = String(repeating: "Ab1", count: 30000)
        for raw in [
            key + filler,
            filler + key,
            blob + " \(key) " + filler,
            blob + filler,
            "short \(key)",
            ""
        ] {
            let whole = EventStore.cappedRawJSON(Redactor().redact(raw))
            XCTAssertEqual(
                Redactor().redactForIndex([event(.codex, raw: raw)])[0].rawJSON,
                whole,
                String(raw.prefix(20)))
        }
    }

    func testTheRawRecordKeepsItsLimit() {
        let limit = EventStore.rawJSONLimit
        XCTAssertEqual(
            EventStore.cappedRawJSON(String(repeating: "ş", count: limit)),
            String(repeating: "ş", count: limit))
        XCTAssertEqual(
            EventStore.cappedRawJSON(String(repeating: "ş", count: limit + 1)),
            String(repeating: "ş", count: limit) + "…[truncated]")
        XCTAssertNil(EventStore.cappedRawJSON(nil))
    }
}
