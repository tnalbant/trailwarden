// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// What a text must hold before one of the costly expressions can match it, told
/// from its bytes in one pass. A word is not enough for these: `token` is in every
/// record of an agent that counts its tokens, and a long blob has no word at all.
///
/// It only ever errs towards "may be": the expression then decides.
enum SecretShape: Sendable {
    /// 64 letters, digits, `+` or `/` in a row.
    case longRun
    /// Eight digits, a colon and 35 characters of a token.
    case botToken
    /// A name that says its value is a secret, and then `:` or `=`.
    case namedValue

    /// The names, lowercased.
    static let names = [
        "token", "secret", "passwd", "password", "passphrase", "api_key", "api-key", "apikey", "access_key",
        "access-key", "accesskey", "private_key", "private-key", "privatekey", "credential", "credentials"
    ]
    private static let nameBytes = names.map { Array($0.utf8) }

    func mayBe(in text: String) -> Bool {
        var text = text
        return text.withUTF8 { bytes in
            switch self {
            case .longRun: Self.hasLongRun(bytes)
            case .botToken: Self.hasBotToken(bytes)
            case .namedValue: Self.hasNamedValue(bytes)
            }
        }
    }

    private static func hasLongRun(_ bytes: UnsafeBufferPointer<UInt8>) -> Bool {
        var run = 0
        for byte in bytes {
            run = isLetterOrDigit(byte) || byte == UInt8(ascii: "+") || byte == UInt8(ascii: "/") ? run + 1 :
                0
            if run == 64 {
                return true
            }
        }
        return false
    }

    private static func hasBotToken(_ bytes: UnsafeBufferPointer<UInt8>) -> Bool {
        var digits = 0
        for (index, byte) in bytes.enumerated() {
            if isDigit(byte) {
                digits += 1
                continue
            }
            if byte == UInt8(ascii: ":"), digits >= 8, index + 35 < bytes.count,
               bytes[(index + 1) ... (index + 35)].allSatisfy({
                   isLetterOrDigit($0) || $0 == UInt8(ascii: "_") || $0 == UInt8(ascii: "-")
               })
            {
                return true
            }
            digits = 0
        }
        return false
    }

    private static func hasNamedValue(_ bytes: UnsafeBufferPointer<UInt8>) -> Bool {
        for (index, byte) in bytes.enumerated()
            where byte == UInt8(ascii: ":") || byte == UInt8(ascii: "=")
        {
            // Back over what may stand between the name and the sign:
            // `token\" : `, `token" =`, `token=`.
            var end = index
            while end > 0, bytes[end - 1] == 0x20 || (0x09 ... 0x0D).contains(bytes[end - 1]) {
                end -= 1
            }
            // Part of a character outside ASCII, which may be a space as well.
            if end > 0, bytes[end - 1] >= 0x80 {
                return true
            }
            if end > 0, bytes[end - 1] == UInt8(ascii: "\"") || bytes[end - 1] == UInt8(ascii: "'") {
                end -= 1
            }
            while end > 0, bytes[end - 1] == UInt8(ascii: "\\") {
                end -= 1
            }
            if nameBytes.contains(where: { ends(bytes[..<end], with: $0) }) {
                return true
            }
        }
        return false
    }

    private static func ends(_ text: Slice<UnsafeBufferPointer<UInt8>>, with name: [UInt8]) -> Bool {
        guard text.count >= name.count else { return false }
        var index = text.endIndex
        for letter in name.reversed() {
            index -= 1
            let byte = text[index]
            guard (isCapital(byte) ? byte | 0x20 : byte) == letter else { return false }
        }
        return true
    }

    private static func isDigit(_ byte: UInt8) -> Bool {
        (0x30 ... 0x39).contains(byte)
    }

    private static func isCapital(_ byte: UInt8) -> Bool {
        (0x41 ... 0x5A).contains(byte)
    }

    private static func isLetterOrDigit(_ byte: UInt8) -> Bool {
        isDigit(byte) || isCapital(byte) || (0x61 ... 0x7A).contains(byte)
    }
}
