package com.homeos.homeos.core

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PasswordHasherTest {
    @Test
    fun `password hash verifies correct password and rejects incorrect password`() {
        val stored = PasswordHasher.create("micontrasena-segura".toCharArray())

        assertTrue(PasswordHasher.verify("micontrasena-segura".toCharArray(), stored.salt, stored.hash))
        assertFalse(PasswordHasher.verify("otra-contrasena".toCharArray(), stored.salt, stored.hash))
    }

    @Test
    fun `each password receives a unique salt`() {
        val first = PasswordHasher.create("micontrasena-segura".toCharArray())
        val second = PasswordHasher.create("micontrasena-segura".toCharArray())

        assertFalse(first.salt.contentEquals(second.salt))
        assertFalse(first.hash.contentEquals(second.hash))
    }
}
