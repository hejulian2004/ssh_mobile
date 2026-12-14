// Permission and lifecycle owner for foreground Android nearby discovery.
package dev.sshmobile.nearby

import android.app.Activity
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

class NearbyBluetoothPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler,
    PluginRegistry.RequestPermissionsResultListener {
    private lateinit var hotspot: NearbyHotspot
    private lateinit var channel: MethodChannel
    private var binding: ActivityPluginBinding? = null
    private var radio: NearbyRadio? = null
    private var generation: Int? = null
    private var pending: (() -> Unit)? = null
    private var result: MethodChannel.Result? = null
    private var request = 4300

    /** Register without instantiating a Bluetooth manager. */
    override fun onAttachedToEngine(engine: FlutterPlugin.FlutterPluginBinding) {
        hotspot = NearbyHotspot(engine.binaryMessenger) { binding?.activity }
        channel = MethodChannel(engine.binaryMessenger, "ssh_mobile/nearby")
        channel.setMethodCallHandler(this)
    }

    /** Request only permissions used by this OS and target SDK. */
    private fun required(activity: Activity): Array<String> {
        val names = mutableListOf<String>()
        if (Build.VERSION.SDK_INT >= 31) {
            names.addAll(listOf("BLUETOOTH_SCAN", "BLUETOOTH_CONNECT", "BLUETOOTH_ADVERTISE"))
        } else {
            names.add("ACCESS_FINE_LOCATION")
        }
        if (Build.VERSION.SDK_INT >= 37 && activity.applicationInfo.targetSdkVersion >= 37) {
            names.add("ACCESS_LOCAL_NETWORK")
        }
        return names.map { "android.permission.$it" }.toTypedArray()
    }

    /** Retain only a single permission request and reject stale cancellation. */
    override fun onMethodCall(call: MethodCall, reply: MethodChannel.Result) {
        val id = call.argument<Int>("generation")
        if (call.method == "stop") {
            if (generation == id) stop()
            reply.success(null)
            return
        }
        if (call.method != "start") return reply.notImplemented()
        val activity = binding?.activity ?: return reply.error("unavailable", null, null)
        val value = call.argument<ByteArray>("value")
        if (id == null || value == null || value.size !in 1..512) return reply.error("invalid", null, null)
        stop()
        generation = id
        result = reply
        val permissions = required(activity)
        pending = {
            if (permissions.any { activity.checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }) {
                finish("denied")
            } else {
                try {
                    val owner = NearbyRadio(activity.applicationContext, value) { method, data ->
                        if (generation == id) channel.invokeMethod(method, mapOf("generation" to id, "value" to data))
                    }
                    radio = owner
                    finish(owner.start())
                } catch (_: SecurityException) { finish("denied") }
                  catch (_: RuntimeException) { finish("unavailable") }
            }
        }
        if (permissions.any { activity.checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }) {
            request = (request + 1).coerceAtMost(4999)
            activity.requestPermissions(permissions, request)
        } else pending?.invoke()
    }

    /** A request cancelled during the system prompt cannot start the radio. */
    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, grants: IntArray): Boolean {
        if (code != request || pending == null) return false
        pending?.invoke()
        return true
    }

    /** Complete once, including when the original activity disappears. */
    private fun finish(error: String?) {
        pending = null
        val callback = result
        result = null
        if (error == null) callback?.success(null) else callback?.error(error, null, null)
    }

    /** Stop the exact owner, even after permission revocation. */
    private fun stop() {
        generation = null
        finish("unavailable")
        radio?.stop()
        radio = null
    }

    /** Register the activity permission delegate. */
    override fun onAttachedToActivity(activity: ActivityPluginBinding) {
        binding = activity
        activity.addRequestPermissionsResultListener(this)
        activity.addRequestPermissionsResultListener(hotspot)
    }

    /** Release all handles before the activity goes away. */
    override fun onDetachedFromActivity() {
        binding?.removeRequestPermissionsResultListener(this)
        binding?.removeRequestPermissionsResultListener(hotspot)
        hotspot.detach()
        binding = null
        stop()
    }

    /** Do not reuse the old activity while rotating. */
    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    /** Reattach without any implicit restart. */
    override fun onReattachedToActivityForConfigChanges(activity: ActivityPluginBinding) =
        onAttachedToActivity(activity)

    /** End callback delivery when the engine is detached. */
    override fun onDetachedFromEngine(engine: FlutterPlugin.FlutterPluginBinding) {
        stop()
        hotspot.close()
        channel.setMethodCallHandler(null)
    }
}
