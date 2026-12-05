package com.hejulian.android_server_widgets

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.ComponentCallbacks
import android.content.res.Configuration
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.ImageProvider
import androidx.glance.LocalContext
import androidx.glance.LocalSize
import androidx.glance.action.clickable
import androidx.glance.appwidget.AppWidgetId
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.LinearProgressIndicator
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.appWidgetBackground
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map

/** A cached-data reader. It never constructs Flutter, SSH or an App runtime. */
class ServerMonitorWidget : GlanceAppWidget() {
    // These are fitting bounds, not assumptions about a vendor's launcher grid.
    // Both forms have taller variants so larger cells can honor larger text.
    override val sizeMode = SizeMode.Responsive(setOf(
        DpSize(130.dp, 130.dp), DpSize(150.dp, 150.dp), DpSize(180.dp, 180.dp),
        DpSize(240.dp, 130.dp), DpSize(240.dp, 150.dp), DpSize(240.dp, 180.dp),
        DpSize(280.dp, 130.dp), DpSize(280.dp, 150.dp), DpSize(280.dp, 180.dp),
    ))

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val widgetId = (id as? AppWidgetId)?.appWidgetId ?: AppWidgetManager.INVALID_APPWIDGET_ID
        val repository = MonitorSnapshotStorage.repository(context)
        val instances = MonitorSnapshotStorage.instances(context)
        val states = combine(repository.observeState(), instances.observeMappings()) { cache, bindings ->
            val connectionId = bindings[widgetId]
            val server = cache.servers.firstOrNull { it.connectionId == connectionId }
            val sample = connectionId?.let { cache.snapshots[it] }
            WidgetObservation(connectionId, server, sample)
        }.distinctUntilChanged().limitWidgetRefresh(widgetId).map { observation ->
            WidgetStateMapper.map(observation.connectionId, observation.server, observation.snapshot, System.currentTimeMillis())
        }.distinctUntilChanged()
        val initial = states.first()
        // An update wakes an inactive Glance worker, but does not restart a live
        // composition. Observe this instance's derived state until Glance ends
        // the composition; unrelated server writes cannot recompose this UI.
        provideContent { ConfigurationAwareContent(states.collectAsState(initial).value, widgetId) }
    }

    override suspend fun onDelete(context: Context, glanceId: GlanceId) {
        val widgetId = (glanceId as? AppWidgetId)?.appWidgetId ?: return
        MonitorSnapshotStorage.instances(context).removeWidgets(setOf(widgetId))
    }
}

@Composable
private fun ConfigurationAwareContent(state: WidgetDisplayState, widgetId: Int) {
    val application = LocalContext.current.applicationContext
    val configuration = remember(application) {
        mutableStateOf(Configuration(application.resources.configuration))
    }
    DisposableEffect(application) {
        val callback = object : ComponentCallbacks {
            override fun onConfigurationChanged(next: Configuration) {
                configuration.value = Configuration(next)
            }
            override fun onLowMemory() = Unit
        }
        application.registerComponentCallbacks(callback)
        // Close the read/register race without a timer or a process-global
        // observer. Glance releases this callback with its composition.
        configuration.value = Configuration(application.resources.configuration)
        onDispose { application.unregisterComponentCallbacks(callback) }
    }
    val context = remember(configuration.value) {
        application.createConfigurationContext(configuration.value)
    }
    // Responsive Glance keeps all size variants alive. Configuration is mutable
    // outside Compose, so a font/night change must invalidate their text styles.
    CompositionLocalProvider(LocalContext provides context) { WidgetContent(state, widgetId) }
}

