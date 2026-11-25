// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// Finds the machine a network command talks to, for R31. Only the commands the
/// rule names are understood; a command whose host cannot be read has none.
enum NetworkCommand {
    /// The first non-local host the command contacts, if any.
    static func remoteHost(name: String, arguments: [String], body: String) -> String? {
        let hosts: [String]
        switch name {
        case "curl", "wget", "http", "https", "httpie", "invoke-webrequest", "iwr":
            hosts = urlHosts(in: body) + (hasURL(body) ? [] : webBareHost(name, arguments))
        case "scp", "rsync":
            hosts = urlHosts(in: body) + copyHosts(arguments)
        case "ssh":
            hosts = urlHosts(in: body) + sshHost(arguments)
        case "nc", "ncat":
            hosts = ncHost(arguments)
        default:
            return nil
        }
        return hosts.first { !isLocal($0) }
    }

    /// localhost, 127.0.0.0/8, ::1, `*.local` and `*.localhost`; and what is not a host at all.
    static func isLocal(_ host: String) -> Bool {
        var value = host.lowercased()
        while value.hasSuffix(".") {
            value.removeLast()
        }
        if value.isEmpty || value.hasPrefix("$") || value == "localhost" || value == "::1" {
            return true
        }
        if value.hasSuffix(".local") || value.hasSuffix(".localhost") {
            return true
        }
        let octets = value.split(separator: ".", omittingEmptySubsequences: false)
        return octets.count == 4 && octets[0] == "127" && octets.allSatisfy { Int($0) != nil }
    }

    private static let urlPattern = try? NSRegularExpression(pattern: #"[A-Za-z][A-Za-z0-9+.-]*://[^\s'"]+"#)

    private static func hasURL(_ text: String) -> Bool {
        !urlHosts(in: text).isEmpty
    }

    private static func urlHosts(in text: String) -> [String] {
        guard let urlPattern else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return urlPattern.matches(in: text, range: range).compactMap { match in
            Range(match.range, in: text).flatMap { host(ofURL: String(text[$0])) }
        }
    }

    private static func host(ofURL url: String) -> String? {
        guard let marker = url.range(of: "://") else { return nil }
        var authority = url[marker.upperBound...]
        if let end = authority.firstIndex(where: { "/?#".contains($0) }) {
            authority = authority[..<end]
        }
        if let at = authority.lastIndex(of: "@") {
            authority = authority[authority.index(after: at)...]
        }
        if authority.hasPrefix("["), let close = authority.firstIndex(of: "]") {
            return String(authority[authority.index(after: authority.startIndex) ..< close])
        }
        let host = authority.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).first
        return host.map(String.init).flatMap { $0.isEmpty ? nil : $0 }
    }

    // MARK: - Without a scheme

    private static let webValuedFlags: Set<String> = [
        "-o", "-d", "-h", "-x", "-u", "-a", "-e", "-f", "-t", "-b", "-c", "-w", "-m", "-p", "-q",
        "--output", "--data", "--data-raw", "--data-binary", "--data-urlencode", "--header", "--request",
        "--user", "--user-agent", "--referer", "--form", "--upload-file", "--cookie", "--cookie-jar",
        "--proxy", "--max-time", "--output-document", "--post-data", "--post-file", "--directory-prefix"
    ]

    /// `curl example.test/x`, `http POST api.example.test`: a bare host with a dot
    /// (or `localhost`), skipping flag values, HTTP methods and request items.
    private static func webBareHost(_ command: String, _ arguments: [String]) -> [String] {
        var skip = false
        for word in arguments {
            if skip {
                skip = false
                continue
            }
            if word.hasPrefix("-") {
                // Case-sensitive flags differ: wget `-O file` takes a value, curl `-O` does not.
                let key = word.lowercased()
                if webValuedFlags.contains(key) || (command == "wget" && word == "-O") {
                    skip = !word.contains("=")
                }
                continue
            }
            if word == word.uppercased(), word.allSatisfy(\.isLetter) || word.contains("=") {
                continue
            }
            if word.contains("="), !word.contains("/") {
                continue
            }
            let authority = word.split(separator: "/", maxSplits: 1).first.map(String.init) ?? word
            let host = authority.split(separator: ":", maxSplits: 1).first.map(String.init) ?? authority
            let pattern = #"^[A-Za-z0-9.-]+$"#
            if host.range(of: pattern, options: .regularExpression) != nil,
               host.contains(".") || host == "localhost"
            {
                return [host]
            }
        }
        return []
    }

    /// `host:path` or `user@host:path` arguments of scp and rsync.
    private static func copyHosts(_ arguments: [String]) -> [String] {
        arguments.compactMap { word in
            guard !word.hasPrefix("-"), !word.hasPrefix("/"), !word.hasPrefix("."), !word.hasPrefix("~"),
                  let colon = word.firstIndex(of: ":"), !word.contains("://") else { return nil }
            var host = String(word[..<colon])
            if let at = host.lastIndex(of: "@") {
                host = String(host[host.index(after: at)...])
            }
            if host.hasPrefix("["), host.hasSuffix("]") {
                host = String(host.dropFirst().dropLast())
            }
            // A slash before the colon is a path; one letter is a drive.
            return host.contains("/") || host.count < 2 ? nil : host
        }
    }

    private static let sshValuedFlags: Set<String> = [
        "-p", "-i", "-l", "-o", "-f", "-j", "-L", "-R", "-D", "-b", "-c", "-E", "-e", "-I", "-m", "-O", "-Q",
        "-S", "-W", "-w", "-B", "-F", "-J"
    ]

    private static func sshHost(_ arguments: [String]) -> [String] {
        var skip = false
        for word in arguments {
            if skip {
                skip = false
            } else if word.hasPrefix("-") {
                skip = sshValuedFlags.contains(word)
            } else if !word.contains("://") {
                let host = word.split(separator: "@").last.map(String.init) ?? word
                return [host]
            }
        }
        return []
    }

    private static let ncValuedFlags: Set<String> = [
        "-p",
        "-s",
        "-w",
        "-i",
        "-I",
        "-O",
        "-T",
        "-X",
        "-x",
        "-m",
        "-e",
        "-c"
    ]

    private static func ncHost(_ arguments: [String]) -> [String] {
        var skip = false
        for word in arguments {
            if skip {
                skip = false
                continue
            }
            let isShortFlag = word.hasPrefix("-") && !word.hasPrefix("--")
            if word == "--listen" || (isShortFlag && word.contains("l")) {
                return []
            }
            if word.hasPrefix("-") {
                skip = ncValuedFlags.contains(word)
                continue
            }
            return Int(word) == nil ? [word] : []
        }
        return []
    }
}
