import CryptoKit
import Foundation
import Security

/// The keychain did not give or take the key. The code is Apple's OSStatus.
struct KeychainFailed: Error {
  let code: OSStatus
}

/// Seals bytes with AES-256-GCM. The key is in the keychain of this iPhone only, and
/// is in no backup, so a copy of the sealed files is of no use elsewhere.
final class Sealer {
  private let keyName: String

  init(keyName: String) {
    self.keyName = keyName
  }

  func seal(_ plain: Data) throws -> Data {
    // Only nil for a nonce of another length than the standard one.
    try AES.GCM.seal(plain, using: key()).combined!
  }

  /// Throws CryptoKitError when the bytes were changed or the key is a new one.
  func open(_ sealed: Data) throws -> Data {
    try AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: key())
  }

  /// After this nothing that was sealed can be opened again.
  func deleteKey() throws {
    let status = SecItemDelete(query as CFDictionary)
    if status != errSecSuccess && status != errSecItemNotFound {
      throw KeychainFailed(code: status)
    }
  }

  private var query: [CFString: Any] {
    [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: "kevincalendar",
      kSecAttrAccount: keyName,
    ]
  }

  /// The key, made the first time it is needed.
  private func key() throws -> SymmetricKey {
    var search = query
    search[kSecReturnData] = true
    var found: CFTypeRef?
    let status = SecItemCopyMatching(search as CFDictionary, &found)
    if status == errSecItemNotFound { return try makeKey() }
    guard status == errSecSuccess, let bytes = found as? Data else {
      throw KeychainFailed(code: status)
    }
    return SymmetricKey(data: bytes)
  }

  private func makeKey() throws -> SymmetricKey {
    let newKey = SymmetricKey(size: .bits256)
    var item = query
    item[kSecValueData] = newKey.withUnsafeBytes { Data($0) }
    // The background sync needs it while the iPhone is locked.
    item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    let status = SecItemAdd(item as CFDictionary, nil)
    if status != errSecSuccess { throw KeychainFailed(code: status) }
    return newKey
  }
}