@Composable
private fun WidgetContent(state: WidgetDisplayState, widgetId: Int) {
    val context = LocalContext.current
    val wide = LocalSize.current.width >= 240.dp
    val fontScale = context.resources.configuration.fontScale.coerceAtLeast(1f)
    // Rails are this panel's signature, but a cell that cannot carry them at the
    // current text scale keeps its readings, the lamp and the sample time instead.
    val rails = LocalSize.current.height.value / fontScale >= 90f
    val target = Intent(context, WidgetLaunchActivity::class.java)
        .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
    val status = context.getString(statusResource(state.status))
    val signal = toneColor(state.statusTone)
    Column(
        GlanceModifier.fillMaxSize().appWidgetBackground().background(ImageProvider(R.drawable.server_widget_surface))
            .clickable(actionStartActivity(target)).padding(
                // The plate is drawn to the corner radius, so ink starts clear of the curve.
                horizontal = if (wide) 18.dp else 16.dp,
                vertical = if (wide) 12.dp else 9.dp,
            ),
    ) {
        Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(
                state.displayName, GlanceModifier.defaultWeight(),
                style(12f, R.color.server_widget_text, true), maxLines = 1,
            )
            Spacer(GlanceModifier.width(6.dp))
            // The lamp is the at-a-glance state; the word beside it, or under the
            // readings in a 2×2, states the same fact in words.
            Text(context.getString(R.string.server_widget_signal), style = style(if (wide) 10f else 8.5f, signal), maxLines = 1)
            if (wide) {
                Spacer(GlanceModifier.width(5.dp))
                Text(status, style = style(10f, signal), maxLines = 1)
            }
        }
        Spacer(GlanceModifier.height(if (wide) 2.dp else 4.dp))
        Rail(
            R.string.server_widget_cpu, state.cpu, state.cpuProgress, state.cpuTone,
            if (wide) 11f else 8.5f, if (wide) 16f else 14f, rails,
        )
        Rail(
            if (wide) R.string.server_widget_memory else R.string.server_widget_memory_short,
            state.memory, state.memoryProgress, state.memoryTone,
            if (wide) 11f else 8.5f, if (wide) 16f else 14f, rails,
        )
        // A 2×2 cell splits its leftover height into two equal bands so the panel
        // breathes above and below the readings instead of pooling under them.
        if (!wide) Spacer(GlanceModifier.defaultWeight())
        Row(GlanceModifier.fillMaxWidth().padding(top = if (wide) 3.dp else 0.dp)) {
            Rate(
                if (wide) R.string.server_widget_network else R.string.server_widget_network_short,
                state.network, if (wide) 10f else 8f, if (wide) 13f else 9.5f, GlanceModifier.defaultWeight(), !wide,
            )
            Spacer(GlanceModifier.width(if (wide) 16.dp else 8.dp))
            Rate(
                if (wide) R.string.server_widget_disk else R.string.server_widget_disk_short,
                state.disk, if (wide) 10f else 8f, if (wide) 13f else 9.5f, GlanceModifier.defaultWeight(), !wide,
            )
        }
        Spacer(GlanceModifier.defaultWeight())
        if (!wide) Text(status, style = style(8f, signal), maxLines = 1)
        Row(GlanceModifier.fillMaxWidth()) {
            if (wide) Spacer(GlanceModifier.defaultWeight())
            Text(
                context.getString(R.string.server_widget_sampled, if (wide) state.sampledAt else state.compactSampledAt),
                style = style(if (wide) 9f else 8f, R.color.server_widget_muted), maxLines = 1,
            )
        }
    }
}

/** Label, reading and the rail that gives the reading a length. Tone carries the App's alert band.
 *  Glance truncates any container above ten children, so this stays one Column of three. */
@Composable
private fun Rail(
    label: Int, value: String, progress: Float?, tone: WidgetTone, labelSize: Float, valueSize: Float, rails: Boolean,
) {
    Column(GlanceModifier.fillMaxWidth().padding(bottom = if (rails) 3.dp else 0.dp)) {
        Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(
                LocalContext.current.getString(label), GlanceModifier.defaultWeight(),
                style(labelSize, R.color.server_widget_muted), maxLines = 1,
            )
            Spacer(GlanceModifier.width(6.dp))
            Text(value, style = style(valueSize, toneColor(tone), true), maxLines = 1)
        }
        if (rails) {
            Spacer(GlanceModifier.height(2.dp))
            LinearProgressIndicator(
                progress = progress ?: 0f, modifier = GlanceModifier.fillMaxWidth().height(2.5.dp),
                color = ColorProvider(if (progress == null) R.color.server_widget_track else toneColor(tone)),
                backgroundColor = ColorProvider(R.color.server_widget_track),
            )
        }
    }
}

