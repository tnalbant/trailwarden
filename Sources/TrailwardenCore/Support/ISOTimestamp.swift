// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// Reads `2026-01-31T09:05:07.123Z`, the form every transcript line carries.
/// `ISO8601DateFormatter` gives the same answer some fifty times slower, and a
/// first scan reads hundreds of thousands of these.
enum ISOTimestamp {
    /// `nil` for any other form (an offset, no or longer fractions, a day that does
    /// not exist): the caller then asks the formatter.
    static func date(_ text: String) -> Date? {
        var text = text
        return text.withUTF8 { bytes -> Date? in
            guard bytes.count == 24,
                  bytes[4] == dash, bytes[7] == dash, bytes[10] == UInt8(ascii: "T"),
                  bytes[13] == colon, bytes[16] == colon, bytes[19] == UInt8(ascii: "."),
                  bytes[23] == UInt8(ascii: "Z"),
                  let year = number(bytes, 0 ..< 4), let month = number(bytes, 5 ..< 7),
                  let day = number(bytes, 8 ..< 10), let hour = number(bytes, 11 ..< 13),
                  let minute = number(bytes, 14 ..< 16), let second = number(bytes, 17 ..< 19),
                  let millisecond = number(bytes, 20 ..< 23),
                  year >= 1970, (1 ... 12).contains(month), day >= 1, day <= days(in: month, of: year),
                  hour < 24, minute < 60, second < 60
            else { return nil }
            let seconds = daysSince1970(year, month, day) * 86400 + hour * 3600 + minute * 60 + second
            // Rounded the way the formatter rounds, so both give the same bits.
            return Date(timeIntervalSinceReferenceDate: Double(seconds * 1000 + millisecond) / 1000
                - Date.timeIntervalBetween1970AndReferenceDate)
        }
    }

    private static let dash = UInt8(ascii: "-")
    private static let colon = UInt8(ascii: ":")

    private static func number(_ bytes: UnsafeBufferPointer<UInt8>, _ range: Range<Int>) -> Int? {
        var value = 0
        for index in range {
            let digit = Int(bytes[index]) - 0x30
            guard (0 ... 9).contains(digit) else { return nil }
            value = value * 10 + digit
        }
        return value
    }

    private static func days(in month: Int, of year: Int) -> Int {
        switch month {
        case 2: (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    /// Days from 1 January 1970 in the Gregorian calendar, counting years from
    /// March so that the leap day comes last.
    private static func daysSince1970(_ year: Int, _ month: Int, _ day: Int) -> Int {
        let shifted = month <= 2 ? year - 1 : year
        let monthFromMarch = (month + 9) % 12
        let dayOfYear = (153 * monthFromMarch + 2) / 5 + day - 1
        return shifted * 365 + shifted / 4 - shifted / 100 + shifted / 400 + dayOfYear - 719_468
    }
}
