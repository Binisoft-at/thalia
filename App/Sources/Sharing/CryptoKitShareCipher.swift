import Foundation
import CryptoKit
import ThaliaCore

// Kv12 wave 3 – "Teilen und Rechenschaft": the App's cipher for the public records (Core's `ShareCipher`). Every payload is
// sealed on the device with AES-GCM-256 under the invite's random key (32 bytes, only in the link and in the two people's
// private data); a record's name is the first 40 hex characters of SHA-256 over "thalia-share|<token>|<slot>"
// (`ShareRecordNaming`), so nobody who lists public records learns anything linkable. CryptoKit is the OS's encryption
// with standard algorithms (data protection only) – `ITSAppUsesNonExemptEncryption` stays as it is.

/// AES-GCM-256 and SHA-256 from CryptoKit.
///
///     let codec = ShareCodec(cipher: CryptoKitShareCipher())
///     let value = try codec.value(snapshot, key: share.key)   // "a1:" + base64(nonce + ciphertext + tag)
struct CryptoKitShareCipher: ShareCipher {
    /// The base64 text of `data` sealed under `key` (32 bytes): nonce (12) + ciphertext + tag (16), CryptoKit's
    /// `combined` form. Throws `ShareError.invalidInvite` for a key of another length.
    func seal(_ data: Data, key: Data) throws -> String {
        guard key.count == 32 else { throw ShareError.invalidInvite }
        let box: AES.GCM.SealedBox = try AES.GCM.seal(data, using: SymmetricKey(data: key))
        // With the default 12-byte nonce `combined` is always there.
        guard let combined: Data = box.combined else { throw ShareError.damaged }
        return combined.base64EncodedString()
    }

    /// The bytes sealed in `text` (base64 of the combined box); throws for a wrong key, changed data or text that isn't
    /// base64 (`ShareCodec` turns every failure into `ShareError.damaged`).
    func open(_ text: String, key: Data) throws -> Data {
        guard key.count == 32 else { throw ShareError.invalidInvite }
        let trimmed: String = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let combined = Data(base64Encoded: trimmed) else { throw ShareError.damaged }
        let box: AES.GCM.SealedBox = try AES.GCM.SealedBox(combined: combined)
        return try AES.GCM.open(box, using: SymmetricKey(data: key))
    }

    /// The 32-byte SHA-256 digest of `data`.
    func sha256(_ data: Data) -> Data {
        let digest: SHA256.Digest = SHA256.hash(data: data)
        return Data(digest)
    }
}
