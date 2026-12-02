package com.hejulian.android_server_widgets

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.os.Bundle
import java.util.UUID
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/** Private PendingIntent target; forwards only an existing native binding. */
class WidgetLaunchActivity : Activity() {
    private val owner = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val widgetId = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        owner.launch {
            try {
                val connectionId = MonitorSnapshotStorage.instances(this@WidgetLaunchActivity).connectionFor(widgetId)
                // A plate is only a navigation hint for a server this App still has.
                // With nothing behind it, choosing a server is the honest destination;
                // opening the client home would show a screen unrelated to the tap.
                val directory = MonitorSnapshotStorage.repository(this@WidgetLaunchActivity).servers()
                val target = if (connectionId != null && directory.any { it.connectionId == connectionId }) {
                    packageManager.getLaunchIntentForPackage(packageName)?.apply {
                        addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                        action = WidgetNavigationInbox.ACTION_OPEN_MONITOR
                        putExtra(WidgetNavigationInbox.EXTRA_CONNECTION_ID, connectionId)
                        putExtra(WidgetNavigationInbox.EXTRA_REQUEST_ID, UUID.randomUUID().toString())
                    }
                } else {
                    Intent(this@WidgetLaunchActivity, WidgetConfigurationActivity::class.java)
                        .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
                        .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP)
                }
                target?.let { startActivity(it) }
            } catch (_: Exception) {
                // A failed local read or missing launcher target cannot start
                // a connection or expose unvalidated Intent arguments.
            } finally { finish() }
        }
    }

    override fun onDestroy() { owner.cancel(); super.onDestroy() }
}
