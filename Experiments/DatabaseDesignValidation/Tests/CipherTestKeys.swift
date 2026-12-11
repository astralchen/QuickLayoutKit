#if SQLITE_HAS_CODEC
import Foundation
import Security
import XCTest

enum CipherKeyRole: String, CaseIterable {
    case main, search, files, source, snapshot, wrong
}

struct CipherTestKeys {
    private static let service = "local.codex.quicklayoutkit.dbvalidation.xctest"
    private let account = UUID().uuidString

    func generate() throws {
        do {
            var keys = Set<Data>()
            for role in CipherKeyRole.allCases {
                var key = Data(count: 32)
                let status = key.withUnsafeMutableBytes { buffer in
                    SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
                }
                try requireSuccess(status, operation: "Generate random test key")
                XCTAssertTrue(keys.insert(key).inserted, "Database roles must use independent keys")
                var attributes = query(for: role)
                attributes[kSecValueData as String] = key
                attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
                try requireSuccess(SecItemAdd(attributes as CFDictionary, nil), operation: "Add test key")
                XCTAssertEqual(try read(role), key)
            }
        } catch {
            erase()
            throw error
        }
    }

    func read(_ role: CipherKeyRole) throws -> Data {
        var attributes = query(for: role)
        attributes[kSecReturnData as String] = true
        attributes[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(attributes as CFDictionary, &result)
        try requireSuccess(status, operation: "Read test key")
        return try XCTUnwrap(result as? Data, "The Keychain item must contain data")
    }

    func erase() {
        for role in CipherKeyRole.allCases {
            SecItemDelete(query(for: role) as CFDictionary)
        }
    }

    private func query(for role: CipherKeyRole) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: account + "." + role.rawValue,
        ]
    }

    private func requireSuccess(_ status: OSStatus, operation: String) throws {
        guard status == errSecSuccess else {
            throw IMStorageError("\(operation) failed with Keychain status \(status)")
        }
    }
}
#endif
