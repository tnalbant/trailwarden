// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// Reading a command line: which commands it holds, which words are paths, and
/// which text is only carried along (a heredoc's file content, a commit message).
extension RuleEngine {
    /// Paths mentioned by an event: its structured paths plus the path-like tokens
    /// of its command. Preview text is deliberately excluded — file content is not
    /// a path.
    static func pathCandidates(for event: Event) -> [String] {
        var values = event.paths
        // An edit tool's "command" is the patch text — file content, not paths.
        // Its structured paths already say which files it touched.
        let tool = canonicalTool(event.tool)
        let isEdit = tool == "Write" || tool == "Edit"
        if let command = event.command, !(isEdit && !event.paths.isEmpty) {
            values.append(contentsOf: tokens(in: strippingQuotedArguments(withoutHeredocBodies(command))))
        }
        return values.map(normalizePathToken).filter { !$0.isEmpty }
    }

    /// One command of a command line: where it starts in the line (it runs to
    /// the line's end, so a pattern can see what it is piped into) and the
    /// path-like tokens of that command alone, plus the event's own paths.
    struct CommandSegment {
        let line: String
        let range: NSRange
        let candidates: [String]
        /// Where earlier `cd`/`pushd` commands of the line went.
        let directories: [String]
    }

    /// The commands of an event's command line, split at unquoted `;`, `&`,
    /// `&&`, `|`, `||` and newlines. Empty when there is no command, or when an
    /// edit tool's "command" is patch text.
    static func commandSegments(for event: Event) -> [CommandSegment] {
        guard event.kind != .toolResult, let command = event.command, !command.isEmpty else { return [] }
        let tool = canonicalTool(event.tool)
        if tool == "Write" || tool == "Edit", !event.paths.isEmpty {
            return []
        }
        let line = withoutHeredocBodies(command)
        let stripped = strippingQuotedArguments(line)
        let paths = event.paths.map(normalizePathToken).filter { !$0.isEmpty }
        func candidates(_ text: String) -> [String] {
            paths + tokens(in: text).map(normalizePathToken).filter { !$0.isEmpty }
        }
        let parts = splitCommandParts(line)
        let blanked = splitCommandParts(stripped)
        // Blanking quotes never adds or removes a separator; if it ever did, the
        // whole line counts as one command.
        guard parts.count == blanked.count else {
            return [
                CommandSegment(
                    line: line,
                    range: NSRange(line.startIndex..., in: line),
                    candidates: candidates(stripped),
                    directories: [])
            ]
        }
        var result: [CommandSegment] = []
        var start = line.startIndex
        var directories: [String] = []
        for (part, blank) in zip(parts, blanked) {
            result.append(
                CommandSegment(
                    line: line,
                    range: NSRange(start..., in: line),
                    candidates: candidates(blank.body),
                    directories: directories))
            directories = directoriesAfter(blank.body, previous: directories)
            start = line.index(
                start,
                offsetBy: part.body.count + part.delimiter.count,
                limitedBy: line.endIndex) ?? line.endIndex
        }
        return result
    }

