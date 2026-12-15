// Per-window BLE central and optional peripheral. No bonding or device-name lookup.
package dev.sshmobile.nearby

import android.annotation.SuppressLint
import android.bluetooth.*
import android.bluetooth.le.*
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import android.os.SystemClock
import java.util.UUID

@SuppressLint("MissingPermission")
internal class NearbyRadio(
    private val context: Context,
    private val value: ByteArray,
    private val emit: (String, Any) -> Unit,
) {
    private val service = UUID.fromString("343654ca-f0a9-49fd-90ab-4bd98149aa21")
    private val field = UUID.fromString("343654ca-f0a9-49fd-90ab-4bd98149aa22")
    private val main = Handler(Looper.getMainLooper())
    private val manager = context.getSystemService(BluetoothManager::class.java)
    private val readers = mutableSetOf<BluetoothGatt>()
    private val cooldown = mutableMapOf<BluetoothDevice, Long>()
    private var server: BluetoothGattServer? = null
    private var scanner: BluetoothLeScanner? = null
    private var advertiser: BluetoothLeAdvertiser? = null
    @Volatile private var active = true

    /** Run stack events on the platform thread and ignore detached callbacks. */
    private fun dispatch(work: () -> Unit) {
        main.post {
            if (active) {
                try { work() }
                catch (_: SecurityException) { emit("error", "denied") }
                catch (_: RuntimeException) { emit("error", "unavailable") }
            }
        }
    }

    private val power = object : BroadcastReceiver() {
        /** A system radio shutdown also invalidates outstanding reads. */
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action != BluetoothAdapter.ACTION_STATE_CHANGED) return
            val state = intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, BluetoothAdapter.ERROR)
            if (state == BluetoothAdapter.STATE_OFF || state == BluetoothAdapter.STATE_TURNING_OFF) {
                dispatch { emit("error", "disabled") }
            }
        }
    }

    private val advertising = object : AdvertiseCallback() {}
    private val peripheral = object : BluetoothGattServerCallback() {
        /** Publish only the UUID after the descriptor is readable. */
        override fun onServiceAdded(status: Int, record: BluetoothGattService) {
            if (status != BluetoothGatt.GATT_SUCCESS) return
            dispatch {
                val settings = AdvertiseSettings.Builder().setConnectable(true)
                    .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_BALANCED).build()
                val data = AdvertiseData.Builder().addServiceUuid(ParcelUuid(service)).build()
                advertiser?.startAdvertising(settings, data, advertising)
            }
        }

        /** Respect read-blob offsets when the central negotiates a small MTU. */
        override fun onCharacteristicReadRequest(
            device: BluetoothDevice, requestId: Int, offset: Int, characteristic: BluetoothGattCharacteristic,
        ) {
            dispatch {
                val ok = characteristic.uuid == field && offset in 0..value.size
                val status = if (ok) BluetoothGatt.GATT_SUCCESS else BluetoothGatt.GATT_INVALID_OFFSET
                server?.sendResponse(device, requestId, status, offset,
                    if (ok) value.copyOfRange(offset, value.size) else null)
            }
        }
    }

    private val scan = object : ScanCallback() {
        /** Connect once per sighting period and bound stalled GATT requests. */
        override fun onScanResult(type: Int, result: ScanResult) {
            dispatch {
                val now = SystemClock.elapsedRealtime()
                cooldown.entries.removeAll { it.value < now }
                val device = result.device
                if (readers.size >= 4 || cooldown.size >= 32 || cooldown.containsKey(device)) return@dispatch
                cooldown[device] = now + 10000
                val link = device.connectGatt(context, false, client, BluetoothDevice.TRANSPORT_LE)
                    ?: return@dispatch
                readers.add(link)
                main.postDelayed({ finish(link) }, 6000)
            }
        }

        /** An unsuccessful scan cannot leave the device discoverable indefinitely. */
        override fun onScanFailed(error: Int) = dispatch { emit("error", "unavailable") }
    }

    private val client = object : BluetoothGattCallback() {
        /** Only issue service discovery on the expected link. */
        override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, state: Int) {
            dispatch {
                if (gatt in readers && status == BluetoothGatt.GATT_SUCCESS &&
                    state == BluetoothProfile.STATE_CONNECTED) {
                    if (!gatt.discoverServices()) finish(gatt)
                } else finish(gatt)
            }
        }

        /** Read only the app characteristic. */
        override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
            dispatch {
                if (gatt !in readers) return@dispatch
                val item = gatt.getService(service)?.getCharacteristic(field)
                if (status != BluetoothGatt.GATT_SUCCESS || item == null || !gatt.readCharacteristic(item)) finish(gatt)
            }
        }

        /** Snapshot on older API levels before returning to the binder thread. */
        @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
        override fun onCharacteristicRead(gatt: BluetoothGatt, item: BluetoothGattCharacteristic, status: Int) {
            onCharacteristicRead(gatt, item, item.value?.clone() ?: byteArrayOf(), status)
        }

        /** Ignore stale or oversized responses. */
        override fun onCharacteristicRead(gatt: BluetoothGatt, item: BluetoothGattCharacteristic,
                                          bytes: ByteArray, status: Int) {
            dispatch {
                if (gatt in readers && status == BluetoothGatt.GATT_SUCCESS &&
                    item.uuid == field && bytes.size in 1..512) emit("found", bytes)
                finish(gatt)
            }
        }
    }

    /** Scan on central-only devices too. */
    fun start(): String? {
        val adapter = manager?.adapter ?: return "unsupported"
        if (!adapter.isEnabled) return "disabled"
        context.registerReceiver(power, IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED))
        scanner = adapter.bluetoothLeScanner ?: return "unsupported"
        scanner?.startScan(listOf(ScanFilter.Builder().setServiceUuid(ParcelUuid(service)).build()),
            ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_BALANCED).build(), scan)
        advertiser = adapter.bluetoothLeAdvertiser
        if (advertiser != null) {
            server = manager.openGattServer(context, peripheral)
            val record = BluetoothGattService(service, BluetoothGattService.SERVICE_TYPE_PRIMARY)
            record.addCharacteristic(BluetoothGattCharacteristic(field,
                BluetoothGattCharacteristic.PROPERTY_READ, BluetoothGattCharacteristic.PERMISSION_READ))
            server?.addService(record)
        }
        return null
    }

    /** Old timeouts must never close a fresh link. */
    private fun finish(gatt: BluetoothGatt) {
        if (readers.remove(gatt)) runCatching { gatt.close() }
    }

    /** Continue releasing all resources even when permission was just revoked. */
    fun stop() {
        active = false
        main.removeCallbacksAndMessages(null)
        runCatching { context.unregisterReceiver(power) }
        runCatching { scanner?.stopScan(scan) }
        runCatching { advertiser?.stopAdvertising(advertising) }
        runCatching { server?.close() }
        readers.toList().forEach { finish(it) }
        cooldown.clear()
    }
}
