import Foundation
import Security
import AVIRAStudioCore

/// Keychain-backed secure storage for the native shell. Mirrors the React
/// Native module AVIRAMediaCoreModule exactly — same service, account keys,
/// and accessibility — so a session token issued to the React Native app is
/// readable here and vice versa (issue #64 rule 4).
final class AVIRAKeychainSecureStorage: AVIRASecureStorage {
  private let service = AVIRAOAuthContract.keychainService

  func get(_ key: String) -> String? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: key,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne
    ]
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    guard status == errSecSuccess, let data = result as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }

  func set(_ key: String, value: String) throws {
    guard !key.isEmpty else {
      throw AVIRAOAuthError.secureStorage(message: "Secure storage key cannot be empty.")
    }
    let base: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: key
    ]
    let data = Data(value.utf8)
    let updateStatus = SecItemUpdate(base as CFDictionary, [kSecValueData as String: data] as CFDictionary)
    if updateStatus == errSecSuccess { return }
    guard updateStatus == errSecItemNotFound else {
      throw AVIRAOAuthError.secureStorage(
        message: "iOS could not update the Keychain value (status \(updateStatus))."
      )
    }
    var add = base
    add[kSecValueData as String] = data
    add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    let addStatus = SecItemAdd(add as CFDictionary, nil)
    guard addStatus == errSecSuccess else {
      throw AVIRAOAuthError.secureStorage(
        message: "iOS could not add the Keychain value (status \(addStatus))."
      )
    }
  }

  func delete(_ key: String) throws {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: key
    ]
    let status = SecItemDelete(query as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else {
      throw AVIRAOAuthError.secureStorage(
        message: "iOS could not delete the Keychain value (status \(status))."
      )
    }
  }
}