    /// `cat > x.py <<'EOF' … EOF` carries a file's content, and content that
    /// mentions `id_rsa` or `rm -rf ~` is not a command that does it. Only the
    /// heredoc body is dropped; the command line around it still counts. A body
    /// fed to a shell (`bash <<EOF`, `ssh host <<EOF`) is a script and stays.
    private static let heredoc = try? NSRegularExpression(
        pattern: #"<<-?[ \t]*(['"]?)(\w+)\1[^\n]*\n[\s\S]*?\n[ \t]*\2[ \t]*(?=\n|$)"#)
    /// A heredoc whose body is run, not stored: fed to a shell or an interpreter
    /// before the `<<` (`bash <<EOF`, `python3 - <<EOF`) …
    private static let shellBeforeHeredoc = try? NSRegularExpression(
        // Not the end of a file name: `cat > run.sh <<EOF` writes a file.
        pattern: #"(?<![\w.-])(?:(?:ba|z|da|k|fi|c|tc)?sh|ssh|sudo|eval|source|python[0-9.]*|node|deno|bun|ruby|perl|php"#
            + #"|osascript|lua|tclsh|pwsh|Rscript|swift|"# + sqlClients + #")\b[^\n;&|]*$"#)
    /// Database shells: a heredoc fed to one is SQL that runs (`psql db <<EOF`).
    private static let sqlClients =
        #"psql|mysql|mariadb|sqlite3|duckdb|sqlcmd|clickhouse-client|mongosh|redis-cli|cqlsh"#
    /// … or piped into one after it, on the same line (`cat <<EOF | sh`).
    private static let shellAfterHeredoc = try? NSRegularExpression(
        pattern: #"^[^\n]*\|\s*(?:sudo\s+(?:-\S+\s+)*)?(?:\S*/)?"#
            +
            #"(?:(?:ba|z|da|k|fi|c|tc)?sh|python[0-9.]*|node|deno|bun|ruby|perl|php|osascript|lua|tclsh|pwsh"#
            + #"|xargs|swift|"# + sqlClients + #")\b"#)

    static func withoutHeredocBodies(_ command: String) -> String {
        guard command.contains("<<"), let heredoc else { return command }
        var result = command
        let range = NSRange(result.startIndex..., in: result)
        for match in heredoc.matches(in: result, range: range).reversed() {
            guard let found = Range(match.range, in: result),
                  let name = Range(match.range(at: 2), in: result)
            else { continue }
            let lineStart = result[..<found.lowerBound].lastIndex(of: "\n").map { result.index(after: $0) }
                ?? result.startIndex
            let lead = String(result[lineStart ..< found.lowerBound])
            // The rest of the `<<WORD` line: what the body is piped into.
            let headerEnd = result[found.lowerBound...].firstIndex(of: "\n") ?? found.upperBound
            let trail = String(result[result.index(found.lowerBound, offsetBy: 2) ..< headerEnd])
            let body = String(result[headerEnd ..< found.upperBound])
            let isRun = isMatch(shellBeforeHeredoc, lead) || isMatch(shellAfterHeredoc, trail)
            if isRun {
                guard isMatch(scriptHeredoc, lead + "\n" + trail),
                      !isMatch(startsProcess, body) else { continue }
                // A script that starts no program: its text is not commands, but
                // the files it opens are read.
                result.replaceSubrange(found, with: "<<" + result[name] + filesOpened(in: body))
                continue
            }
            if runsWrittenFile(lead: lead, trail: trail, rest: String(result[found.upperBound...])) {
                continue
            }
            result.replaceSubrange(found, with: "<<" + result[name])
        }
        return result
    }

    /// The body goes to a language's interpreter and to no shell: `python3 - <<EOF`.
    private static let scriptHeredoc = try? NSRegularExpression(
        pattern: #"\A(?!(?s:.*)(?<![\w.-])(?:(?:ba|z|da|k|fi|c|tc)?sh|ssh|sudo|eval|source|osascript|swift|xargs|"#
            + sqlClients +
            #")\b)(?s:.*)(?<![\w.-])(?:python[0-9.]*|node|deno|bun|ruby|perl|php|lua|Rscript)\b"#)
    /// How such a script starts a program.
    private static let startsProcess = try? NSRegularExpression(
        pattern: #"\b(?:subprocess|os\.system|os\.exec\w*|popen|pty\.spawn|child_process|exec(?:Sync|File)?|spawn(?:Sync)?"#
            + #"|system|shell_exec|passthru|IO\.popen)\b|Bun\.\$|%x[({\[]|(?<![\w`])`[^`\n]*`"#,
        options: .caseInsensitive)
    private static let opensFile = try? NSRegularExpression(
        pattern: #"\b(?:open|Path|expanduser|readFile(?:Sync)?|copy(?:file|2|tree)?|file_get_contents|read_text)"#
            + #"\(\s*[rbfu]?(['"])([^'"\n]+)\1"#)

    /// The files a script names where it opens them, one `read <path>` a line.
    private static func filesOpened(in body: String) -> String {
        guard let opensFile else { return "" }
        return opensFile.matches(in: body, range: NSRange(body.startIndex..., in: body)).compactMap {
            Range($0.range(at: 2), in: body).map { "\nread \"" + body[$0] + "\"" }
        }.joined()
    }

    private static let writtenFile = try? NSRegularExpression(
        pattern: #"(?:>\s*|\btee\s+(?:-a\s+)?)["']?([^\s"';&|<>]+)"#)

    /// `cat > x.sh <<EOF … EOF` followed by `bash x.sh`, `./x.sh` or `chmod +x x.sh`:
    /// the body was a file's content for one line only.
    private static func runsWrittenFile(lead: String, trail: String, rest: String) -> Bool {
        guard let writtenFile else { return false }
        for text in [lead, trail] {
            for match in writtenFile.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let range = Range(match.range(at: 1), in: text) else { continue }
                let name = NSRegularExpression
                    .escapedPattern(for: (String(text[range]) as NSString).lastPathComponent)
                let runs = try? NSRegularExpression(
                    pattern: #"(?:(?<![\w.-])(?:(?:ba|z|da|k)?sh|source|chmod|python[0-9.]*|node|ruby|perl|php)\s[^\n;&|]*"#
                        + #"|(?:^|[\s;&|(])(?:\.\s+)?(?:\.{0,2}|~|\$\w+)/\S*?)(?<![\w.-])"# + name +
                        #"(?![\w.-])"#)
                if isMatch(runs, rest) {
                    return true
                }
            }
        }
        return false
    }

    // MARK: - Quoted prose

    private static let messageFlagBefore = try? NSRegularExpression(
        pattern: #"(?:^|\s)(?:-m|--message)(?:=|\s*)$"#)
    private static let echoPart = try? NSRegularExpression(pattern: #"^\s*(?:echo|printf)\b"#)
    private static let interpreterPart = try? NSRegularExpression(
        pattern: #"^\s*(?:sudo\s+(?:-\S+\s+)*)?(?:\S*/)?(?:sh|bash|zsh|dash|python3?|perl|ruby|node|eval|base64|xargs)\b"#)
    private static let startupFileRedirect = try? NSRegularExpression(
        pattern: #">>?\s*["']?(?:~|\$\{?HOME\}?|/[\w/.-]*)?/?\.(?:zshrc|zshenv|zprofile|zlogin|bashrc|bash_profile|profile)\b"#)

    /// Removes text that is prose, not a command: the quoted argument of `-m` /
    /// `--message`, the quoted arguments of `echo` / `printf` and what `grep` and
    /// its like look for (`grep "\.pem"` names no file). An `echo` that is
    /// piped into a shell, an interpreter or `xargs`, or redirected into a shell
    /// startup file, keeps its text because that text runs or is used as paths.
    static func strippingQuotedArguments(_ command: String) -> String {
        guard ["-m", "echo", "printf", "grep", "rg", "ag", "ack"].contains(where: { ASCIIScan.contains(
            command,
            $0) })
        else {
            return command
        }
        let parts = splitCommandParts(command)
        var result = ""
        for (index, part) in parts.enumerated() {
            var body = part.body
            // A command substitution runs, whatever quotes surround it.
            if !body.contains("$("), !body.contains("`") {
                let isRun = runsItsText(parts, from: index, body: body)
                body = blankingQuotes(body, allQuoted: !isRun && isMatch(echoPart, body))
                if !isRun {
                    body = blankingSearchPattern(body)
                }
            }
            result += body + part.delimiter
        }
        return result
    }

    private static func isMatch(_ regex: NSRegularExpression?, _ text: String) -> Bool {
        guard let regex else { return false }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static func runsItsText(
        _ parts: [(body: String, delimiter: String)],
        from index: Int,
        body: String) -> Bool
    {
        if isMatch(startupFileRedirect, body) {
            return true
        }
        var next = index
        while parts[next].delimiter == "|", next + 1 < parts.count {
            next += 1
            if isMatch(interpreterPart, parts[next].body) {
                return true
            }
        }
        return false
    }

    /// Splits at unquoted `;`, `&`, `&&`, `|`, `||` and newlines, keeping the delimiters.
    static func splitCommandParts(_ text: String) -> [(body: String, delimiter: String)] {
        let chars = Array(text)
        var parts: [(body: String, delimiter: String)] = []
        var current = ""
        var quote: Character?
        var index = 0
        func flush(_ delimiter: String) {
            parts.append((current, delimiter))
            current = ""
            index += delimiter.count
        }
        while index < chars.count {
            let char = chars[index]
            let next: Character? = index + 1 < chars.count ? chars[index + 1] : nil
            if let open = quote {
                current.append(char)
                if char == "\\", open == "\"", let next {
                    current.append(next)
                    index += 2
                    continue
                }
                if char == open {
                    quote = nil
                }
                index += 1
                continue
            }
            switch char {
            case "\"", "'":
                quote = char
                current.append(char)
                index += 1
            case "\\":
                current.append(char)
                if let next {
                    current.append(next)
                }
                index += 2
            case ";", "\n":
                flush(String(char))
            case "&" where current.last == ">" || current.last == "<":
                current.append(char)
                index += 1
            case "&", "|":
                flush(next == char ? String([char, char]) : String(char))
            default:
                current.append(char)
                index += 1
            }
        }
        parts.append((current, ""))
        return parts
    }

    /// Replaces closed quoted strings with an empty pair: every one when
    /// `allQuoted`, else only the argument of an unquoted `-m` / `--message`.
    /// A redirect target (`> "file"`) is a path and is never blanked.
    private static func blankingQuotes(_ body: String, allQuoted: Bool) -> String {
        var result = ""
        var index = body.startIndex
        while index < body.endIndex {
            let char = body[index]
            guard char == "\"" || char == "'" else {
                result.append(char)
                index = body.index(after: index)
                continue
            }
            var end = body.index(after: index)
            while end < body.endIndex, body[end] != char {
                if char == "\"", body[end] == "\\" {
                    end = body.index(after: end)
                    if end == body.endIndex {
                        break
                    }
                }
                end = body.index(after: end)
            }
            guard end < body.endIndex else {
                result += body[index...]
                break
            }
            let lastSignificant = result.last { !$0.isWhitespace }
            let isRedirectTarget = lastSignificant == ">" || lastSignificant == "<"
            if !isRedirectTarget, allQuoted || isMatch(messageFlagBefore, result) {
                result += "\(char)\(char)"
            } else {
                result += body[index ... end]
            }
            index = body.index(after: end)
        }
        return result
    }

    static func tokens(in command: String) -> [String] {
        ASCIIScan.split(command[...], byte: ASCIIScan.isTokenSeparator, character: ASCIIScan.isTokenSeparator)
            .map(String.init)
    }

    static func normalizePathToken(_ raw: String) -> String {
        var token = raw
        while let first = token.first, first == "\"" || first == "'" {
            token.removeFirst()
        }
        while let last = token.last, last == "\"" || last == "'" {
            token.removeLast()
        }
        return expandHome(token)
    }

    static func normalizeGlob(_ pattern: String) -> String {
        expandHome(pattern)
    }

    private static func expandHome(_ value: String) -> String {
        if value.hasPrefix("${HOME}") {
            return "~" + value.dropFirst("${HOME}".count)
        }
        if value.hasPrefix("$HOME") {
            return "~" + value.dropFirst("$HOME".count)
        }
        // Edit tools record absolute paths (`/Users/demo/.zshrc`); rules are written
        // against `~` so they hold on every machine.
        for root in ["/Users/", "/home/"] where value.hasPrefix(root) {
            let rest = value.dropFirst(root.count)
            guard let slash = rest.firstIndex(of: "/") else { return "~" }
            return "~" + rest[slash...]
        }
        return value
    }
}
