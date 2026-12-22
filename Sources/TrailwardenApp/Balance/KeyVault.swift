// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation
import Security
import TrailwardenCore

/// The keys the reader pasted, in this Mac's login Keychain: encrypted by macOS,
/// readable by Trailwarden only, never synchronised and never written anywhere
/// else. A key leaves here for one reason, the request to its own service.
///
/// The calls may wait for the reader to unlock the Keychain, so they are made
/// off the main thread.
enum KeyVault {
    struct Failure: Error {
        let status: OSStatus
    }

    private static func query(_ service: BalanceService?) -> [CFString: Any] {
        var query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "app.trailwarden.balance",
            kSecAttrSynchronizable: false
        ]
        query[kSecAttrAccount] = service?.rawValue
        return query
    }

    /// The services with a key. Reads names only, so macOS never asks anything.
    static func services() -> Set<BalanceService> {
        var request = query(nil)
        request[kSecMatchLimit] = kSecMatchLimitAll
        request[kSecReturnAttributes] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &found) == errSecSuccess,
              let items = found as? [[CFString: Any]] else { return [] }
        return Set(items.compactMap {
            ($0[kSecAttrAccount] as? String).flatMap(BalanceService.init(rawValue:))
        })
    }

    static func save(_ key: String, for service: BalanceService) throws {
        try delete(service)
        var item = query(service)
        item[kSecAttrLabel] = "Trailwarden – \(service.name)"
        item[kSecValueData] = Data(key.utf8)
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    static func key(for service: BalanceService) throws -> String {
        var request = query(service)
        request[kSecReturnData] = true
        var found: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &found)
        guard status == errSecSuccess, let data = found as? Data else { throw Failure(status: status) }
        return String(decoding: data, as: UTF8.self)
    }

    static func delete(_ service: BalanceService) throws {
        let status = SecItemDelete(query(service) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }
}
