package com.sidescreen.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder

class AudioWireProtocolTest {
    @Test
    fun parsesValidHeaderMatchingMacHostFormat() {
        val headerBytes =
            ByteBuffer
                .allocate(9)
                .order(ByteOrder.BIG_ENDIAN)
                .putInt(3840)
                .putInt(48000)
                .put(2.toByte())
                .array()

        val parsed = AudioFrameHeader.parse(headerBytes)
        assertNotNull(parsed)
        assertEquals(3840, parsed!!.payloadLength)
        assertEquals(48000, parsed.sampleRate)
        assertEquals(2, parsed.channels)
    }

    @Test
    fun rejectsMalformedLengthsRatesOrChannels() {
        val zeroLen =
            ByteBuffer.allocate(9).order(ByteOrder.BIG_ENDIAN).putInt(0).putInt(48000).put(2.toByte()).array()
        assertNull(AudioFrameHeader.parse(zeroLen))

        val hugeLen =
            ByteBuffer.allocate(9).order(ByteOrder.BIG_ENDIAN).putInt(10_000_000).putInt(48000).put(2.toByte()).array()
        assertNull(AudioFrameHeader.parse(hugeLen))

        val badChannels =
            ByteBuffer.allocate(9).order(ByteOrder.BIG_ENDIAN).putInt(1024).putInt(48000).put(6.toByte()).array()
        assertNull(AudioFrameHeader.parse(badChannels))

        val shortBuf = ByteArray(4)
        assertNull(AudioFrameHeader.parse(shortBuf))
    }
}
