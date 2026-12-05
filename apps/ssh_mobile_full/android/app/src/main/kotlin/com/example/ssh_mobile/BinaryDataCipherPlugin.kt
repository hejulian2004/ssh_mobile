package com.example.ssh_mobile

import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.security.GeneralSecurityException
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/** Engine-owned accelerator for binary cache encryption. Dart owns the envelope and key store. */
internal class BinaryDataCipherPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val messenger = binding.binaryMessenger
        channel = MethodChannel(
            messenger,
            "ssh_mobile/binary_data_cipher",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        val key = args?.get("key") as? ByteArray
        fun bytes(field: String): ByteArray = requireNotNull(args?.get(field) as? ByteArray)
        try {
            when (call.method) {
                "seal" -> {
                    val sealed = BinaryDataCipher.seal(
                        requireNotNull(key),
                        bytes("bytes"),
                    )
                    result.success(mapOf("nonce" to sealed.nonce, "combined" to sealed.combined))
                }
                "open" -> result.success(
                    BinaryDataCipher.open(
                        requireNotNull(key),
                        bytes("nonce"),
                        bytes("bytes"),
                        bytes("tag"),
                    ),
                )
                else -> result.notImplemented()
            }
        } catch (_: IllegalArgumentException) {
            result.error("invalid_cipher_input", null, null)
        } catch (_: GeneralSecurityException) {
            result.error("binary_cipher_failed", null, null)
        } finally {
            key?.fill(0)
        }
    }
}

internal object BinaryDataCipher {
    private const val TRANSFORMATION = "AES/GCM/NoPadding"
    private const val MAX_BYTES = 32 * 1024 * 1024
    private const val NONCE_BYTES = 12
    private const val TAG_BYTES = 16

    data class Sealed(val nonce: ByteArray, val combined: ByteArray)

    fun seal(key: ByteArray, plaintext: ByteArray): Sealed {
        require(key.size == 32 && plaintext.size <= MAX_BYTES)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, SecretKeySpec(key, "AES"))
        val nonce = cipher.iv
        require(nonce.size == NONCE_BYTES)
        return Sealed(nonce, cipher.doFinal(plaintext))
    }

    fun open(key: ByteArray, nonce: ByteArray, ciphertext: ByteArray, tag: ByteArray): ByteArray {
        require(key.size == 32 && ciphertext.size <= MAX_BYTES)
        require(nonce.size == NONCE_BYTES && tag.size == TAG_BYTES)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(
            Cipher.DECRYPT_MODE,
            SecretKeySpec(key, "AES"),
            GCMParameterSpec(TAG_BYTES * 8, nonce),
        )
        val combined = ciphertext.copyOf(ciphertext.size + TAG_BYTES)
        tag.copyInto(combined, destinationOffset = ciphertext.size)
        return cipher.doFinal(combined)
    }
}
