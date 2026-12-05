package com.example.ssh_mobile

import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import javax.crypto.AEADBadTagException
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class BinaryDataCipherTest {
    private val key = ByteArray(32)
    private val nonce = ByteArray(12)
    private val ciphertext = hex("cea7403d4d606b6e074ec5d3baf39d18")
    private val tag = hex("d0d1c8a799996bf0265b98b5d48ab919")

    @Test
    fun opensExistingAes256GcmEnvelope() {
        assertArrayEquals(ByteArray(16), BinaryDataCipher.open(key, nonce, ciphertext, tag))
    }

    @Test
    fun rejectsTamperedDataAndInvalidDimensions() {
        val tampered = ciphertext.clone()
        tampered[0] = 1
        assertThrows(AEADBadTagException::class.java) {
            BinaryDataCipher.open(key, nonce, tampered, tag)
        }
        assertThrows(IllegalArgumentException::class.java) {
            BinaryDataCipher.open(key, ByteArray(11), ciphertext, tag)
        }
        assertThrows(IllegalArgumentException::class.java) {
            BinaryDataCipher.open(key, nonce, ciphertext, ByteArray(15))
        }
        assertThrows(IllegalArgumentException::class.java) {
            BinaryDataCipher.seal(ByteArray(16), ciphertext)
        }
    }

    @Test
    fun usesFreshNoncesAndReturnsTheV1TagSeparately() {
        val first = BinaryDataCipher.seal(key, ciphertext)
        val second = BinaryDataCipher.seal(key, ciphertext)
        assertEquals(12, first.nonce.size)
        assertEquals(ciphertext.size + 16, first.combined.size)
        assertFalse(first.nonce.contentEquals(second.nonce))
        val body = first.combined.copyOfRange(0, ciphertext.size)
        val mac = first.combined.copyOfRange(ciphertext.size, first.combined.size)
        assertArrayEquals(ciphertext, BinaryDataCipher.open(key, first.nonce, body, mac))
    }

    @Test
    fun channelRejectsMalformedAndUnauthenticatedInputsWithoutReturningData() {
        val plugin = BinaryDataCipherPlugin()
        val invalid = Reply()
        plugin.onMethodCall(MethodCall("seal", mapOf("key" to "wrong type")), invalid)
        assertEquals("invalid_cipher_input", invalid.errorCode)
        assertNull(invalid.value)

        val authenticationFailure = Reply()
        val requestKey = ByteArray(32) { 1 }
        plugin.onMethodCall(
            MethodCall(
                "open",
                mapOf("key" to requestKey, "nonce" to nonce, "bytes" to ciphertext, "tag" to tag),
            ),
            authenticationFailure,
        )
        assertEquals("binary_cipher_failed", authenticationFailure.errorCode)
        assertNull(authenticationFailure.value)
        assertArrayEquals(ByteArray(32), requestKey)

        val unknown = Reply()
        plugin.onMethodCall(MethodCall("unknown", null), unknown)
        assertTrue(unknown.unimplemented)
    }

    private class Reply : MethodChannel.Result {
        var value: Any? = null
        var errorCode: String? = null
        var unimplemented = false

        override fun success(result: Any?) {
            value = result
        }

        override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
            this.errorCode = errorCode
            assertNull(errorMessage)
            assertNull(errorDetails)
        }

        override fun notImplemented() {
            unimplemented = true
        }
    }

    private fun hex(value: String): ByteArray =
        value.chunked(2).map { it.toInt(16).toByte() }.toByteArray()
}
