package com.sidescreen.app

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.util.Log
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Pure Kotlin wire-format header parser for type-16 audio packets sent by MacHost (`AudioWireCodec`).
 * Layout: `[4B BE payloadLen][4B BE sampleRate][1B channels]` (after the 1B type=16 byte).
 */
data class AudioFrameHeader(
    val payloadLength: Int,
    val sampleRate: Int,
    val channels: Int,
) {
    companion object {
        const val MAX_AUDIO_FRAME_BYTES = 262_144 // 256 KB safety guard

        fun parse(headerBytes: ByteArray): AudioFrameHeader? {
            if (headerBytes.size < 9) return null
            val buf = ByteBuffer.wrap(headerBytes, 0, 9).order(ByteOrder.BIG_ENDIAN)
            val length = buf.int
            val sampleRate = buf.int
            val channels = buf.get().toInt() and 0xFF
            if (length <= 0 || length > MAX_AUDIO_FRAME_BYTES) return null
            if (sampleRate !in 8000..192000) return null
            if (channels !in 1..2) return null
            return AudioFrameHeader(length, sampleRate, channels)
        }
    }
}

/**
 * Low-latency PCM16LE AudioTrack player for Mac -> Android system audio streaming.
 * Non-blocking writes guarantee audio playback can never stall the video receive loop.
 */
class AudioPlayer {
    private val lock = Any()
    private var track: AudioTrack? = null
    private var configuredRate: Int = 0
    private var configuredChannels: Int = 0

    @Volatile
    var isEnabled: Boolean = true
        set(value) {
            field = value
            if (!value) {
                synchronized(lock) {
                    runCatching { track?.flush() }
                }
            }
        }

    fun writePcm(
        pcmData: ByteArray,
        length: Int,
        sampleRate: Int,
        channels: Int,
    ) {
        if (!isEnabled || length <= 0) return

        synchronized(lock) {
            ensureTrack(sampleRate, channels)
            val active = track ?: return
            try {
                active.write(pcmData, 0, length, AudioTrack.WRITE_NON_BLOCKING)
            } catch (e: Exception) {
                Log.w(TAG, "AudioTrack write error: ${e.message}")
            }
        }
    }

    private fun ensureTrack(
        sampleRate: Int,
        channels: Int,
    ) {
        val clampedRate = sampleRate.coerceIn(8000, 192000)
        val clampedChannels = channels.coerceIn(1, 2)
        if (track != null && configuredRate == clampedRate && configuredChannels == clampedChannels) {
            return
        }

        releaseLocked()

        val channelMask =
            if (clampedChannels == 1) {
                AudioFormat.CHANNEL_OUT_MONO
            } else {
                AudioFormat.CHANNEL_OUT_STEREO
            }

        val minBuf =
            AudioTrack.getMinBufferSize(
                clampedRate,
                channelMask,
                AudioFormat.ENCODING_PCM_16BIT,
            )
        if (minBuf <= 0) {
            Log.w(TAG, "Invalid AudioTrack buffer size ($minBuf) for ${clampedRate}Hz ${clampedChannels}ch")
            return
        }

        // Keep buffer tight (2x minBuf, at least ~40ms) for low latency without underruns.
        val frameBytes = clampedChannels * 2
        val targetMinBytes = (clampedRate / 25) * frameBytes
        val bufferSize = maxOf(minBuf * 2, targetMinBytes)

        try {
            val audioTrack =
                AudioTrack
                    .Builder()
                    .setAudioAttributes(
                        AudioAttributes
                            .Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
                            .build(),
                    ).setAudioFormat(
                        AudioFormat
                            .Builder()
                            .setSampleRate(clampedRate)
                            .setChannelMask(channelMask)
                            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                            .build(),
                    ).setBufferSizeInBytes(bufferSize)
                    .setTransferMode(AudioTrack.MODE_STREAM)
                    .setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
                    .build()

            audioTrack.play()
            track = audioTrack
            configuredRate = clampedRate
            configuredChannels = clampedChannels
            Log.i(TAG, "AudioPlayer started (${clampedRate}Hz, ${clampedChannels}ch, buf=${bufferSize}B)")
        } catch (e: Exception) {
            Log.e(TAG, "Failed to create AudioTrack: ${e.message}")
            releaseLocked()
        }
    }

    fun release() {
        synchronized(lock) {
            releaseLocked()
        }
    }

    private fun releaseLocked() {
        track?.let { active ->
            runCatching { active.pause() }
            runCatching { active.flush() }
            runCatching { active.release() }
        }
        track = null
        configuredRate = 0
        configuredChannels = 0
    }

    companion object {
        private const val TAG = "AudioPlayer"
    }
}