/** A rate keeps the panel's label-left / value-right rhythm when the cell is wide
 *  and stacks when a 2×2 column is too narrow for one line of both. */
@Composable
private fun Rate(
    label: Int, value: String, labelSize: Float, valueSize: Float, modifier: GlanceModifier, stacked: Boolean,
) {
    val name = LocalContext.current.getString(label)
    if (stacked) {
        Column(modifier) {
            Text(name, style = style(labelSize, R.color.server_widget_muted), maxLines = 1)
            Text(value, style = style(rateTextSize(value, valueSize), R.color.server_widget_text, true), maxLines = 1)
        }
    } else {
        Row(modifier, verticalAlignment = Alignment.CenterVertically) {
            Text(name, GlanceModifier.defaultWeight(), style = style(labelSize, R.color.server_widget_muted), maxLines = 1)
            Spacer(GlanceModifier.width(6.dp))
            Text(value, style = style(rateTextSize(value, valueSize), R.color.server_widget_text, true), maxLines = 1)
        }
    }
}

private fun rateTextSize(value: String, base: Float) = base * (9f / value.length.coerceAtLeast(1)).coerceAtMost(1f)

@Composable
private fun style(size: Float, color: Int, bold: Boolean = false): TextStyle {
    // Preserve the user's scale within this form's actual line/column budget.
    // Larger responsive bounds increase that budget; no app-wide font override.
    val dimensions = LocalSize.current
    val wide = dimensions.width >= 240.dp
    val fontScale = LocalContext.current.resources.configuration.fontScale.coerceAtLeast(1f)
    // A line costs ~1.5× its authored size and Glance hands the content a box inset
    // by the launcher's own plate padding, so the chrome figure carries that inset
    // (16dp each side) plus the rails' bars and gaps, and the divisor is the summed
    // line cost of each form. A shorter cell shrinks only text: never a reading,
    // never the sample time.
    val heightBudget = (dimensions.height.value - 51f) / if (wide) 100f else 120f
    val widthBudget = if (wide) (dimensions.width.value - 40f) / 150f else (dimensions.width.value - 24f) / 86f
    // The floor keeps a one-cell strip legible without letting it push the footer
    // off the plate; the ceiling stops a wall-mounted cell from swelling to sp.
    val fit = (minOf(heightBudget, widthBudget).coerceIn(0.55f, 2f) / fontScale).coerceAtMost(1f)
    // RemoteViews text carries no tracking, so hierarchy comes from size and weight.
    return TextStyle(color = ColorProvider(color), fontSize = (size * fit).sp,
        fontWeight = if (bold) FontWeight.Bold else FontWeight.Normal)
}

private fun statusResource(status: WidgetStatus): Int = when (status) {
    WidgetStatus.notConfigured -> R.string.server_widget_status_not_configured
    WidgetStatus.notStarted -> R.string.server_widget_status_not_started
    WidgetStatus.waiting -> R.string.server_widget_status_waiting
    WidgetStatus.active -> R.string.server_widget_status_active
    WidgetStatus.stopped -> R.string.server_widget_status_stopped
    WidgetStatus.failed -> R.string.server_widget_status_failed
    WidgetStatus.stale -> R.string.server_widget_status_stale
    WidgetStatus.removed -> R.string.server_widget_status_removed
}

private fun toneColor(tone: WidgetTone): Int = when (tone) {
    WidgetTone.ok -> R.color.server_widget_ok
    WidgetTone.elevated -> R.color.server_widget_elevated
    WidgetTone.critical -> R.color.server_widget_critical
    WidgetTone.neutral -> R.color.server_widget_muted
}
