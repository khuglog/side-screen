package com.sidescreen.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ConnectionHistoryStoreTest {
    @Test
    fun roundTripsHistoryEntriesSortedMostRecentFirst() {
        val older =
            ConnectionHistoryEntry(
                id = ConnectionHistoryStore.entryId(ConnectionMode.USB, "127.0.0.1", 54321),
                title = "Mac · Display 1",
                mode = ConnectionMode.USB,
                host = "127.0.0.1",
                port = 54321,
                displaySlot = 0,
                lastConnectedMs = 1_000L,
                connectCount = 2,
            )
        val newer =
            ConnectionHistoryEntry(
                id = ConnectionHistoryStore.entryId(ConnectionMode.WIRELESS, "192.168.1.20", 54321),
                title = "Hung's MacBook Pro",
                mode = ConnectionMode.WIRELESS,
                host = "192.168.1.20",
                port = 54321,
                displaySlot = -1,
                lastConnectedMs = 5_000L,
                connectCount = 4,
            )

        val json = ConnectionHistoryStore.encodeJson(listOf(older, newer))
        val decoded = ConnectionHistoryStore.decodeJson(json)

        assertEquals(2, decoded.size)
        assertEquals(newer, decoded[0])
        assertEquals(older, decoded[1])
    }

    @Test
    fun malformedJsonReturnsEmptyListSafely() {
        assertTrue(ConnectionHistoryStore.decodeJson("not valid json").isEmpty())
    }

    @Test
    fun formatsRelativeTimeCleanly() {
        val now = 1_000_000_000L
        assertEquals("Just now", ConnectionHistoryStore.formatRelativeTime(now - 10_000L, now))
        assertEquals("5m ago", ConnectionHistoryStore.formatRelativeTime(now - 5 * 60_000L, now))
        assertEquals("3h ago", ConnectionHistoryStore.formatRelativeTime(now - 3 * 3_600_000L, now))
        assertEquals("2d ago", ConnectionHistoryStore.formatRelativeTime(now - 2 * 86_400_000L, now))
    }
}
