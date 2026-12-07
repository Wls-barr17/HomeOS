package com.homeos.homeos.core

import java.security.SecureRandom
import java.security.MessageDigest
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec

/** PBKDF2 password storage for local-only accounts. Never stores plain passwords. */
object PasswordHasher {
    private const val ITERATIONS = 120_000
    private const val KEY_LENGTH_BITS = 256
    private const val SALT_BYTES = 16

    data class PasswordHash(val salt: ByteArray, val hash: ByteArray)

    fun create(password: CharArray): PasswordHash {
        val salt = ByteArray(SALT_BYTES).also(SecureRandom()::nextBytes)
        return PasswordHash(salt, derive(password, salt))
    }

    fun verify(password: CharArray, salt: ByteArray, expectedHash: ByteArray): Boolean {
        val actual = derive(password, salt)
        return MessageDigest.isEqual(actual, expectedHash)
    }

    private fun derive(password: CharArray, salt: ByteArray): ByteArray {
        val spec = PBEKeySpec(password, salt, ITERATIONS, KEY_LENGTH_BITS)
        return try {
            SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).encoded
        } finally {
            spec.clearPassword()
            password.fill('\u0000')
        }
    }
}
