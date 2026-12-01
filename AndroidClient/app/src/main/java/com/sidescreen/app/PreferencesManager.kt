package com.sidescreen.app

import android.content.Context
import android.content.SharedPreferences

class PreferencesManager(
    context: Context,
) {
    private val prefs: SharedPreferences = context.getSharedPreferences("app_prefs", Context.MODE_PRIVATE)

    var showStatsOverlay: Boolean
        get() = prefs.getBoolean("show_stats", true)
        set(value) = prefs.edit().putBoolean("show_stats", value).apply()

    var overlayOpacity: Float
        get() = prefs.getFloat("overlay_opacity", 0.8f)
        set(value) = prefs.edit().putFloat("overlay_opacity", value).apply()

    var overlayX: Float
        get() = prefs.getFloat("overlay_x", -1f)
        set(value) = prefs.edit().putFloat("overlay_x", value).apply()

    var overlayY: Float
        get() = prefs.getFloat("overlay_y", -1f)
        set(value) = prefs.edit().putFloat("overlay_y", value).apply()

    var settingsButtonX: Float
        get() = prefs.getFloat("settings_x", -1f)
        set(value) = prefs.edit().putFloat("settings_x", value).apply()

    var settingsButtonY: Float
        get() = prefs.getFloat("settings_y", -1f)
        set(value) = prefs.edit().putFloat("settings_y", value).apply()

    // Corner position: 0=bottom-right, 1=bottom-left, 2=top-right, 3=top-left
    var settingsButtonCorner: Int
        get() = prefs.getInt("settings_corner", 0)
        set(value) = prefs.edit().putInt("settings_corner", value).apply()

    var hideSettingsButton: Boolean
        get() = prefs.getBoolean("hide_settings_button", false)
        set(value) = prefs.edit().putBoolean("hide_settings_button", value).apply()

    /**
     * Master clean-screen toggle: when true, BOTH the floating performance HUD and the floating
     * settings button are hidden so the streamed Mac display is completely unobstructed.
     */
    var cleanScreenMode: Boolean
        get() = !showStatsOverlay && hideSettingsButton
        set(value) {
            if (value) {
                showStatsOverlay = false
                hideSettingsButton = true
            } else {
                showStatsOverlay = true
                hideSettingsButton = false
            }
        }

    var connectionMode: ConnectionMode
        get() = ConnectionMode.fromName(prefs.getString("connection_mode", null))
        set(value) = prefs.edit().putString("connection_mode", value.name).apply()

    /** Whether to play incoming Mac system audio on this tablet's speakers. */
    var audioPlaybackEnabled: Boolean
        get() = prefs.getBoolean("audio_playback_enabled", true)
        set(value) = prefs.edit().putBoolean("audio_playback_enabled", value).apply()

    /** Selected Mac display slot for USB mode (0 = Display 1 / 54321, 1 = Display 2 / 54322, 2 = Display 3 / 54323). */
    var selectedDisplaySlot: Int
        get() = prefs.getInt("selected_display_slot", 0).coerceIn(0, 2)
        set(value) = prefs.edit().putInt("selected_display_slot", value.coerceIn(0, 2)).apply()

    /**
     * Stable identity sent to the Mac (wire type 18) so the host can bring back this tablet's
     * settings every time. Random, generated once; survives reconnects and
     * reboots, resets only with a reinstall or clearing app data.
     */
    val deviceId: String
        get() {
            prefs.getString("device_id", null)?.let { return it }
            val fresh = java.util.UUID.randomUUID().toString()
            prefs.edit().putString("device_id", fresh).apply()
            return fresh
        }
}
