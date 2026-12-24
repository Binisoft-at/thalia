// Copy of BinisoftKit v1.2 AI (handbook main 80eda4e), app side – delete when Vendor/BinisoftKit is synced to v1.2
// Thalia changes (propose them for the kit): the shared group comes straight from Info.plist (the vendored v1
// `AppIdentifiers` has no `sharedKeychainGroup`), German texts for the person, English log lines.
#if os(iOS) || os(macOS)
import Foundation
import Security
import BinisoftKit
import ThaliaCore

/// The owner's Anthropic API key in the Keychain – the only place it is ever stored.
///
/// One generic password (service `at.binisoft.ai.anthropic`, account `api-key`) in the keychain access group every
/// Binisoft app shares (Info.plist `BinisoftSharedKeychainGroup` = `$(SHARED_KEYCHAIN_GROUP)`), synchronizable through
/// iCloud Keychain: pasted once in any app's Settings → AI, it works in all Binisoft apps on all the owner's devices.
///
/// Without the shared group (unsigned builds, a missing entitlement) the key is kept in the app's own group and a
/// notice is logged. The key itself is never logged or shown – only `AIKey.hint`.
enum AIKeychain {
    static let service = "at.binisoft.ai.anthropic"
    static let account = "api-key"
    /// The Info.plist key with the shared keychain group (iOS and macOS, not the watch).
    static let sharedGroupKey = "BinisoftSharedKeychainGroup"

    /// The shared keychain group from Info.plist; nil when it is missing or unresolved ("$(SHARED_KEYCHAIN_GROUP)").
    static var sharedGroup: String? {
        group(from: Bundle.main.infoDictionary ?? [:])
    }

    /// The group in an Info.plist dictionary – empty values and unresolved build settings count as missing.
    static func group(from info: [String: Any]) -> String? {
        guard let text = (info[sharedGroupKey] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty, !text.contains("$(") else { return nil }
        return text
    }

    /// Where the key was saved.
    enum Location: Sendable, Equatable {
        /// Shared by every Binisoft app.
        case shared
        /// Only this app (the shared group wasn't available).
        case thisApp
    }

    /// The Keychain refused to save the key.
    struct SaveError: Error, Sendable, Equatable {
        let status: OSStatus

        /// For the person.
        var message: String {
            "Der Schlüssel konnte nicht im Schlüsselbund gesichert werden (Fehler \(status)). Starte das Gerät neu und versuch es noch einmal."
        }
    }

    // MARK: Read

    /// The saved key, or nil.
    static func read(sharedGroup: String? = AIKeychain.sharedGroup) -> String? {
        if let sharedGroup, let key = copy(group: sharedGroup) { return key }
        return copy(group: nil)
    }

    /// Whether a key is saved (without handing it out).
    static func hasKey(sharedGroup: String? = AIKeychain.sharedGroup) -> Bool {
        read(sharedGroup: sharedGroup) != nil
    }

    private static func copy(group: String?) -> String? {
        var query = baseQuery(group: group)
        query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data,
              let key = String(data: data, encoding: .utf8), !key.isEmpty else {
            if status != errSecSuccess, status != errSecItemNotFound, status != errSecMissingEntitlement {
                AppLog.warning("AI key: Keychain read failed (\(status))", category: "ai")
            }
            return nil
        }
        return key
    }

    // MARK: Save and delete

    /// Saves the key, replacing any earlier one. Returns where it went.
    @discardableResult
    static func save(_ key: String, sharedGroup: String? = AIKeychain.sharedGroup) throws -> Location {
        let data = Data(key.utf8)
        deleteAll()
        if let sharedGroup {
            let status = add(data, group: sharedGroup)
            if status == errSecSuccess {
                AppLog.info("AI key saved (\(AIKey.hint(for: key)), shared by all Binisoft apps)", category: "ai")
                return .shared
            }
            AppLog.notice("AI key: shared keychain group unavailable (\(status)) – saving for this app only", category: "ai")
        } else {
            AppLog.notice("AI key: no shared keychain group in Info.plist – saving for this app only", category: "ai")
        }
        let status = add(data, group: nil)
        guard status == errSecSuccess else {
            AppLog.error("AI key: Keychain save failed (\(status))", category: "ai")
            throw SaveError(status: status)
        }
        AppLog.info("AI key saved (\(AIKey.hint(for: key)), this app only)", category: "ai")
        return .thisApp
    }

    /// Removes the key everywhere this app can reach: from every Binisoft app on every device of the owner (iCloud
    /// Keychain syncs the deletion).
    static func delete() {
        deleteAll()
        AppLog.notice("AI key removed", category: "ai")
    }

    private static func add(_ data: Data, group: String?) -> OSStatus {
        var attributes = baseQuery(group: group)
        attributes[kSecValueData as String] = data
        attributes[kSecAttrSynchronizable as String] = true
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        attributes[kSecAttrLabel as String] = "Anthropic API key (Binisoft apps)"
        attributes[kSecAttrDescription as String] = "Used by the AI features of Binisoft apps"
        return SecItemAdd(attributes as CFDictionary, nil)
    }

    private static func deleteAll() {
        // No access group: every group this app may use (the shared one and its own).
        var query = baseQuery(group: nil)
        query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess, status != errSecItemNotFound {
            AppLog.warning("AI key: Keychain delete failed (\(status))", category: "ai")
        }
    }

    private static func baseQuery(group: String?) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecUseDataProtectionKeychain as String: true,
        ]
        if let group { query[kSecAttrAccessGroup as String] = group }
        return query
    }
}
#endif
