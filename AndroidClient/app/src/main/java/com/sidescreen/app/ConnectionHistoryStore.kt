package com.sidescreen.app

import android.content.Context
import android.content.SharedPreferences

data class ConnectionHistoryEntry(
    val id: String,
    val title: String,
    val mode: ConnectionMode,
    val host: String,
    val port: Int,
    val displaySlot: Int,
    val lastConnectedMs: Long,
    val connectCount: Int = 1,
)

/**
 * Local persistent connection history (USB-C & Wi-Fi) displayed in the top Overview panel.
 * Pure Kotlin serialization helpers are exposed internally for JVM unit tests without
 * relying on Android framework stubs.
 */
class ConnectionHistoryStore(
    context: Context,
) {
    private val prefs: SharedPreferences = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun loadAll(): List<ConnectionHistoryEntry> {
        val raw = prefs.getString(KEY_HISTORY, null) ?: return emptyList()
        return decodeEntries(raw)
    }

    fun record(
        title: String,
        mode: ConnectionMode,
        host: String,
        port: Int,
        displaySlot: Int = -1,
        timestampMs: Long = System.currentTimeMillis(),
    ): List<ConnectionHistoryEntry> {
        val id = entryId(mode, host, port)
        val current = loadAll().toMutableList()
        val existing = current.firstOrNull { it.id == id }
        current.removeAll { it.id == id }
        val cleanTitle =
            title.trim().ifEmpty {
                if (mode == ConnectionMode.USB) {
                    if (displaySlot in 0..2) "Mac · Display ${displaySlot + 1}" else "Mac (USB-C)"
                } else {
                    host
                }
            }
        val entry =
            ConnectionHistoryEntry(
                id = id,
                title = cleanTitle,
                mode = mode,
                host = host,
                port = port,
                displaySlot = displaySlot,
                lastConnectedMs = timestampMs,
                connectCount = (existing?.connectCount ?: 0) + 1,
            )
        current.add(0, entry)
        val trimmed = current.sortedByDescending { it.lastConnectedMs }.take(MAX_ENTRIES)
        saveAll(trimmed)
        return trimmed
    }

    fun remove(id: String): List<ConnectionHistoryEntry> {
        val updated = loadAll().filterNot { it.id == id }
        saveAll(updated)
        return updated
    }

    fun clearAll() {
        prefs.edit().remove(KEY_HISTORY).apply()
    }

    private fun saveAll(entries: List<ConnectionHistoryEntry>) {
        prefs.edit().putString(KEY_HISTORY, encodeEntries(entries)).apply()
    }

    companion object {
        private const val PREFS_NAME = "connection_history_prefs"
        private const val KEY_HISTORY = "entries_v2"
        private const val FIELD_SEP = '\t'
        private const val LINE_SEP = '\n'
        const val MAX_ENTRIES = 20

        fun entryId(
            mode: ConnectionMode,
            host: String,
            port: Int,
        ): String = "${mode.name}:${host.trim().lowercase()}:$port"

        private fun escapeField(value: String): String =
            buildString(value.length) {
                for (ch in value) {
                    when (ch) {
                        '\\' -> append("\\\\")
                        '\t' -> append("\\t")
                        '\n' -> append("\\n")
                        '\r' -> append("\\r")
                        else -> append(ch)
                    }
                }
            }

        private fun unescapeField(value: String): String =
            buildString(value.length) {
                var i = 0
                while (i < value.length) {
                    val ch = value[i]
                    if (ch == '\\' && i + 1 < value.length) {
                        when (value[i + 1]) {
                            '\\' -> append('\\')
                            't' -> append('\t')
                            'n' -> append('\n')
                            'r' -> append('\r')
                            else -> append(value[i + 1])
                        }
                        i += 2
                    } else {
                        append(ch)
                        i += 1
                    }
                }
            }

        internal fun encodeEntries(entries: List<ConnectionHistoryEntry>): String =
            entries.joinToString(LINE_SEP.toString()) { e ->
                listOf(
                    escapeField(e.id),
                    escapeField(e.title),
                    e.mode.name,
                    escapeField(e.host),
                    e.port.toString(),
                    e.displaySlot.toString(),
                    e.lastConnectedMs.toString(),
                    e.connectCount.coerceAtLeast(1).toString(),
                ).joinToString(FIELD_SEP.toString())
            }

        internal fun decodeEntries(raw: String): List<ConnectionHistoryEntry> {
            if (raw.isBlank()) return emptyList()
            val result = mutableListOf<ConnectionHistoryEntry>()
            for (line in raw.split(LINE_SEP)) {
                if (line.isBlank()) continue
                val parts = line.split(FIELD_SEP)
                if (parts.size < 8) continue
                val id = unescapeField(parts[0])
                val title = unescapeField(parts[1])
                val mode = ConnectionMode.fromName(parts[2])
                val host = unescapeField(parts[3])
                val port = parts[4].toIntOrNull() ?: continue
                val displaySlot = parts[5].toIntOrNull() ?: -1
                val lastMs = parts[6].toLongOrNull() ?: continue
                val count = (parts[7].toIntOrNull() ?: 1).coerceAtLeast(1)
                if (id.isEmpty() || host.isEmpty()) continue
                result.add(
                    ConnectionHistoryEntry(
                        id = id,
                        title = title.ifEmpty { host },
                        mode = mode,
                        host = host,
                        port = port,
                        displaySlot = displaySlot,
                        lastConnectedMs = lastMs,
                        connectCount = count,
                    ),
                )
            }
            return result.sortedByDescending { it.lastConnectedMs }
        }

        // Aliases kept for existing tests / readability
        internal fun encodeJson(entries: List<ConnectionHistoryEntry>): String = encodeEntries(entries)

        internal fun decodeJson(raw: String): List<ConnectionHistoryEntry> = decodeEntries(raw)

        fun formatRelativeTime(
            timestampMs: Long,
            nowMs: Long = System.currentTimeMillis(),
        ): String {
            val deltaSec = ((nowMs - timestampMs) / 1000L).coerceAtLeast(0L)
            return when {
                deltaSec < 45L -> "Just now"
                deltaSec < 3600L -> "${deltaSec / 60L}m ago"
                deltaSec < 86400L -> "${deltaSec / 3600L}h ago"
                else -> "${deltaSec / 86400L}d ago"
            }
        }
    }
}
