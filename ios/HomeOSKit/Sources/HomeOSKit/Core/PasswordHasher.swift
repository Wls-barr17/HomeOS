import Foundation
import CommonCrypto
import Security

/// PBKDF2-HMAC-SHA256 password storage for local-only accounts (same parameters as Android). Never stores plain passwords.
public enum PasswordHasher {
    static let iterations: UInt32 = 120_000
    static let keyLength = 32
    static let saltLength = 16

    public struct PasswordHash: Equatable { public let salt: Data; public let hash: Data }

    public static func create(_ password: String) -> PasswordHash {
        var salt = Data(count: saltLength)
        let status = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, saltLength, $0.baseAddress!) }
        precondition(status == errSecSuccess, "Could not generate a salt")
        return PasswordHash(salt: salt, hash: derive(password, salt))
    }

    public static func verify(_ password: String, salt: Data, expected: Data) -> Bool {
        let actual = derive(password, salt)
        // Constant-time comparison.
        guard actual.count == expected.count else { return false }
        var diff: UInt8 = 0
        for (a, b) in zip(actual, expected) { diff |= a ^ b }
        return diff == 0
    }

    static func derive(_ password: String, _ salt: Data) -> Data {
        var out = Data(count: keyLength)
        let pwLength = password.utf8.count
        let status = out.withUnsafeMutableBytes { outPtr in
            salt.withUnsafeBytes { saltPtr in
                password.withCString { pwChars in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pwChars, pwLength,
                                         saltPtr.bindMemory(to: UInt8.self).baseAddress!, salt.count,
                                         CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), iterations,
                                         outPtr.bindMemory(to: UInt8.self).baseAddress!, keyLength)
                }
            }
        }
        precondition(status == kCCSuccess, "PBKDF2 failed")
        return out
    }
}
