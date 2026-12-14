// Owns only our LocalOnlyHotspotReservation and its pending permission request.
package dev.sshmobile.nearby

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

internal class NearbyHotspot(
    messenger: BinaryMessenger,
    private val activity: () -> Activity?,
) : PluginRegistry.RequestPermissionsResultListener {
    private val channel = MethodChannel(messenger, "ssh_mobile/nearby_network")
    private var id: Int? = null
    private var reply: MethodChannel.Result? = null
    private var release: (() -> Unit)? = null
    private var request = 5100
    private val permissions = if (Build.VERSION.SDK_INT >= 33) {
        arrayOf("android.permission.NEARBY_WIFI_DEVICES")
    } else arrayOf("android.permission.ACCESS_FINE_LOCATION")

    init { channel.setMethodCallHandler(::handle) }

    /** System setup is strictly user initiated. */
    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val generation = call.arguments as? Int ?: return result.error("invalid", null, null)
        if (call.method == "release") {
            if (generation == id) stop(false)
            return result.success(null)
        }
        if (call.method != "create") return result.notImplemented()
        if (Build.VERSION.SDK_INT < 26 || id != null) return result.error("unsupported", null, null)
        val host = activity() ?: return result.error("unavailable", null, null)
        id = generation
        reply = result
        if (allowed(host)) start(host, generation) else {
            request = if (request >= 5999) 5101 else request + 1
            host.requestPermissions(permissions, request)
        }
    }

    /** Recheck access after any system permission prompt. */
    private fun allowed(host: Activity) =
        permissions.all { host.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }

    /** Ignore stale permission results after cancellation or activity changes. */
    override fun onRequestPermissionsResult(code: Int, names: Array<out String>, grants: IntArray): Boolean {
        if (code != request || reply == null) return false
        val host = activity()
        val current = id
        if (host != null && current != null && allowed(host)) start(host, current) else stop(false)
        return true
    }

    /** API 26+ only. Capture reservation identity in the callback itself. */
    @SuppressLint("MissingPermission", "NewApi")
    private fun start(host: Activity, expected: Int) {
        if (Build.VERSION.SDK_INT < 26) return stop(false)
        val manager = host.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        val callback = object : WifiManager.LocalOnlyHotspotCallback() {
            /** Close an abandoned request immediately, without publishing credentials. */
            @Suppress("DEPRECATION")
            override fun onStarted(reservation: WifiManager.LocalOnlyHotspotReservation) {
                if (expected != id || reply == null) return reservation.close()
                release = { reservation.close() }
                val ssid: String?
                val key: String?
                if (Build.VERSION.SDK_INT >= 30) {
                    ssid = reservation.softApConfiguration.ssid
                    key = reservation.softApConfiguration.passphrase
                } else {
                    ssid = reservation.wifiConfiguration?.SSID?.removeSurrounding("\"")
                    key = reservation.wifiConfiguration?.preSharedKey?.removeSurrounding("\"")
                }
                if (ssid.isNullOrEmpty() || key.isNullOrEmpty()) return stop(false)
                reply?.success(mapOf("ssid" to ssid, "password" to key))
                reply = null
            }

            /** System policy can stop a reservation independently. */
            override fun onStopped() { if (id == expected) stop(true) }

            /** Return no OS details or network configuration on failure. */
            override fun onFailed(reason: Int) { if (id == expected) stop(true) }
        }
        try { manager.startLocalOnlyHotspot(callback, Handler(Looper.getMainLooper())) }
        catch (_: RuntimeException) { stop(false) }
    }

    /** Release only our subscription to the local-only network. */
    private fun stop(notify: Boolean) {
        val previous = id ?: return
        id = null
        val pending = reply
        reply = null
        runCatching { release?.invoke() }
        release = null
        pending?.error("unavailable", null, null)
        if (pending == null && notify) channel.invokeMethod("lost", previous)
    }

    /** No activity reservation survives engine detachment. */
    fun detach() = stop(true)

    /** Release the method handler and any delayed reservation. */
    fun close() {
        stop(false)
        channel.setMethodCallHandler(null)
    }
}
