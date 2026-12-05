package com.hejulian.android_server_widgets

import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

enum class WidgetStatus { notConfigured, notStarted, waiting, active, stopped, failed, stale, removed }

/** Semantic color band. Rendering chooses the palette; this decides the meaning. */
enum class WidgetTone { neutral, ok, elevated, critical }

data class WidgetDisplayState(
    val displayName: String, val cpu: String, val memory: String, val network: String, val disk: String,
    val cpuProgress: Float?, val memoryProgress: Float?, val status: WidgetStatus,
    val sampledAt: String, val compactSampledAt: String,
    val cpuTone: WidgetTone, val memoryTone: WidgetTone, val statusTone: WidgetTone,
)

/** Pure presentation mapping. It observes cached facts and absolute time only. */
object WidgetStateMapper {
    // Same 70/95 alert ladder as MonitoringAlertEvaluator, so a Widget value that
    // reads amber or red is the reading the App would already have alerted on.
    internal const val elevatedPercent = 70.0
    internal const val criticalPercent = 95.0

    fun map(
        connectionId: String?, server: WidgetServer?, snapshot: MonitorSnapshot?, now: Long,
        locale: Locale = Locale.getDefault(), zone: TimeZone = TimeZone.getDefault(),
    ): WidgetDisplayState {
        val sample = snapshot?.takeIf { it.connectionId == connectionId && server != null }?.normalized(now)
        val status = when {
            connectionId == null -> WidgetStatus.notConfigured
            server == null -> WidgetStatus.removed
            sample == null -> WidgetStatus.notStarted
            else -> WidgetStatus.valueOf(sample.statusAt(now).name)
        }
        fun percent(value: Double?) = value?.let { String.format(locale, "%.0f%%", it) } ?: "—"
        fun time(pattern: String) = sample?.sampledAt?.let {
            SimpleDateFormat(pattern, locale).apply { timeZone = zone }.format(Date(it))
        } ?: "—"
        return WidgetDisplayState(
            server?.let { safeDisplayName(it.displayName) } ?: "SSH Mobile",
            percent(sample?.cpuPercent), percent(sample?.memoryPercent),
            rate(sample?.networkBytesPerSecond, locale), rate(sample?.diskBytesPerSecond, locale),
            sample?.cpuPercent?.let { (it / 100).toFloat() },
            sample?.memoryPercent?.let { (it / 100).toFloat() }, status,
            time("yyyy-MM-dd HH:mm"), time("MM-dd HH:mm"),
            percentTone(sample?.cpuPercent), percentTone(sample?.memoryPercent), statusTone(status),
        )
    }

    /** An unknown reading is neutral; only a real percentage can ask for attention. */
    internal fun percentTone(value: Double?): WidgetTone = when {
        value == null -> WidgetTone.neutral
        value >= criticalPercent -> WidgetTone.critical
        value >= elevatedPercent -> WidgetTone.elevated
        else -> WidgetTone.ok
    }

    /** Live is calm, waiting warns, an expired or dead source is critical, quiet is neutral. */
    internal fun statusTone(status: WidgetStatus): WidgetTone = when (status) {
        WidgetStatus.active -> WidgetTone.ok
        WidgetStatus.waiting -> WidgetTone.elevated
        WidgetStatus.failed, WidgetStatus.stale, WidgetStatus.removed -> WidgetTone.critical
        WidgetStatus.notConfigured, WidgetStatus.notStarted, WidgetStatus.stopped -> WidgetTone.neutral
    }

    private fun rate(value: Double?, locale: Locale): String {
        if (value == null) return "—"
        if (value >= 1125899906842624.0) return "≥1 PiB/s"
        val units = listOf("B/s", "KiB/s", "MiB/s", "GiB/s", "TiB/s")
        var scaled = value
        var index = 0
        while (scaled >= 1024 && index < units.lastIndex) { scaled /= 1024; index++ }
        return String.format(locale, if (index == 0) "%.0f %s" else "%.1f %s", scaled, units[index])
    }
}
