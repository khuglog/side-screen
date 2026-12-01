package com.sidescreen.app

import android.annotation.SuppressLint
import android.app.Dialog
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ActivityInfo
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.SurfaceTexture
import android.graphics.drawable.ColorDrawable
import android.hardware.usb.UsbManager
import android.media.MediaFormat
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.view.MotionEvent
import android.view.Surface
import android.view.SurfaceHolder
import android.view.TextureView
import android.view.View
import android.view.Window
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.WindowManager
import android.widget.ImageButton
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import androidx.constraintlayout.widget.ConstraintSet
import androidx.core.content.ContextCompat
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.lifecycle.lifecycleScope
import com.google.android.material.button.MaterialButton
import com.google.android.material.dialog.MaterialAlertDialogBuilder
import com.google.android.material.slider.Slider
import com.google.android.material.switchmaterial.SwitchMaterial
import com.sidescreen.app.databinding.ActivityMainBinding
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import java.net.InetSocketAddress
import java.net.Socket

private fun mainDiag(msg: String) = DiagLog.log("MA", msg)

private const val AUTHOR_GITHUB_URL = "https://github.com/khuglog/side-screen"
private const val AUTHOR_EMAIL = "hungnq719@gmail.com"
private const val AUTHOR_PHONE = "0793334555"

class MainActivity : AppCompatActivity() {
    private enum class MainMenu { USB, WIFI, CONTROLS, AUTHOR }

    private lateinit var wirelessController: WirelessTabController
    private lateinit var appUpdater: AppUpdater
    private lateinit var reviewPrompter: ReviewPrompter
    private val pairedHostStorage by lazy { PairedHostStorage(this) }
    private val historyStore by lazy { ConnectionHistoryStore(this) }
    private val cameraPerm by lazy { CameraPermissionManager(this) }
    private lateinit var binding: ActivityMainBinding
    private lateinit var prefs: PreferencesManager
    private var videoDecoder: VideoDecoder? = null
    private var streamClient: StreamClient? = null
    private val audioPlayer = AudioPlayer()
    private var audioStreamActive = false
    private var activeMenu: MainMenu = MainMenu.USB
    private var syncingOverlaySwitches = false

    /** Tracks the endpoint currently connecting/connected so history records accurately on connect. */
    private var activeConnectTitle: String = "Mac · Display 1"
    private var activeConnectMode: ConnectionMode = ConnectionMode.USB
    private var activeConnectHost: String = "127.0.0.1"
    private var activeConnectPort: Int = 54321
    private var activeConnectSlot: Int = 0

    private var pairingJob: Job? = null
    private var currentSurfaceHolder: SurfaceHolder? = null
    private var currentTextureSurface: Surface? = null
    private var decoderUsingTextureView = false

    private var desktopWidth = 0
    private var desktopHeight = 0
    private var displayWidth = 0
    private var displayHeight = 0
    private var displayRotation = 0
    private var displayFlipHorizontal = false
    private var displayFlipVertical = false
    private var wakeLock: PowerManager.WakeLock? = null
    private var pingJob: Job? = null

    private var isDraggingOverlay = false
    private var overlayDx = 0f
    private var overlayDy = 0f

    private val inputPredictor = InputPredictor()
    private val checklistHandler = Handler(Looper.getMainLooper())
    private var checklistRunnable: Runnable? = null
    private var isConnected = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        DiagLog.init(applicationContext)
        prefs = PreferencesManager(this)
        audioPlayer.isEnabled = prefs.audioPlaybackEnabled

        requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_FULL_SENSOR
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes.layoutInDisplayCutoutMode =
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
        }

        binding = ActivityMainBinding.inflate(layoutInflater)
        setContentView(binding.root)

        applyDashboardSystemBarInsets()
        disableFullscreenMode()

        appUpdater = AppUpdater(this)
        reviewPrompter = ReviewPrompter(this) { !isConnected }

        enablePerformanceMode()
        setupSurface()
        setupUI()
        setupDisplaySlotSelector()
        setupGuidedChecklistHelp()
        setupControlsMenu()
        setupAuthorMenu()
        setupVisualMenuNavigation()
        setupDraggableOverlay()
        setupSettingsButton()
        restoreOverlayPosition()
        restoreSettingsButtonPosition()
        setupWirelessController()
        seedHistoryFromPairedMacIfEmpty()
        refreshOverviewDashboard()

        // Restore last connection mode tab cleanly
        val initialMenu = if (prefs.connectionMode == ConnectionMode.WIRELESS) MainMenu.WIFI else MainMenu.USB
        selectMenu(initialMenu)
    }

    private fun applyDashboardSystemBarInsets() {
        ViewCompat.setOnApplyWindowInsetsListener(binding.settingsPanel) { view, windowInsets ->
            val insets =
                windowInsets.getInsets(
                    WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout(),
                )
            view.setPadding(insets.left, insets.top, insets.right, insets.bottom)
            windowInsets
        }
    }

    // ==================== Top Overview & Connection History ====================

    private fun seedHistoryFromPairedMacIfEmpty() {
        if (historyStore.loadAll().isNotEmpty()) return
        val paired = pairedHostStorage.load() ?: return
        historyStore.record(
            title = paired.macName,
            mode = ConnectionMode.WIRELESS,
            host = paired.host,
            port = paired.port,
            displaySlot = -1,
        )
    }

    private fun refreshOverviewDashboard() {
        val entries = historyStore.loadAll()
        val paired = pairedHostStorage.load()

        binding.summaryWifiValue.text = paired?.macName ?: "Not paired"
        binding.summaryOverlayValue.text =
            when {
                prefs.cleanScreenMode -> "Clean"
                !prefs.showStatsOverlay -> "Button Only"
                prefs.hideSettingsButton -> "HUD Only"
                else -> "HUD On"
            }

        binding.historyCountText.text =
            when (entries.size) {
                0 -> "All recent USB-C & Wi-Fi sessions"
                1 -> "1 saved connection"
                else -> "${entries.size} saved connections"
            }

        binding.clearHistoryButton.visibility = if (entries.isEmpty()) View.GONE else View.VISIBLE
        binding.historyEmptyText.visibility = if (entries.isEmpty()) View.VISIBLE else View.GONE

        binding.historyListContainer.removeAllViews()
        for (entry in entries) {
            val row = layoutInflater.inflate(R.layout.item_connection_history, binding.historyListContainer, false)
            val icon = row.findViewById<ImageView>(R.id.historyModeIcon)
            val title = row.findViewById<TextView>(R.id.historyTitle)
            val subtitle = row.findViewById<TextView>(R.id.historySubtitle)
            val connectBtn = row.findViewById<MaterialButton>(R.id.historyConnectButton)
            val removeBtn = row.findViewById<ImageButton>(R.id.historyRemoveButton)

            icon.setImageResource(if (entry.mode == ConnectionMode.WIRELESS) R.drawable.ic_wifi else R.drawable.ic_usb)
            title.text = entry.title
            val modeLabel = if (entry.mode == ConnectionMode.WIRELESS) "Wi-Fi" else "USB-C"
            val ago = ConnectionHistoryStore.formatRelativeTime(entry.lastConnectedMs)
            subtitle.text = "${entry.host}:${entry.port} · $modeLabel · $ago"

            connectBtn.setOnClickListener { reconnectFromHistory(entry) }
            removeBtn.setOnClickListener {
                historyStore.remove(entry.id)
                refreshOverviewDashboard()
            }
            binding.historyListContainer.addView(row)
        }
    }

    private fun reconnectFromHistory(entry: ConnectionHistoryEntry) {
        if (entry.mode == ConnectionMode.USB) {
            prefs.connectionMode = ConnectionMode.USB
            selectMenu(MainMenu.USB)
            if (entry.displaySlot in 0..2) {
                prefs.selectedDisplaySlot = entry.displaySlot
                val slotBtnId =
                    when (entry.displaySlot) {
                        1 -> R.id.slotDisplay2
                        2 -> R.id.slotDisplay3
                        else -> R.id.slotDisplay1
                    }
                binding.displaySlotGroup.check(slotBtnId)
                applyDisplaySlot(entry.displaySlot)
            }
            binding.hostInput.setText(entry.host)
            binding.portInput.setText(entry.port.toString())
            updateStatus("Connecting to ${entry.title}…")
            connect(entry.host, entry.port, entry.title, entry.displaySlot)
        } else {
            prefs.connectionMode = ConnectionMode.WIRELESS
            selectMenu(MainMenu.WIFI)
            val saved = pairedHostStorage.load()
            if (saved != null && saved.host == entry.host && saved.port == entry.port) {
                val deviceName = WirelessTabController.defaultDeviceName(this)
                connectWireless(saved.host, saved.port, saved.token, deviceName, saved.macName)
            } else {
                Toast
                    .makeText(
                        this,
                        "Pair ${entry.title} again via QR or 8-digit code in the Wi-Fi menu.",
                        Toast.LENGTH_SHORT,
                    ).show()
            }
        }
    }

    // ==================== Visual Menu Navigation ====================

    private fun setupVisualMenuNavigation() {
        binding.menuUsb.setOnClickListener {
            prefs.connectionMode = ConnectionMode.USB
            selectMenu(MainMenu.USB)
        }
        binding.menuWifi.setOnClickListener {
            prefs.connectionMode = ConnectionMode.WIRELESS
            selectMenu(MainMenu.WIFI)
        }
        binding.menuControls.setOnClickListener { selectMenu(MainMenu.CONTROLS) }
        binding.menuAuthor.setOnClickListener { selectMenu(MainMenu.AUTHOR) }

        binding.summaryUsbChip.setOnClickListener {
            prefs.connectionMode = ConnectionMode.USB
            selectMenu(MainMenu.USB)
        }
        binding.summaryWifiChip.setOnClickListener {
            prefs.connectionMode = ConnectionMode.WIRELESS
            selectMenu(MainMenu.WIFI)
        }
        binding.summaryOverlayChip.setOnClickListener { selectMenu(MainMenu.CONTROLS) }

        binding.clearHistoryButton.setOnClickListener {
            MaterialAlertDialogBuilder(this)
                .setTitle("Clear Connection History?")
                .setMessage("Remove all saved connection history items from the overview?")
                .setNegativeButton("Cancel", null)
                .setPositiveButton("Clear") { _, _ ->
                    historyStore.clearAll()
                    refreshOverviewDashboard()
                }.show()
        }
    }

    private fun selectMenu(menu: MainMenu) {
        activeMenu = menu

        binding.usbModeContent.visibility = if (menu == MainMenu.USB) View.VISIBLE else View.GONE
        binding.wirelessModeContent.visibility = if (menu == MainMenu.WIFI) View.VISIBLE else View.GONE
        binding.controlsMenuContent.visibility = if (menu == MainMenu.CONTROLS) View.VISIBLE else View.GONE
        binding.authorMenuContent.visibility = if (menu == MainMenu.AUTHOR) View.VISIBLE else View.GONE

        styleMenuTile(binding.menuUsb, binding.menuUsbIcon, binding.menuUsbLabel, menu == MainMenu.USB)
        styleMenuTile(binding.menuWifi, binding.menuWifiIcon, binding.menuWifiLabel, menu == MainMenu.WIFI)
        styleMenuTile(
            binding.menuControls,
            binding.menuControlsIcon,
            binding.menuControlsLabel,
            menu == MainMenu.CONTROLS,
        )
        styleMenuTile(binding.menuAuthor, binding.menuAuthorIcon, binding.menuAuthorLabel, menu == MainMenu.AUTHOR)

        if (menu == MainMenu.WIFI) {
            stopChecklistUpdates()
            if (::wirelessController.isInitialized) {
                wirelessController.show()
            }
            binding.headerBadgeText.text = "Wi-Fi"
        } else if (menu == MainMenu.USB) {
            startChecklistUpdates()
        } else {
            stopChecklistUpdates()
            if (menu == MainMenu.CONTROLS) {
                syncControlsMenuSwitches()
            }
        }
    }

    private fun styleMenuTile(
        container: LinearLayout,
        icon: ImageView,
        label: TextView,
        selected: Boolean,
    ) {
        val primary = ContextCompat.getColor(this, R.color.brand_primary)
        val surface = ContextCompat.getColor(this, R.color.surface_interactive)
        val textOn = ContextCompat.getColor(this, R.color.text_primary)
        val textOff = ContextCompat.getColor(this, R.color.text_secondary)

        container.backgroundTintList = ColorStateList.valueOf(if (selected) primary else surface)
        icon.imageTintList = ColorStateList.valueOf(if (selected) textOn else textOff)
        label.setTextColor(if (selected) textOn else textOff)
    }

    // ==================== Controls & Author Menus ====================

    private fun setupControlsMenu() {
        syncControlsMenuSwitches()

        binding.mainCleanScreenSwitch.setOnCheckedChangeListener { _, isChecked ->
            if (syncingOverlaySwitches) return@setOnCheckedChangeListener
            prefs.cleanScreenMode = isChecked
            syncControlsMenuSwitches()
            refreshOverviewDashboard()
        }

        binding.mainShowStatsSwitch.setOnCheckedChangeListener { _, isChecked ->
            if (syncingOverlaySwitches) return@setOnCheckedChangeListener
            prefs.showStatsOverlay = isChecked
            syncControlsMenuSwitches()
            refreshOverviewDashboard()
        }

        binding.mainHideButtonSwitch.setOnCheckedChangeListener { _, isChecked ->
            if (syncingOverlaySwitches) return@setOnCheckedChangeListener
            prefs.hideSettingsButton = isChecked
            syncControlsMenuSwitches()
            refreshOverviewDashboard()
        }

        binding.mainAudioSwitch.setOnCheckedChangeListener { _, isChecked ->
            prefs.audioPlaybackEnabled = isChecked
            audioPlayer.isEnabled = isChecked
        }
    }

    private fun syncControlsMenuSwitches() {
        syncingOverlaySwitches = true
        binding.mainCleanScreenSwitch.isChecked = prefs.cleanScreenMode
        binding.mainShowStatsSwitch.isChecked = prefs.showStatsOverlay
        binding.mainHideButtonSwitch.isChecked = prefs.hideSettingsButton
        binding.mainAudioSwitch.isChecked = prefs.audioPlaybackEnabled
        syncingOverlaySwitches = false
    }

    private fun setupAuthorMenu() {
        binding.authorEmailRow.setOnClickListener {
            runCatching {
                startActivity(Intent(Intent.ACTION_SENDTO, Uri.parse("mailto:$AUTHOR_EMAIL")))
            }.onFailure {
                Toast.makeText(this, AUTHOR_EMAIL, Toast.LENGTH_SHORT).show()
            }
        }
        binding.authorPhoneRow.setOnClickListener {
            runCatching {
                startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:$AUTHOR_PHONE")))
            }.onFailure {
                Toast.makeText(this, AUTHOR_PHONE, Toast.LENGTH_SHORT).show()
            }
        }
        binding.authorGithubRow.setOnClickListener {
            runCatching {
                startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(AUTHOR_GITHUB_URL)))
            }.onFailure {
                Toast.makeText(this, AUTHOR_GITHUB_URL, Toast.LENGTH_SHORT).show()
            }
        }
    }

    // ==================== Wireless Controller ====================

    private fun setupWirelessController() {
        wirelessController =
            WirelessTabController(
                activity = this,
                views =
                    WirelessTabController.Views(
                        connecting = binding.wirelessConnecting,
                        firstTime = binding.wirelessFirstTime,
                        connected = binding.wirelessConnected,
                        pairedIdle = binding.wirelessPairedIdle,
                        repair = binding.wirelessTokenMismatch,
                        permDenied = binding.wirelessPermDenied,
                        scanButton = binding.wirelessScanButton,
                        rescanButton = binding.wirelessRescanButton,
                        enterCodeButton = binding.wirelessEnterCodeButton,
                        repairEnterCodeButton = binding.wirelessRepairEnterCodeButton,
                        permDeniedEnterCodeButton = binding.wirelessPermDeniedEnterCodeButton,
                        disconnectButton = binding.wirelessDisconnectButton,
                        forgetButton = binding.wirelessForgetButton,
                        reconnectButton = binding.wirelessReconnectButton,
                        idleForgetButton = binding.wirelessIdleForgetButton,
                        openSettingsButton = binding.wirelessOpenSettingsButton,
                        connectedMacName = binding.connectedMacName,
                        connectedMacIp = binding.connectedMacIp,
                        connectingLabel = binding.connectingLabel,
                        connectingSubtitle = binding.connectingSubtitle,
                        idleMacName = binding.idleMacName,
                        idleMacIp = binding.idleMacIp,
                        repairTitle = binding.repairTitle,
                        repairMessage = binding.repairMessage,
                    ),
                storage = pairedHostStorage,
                cameraPerm = cameraPerm,
                onConnectRequested = { host, port, token, deviceName, macName ->
                    connectWireless(host, port, token, deviceName, macName)
                },
                onCodePairRequested = { showCodePairingDialog() },
            )
        wirelessController.bind()
        binding.wirelessDisconnectButton.setOnClickListener { disconnect() }
        if (prefs.connectionMode == ConnectionMode.WIRELESS) {
            wirelessController.show()
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(
        requestCode: Int,
        resultCode: Int,
        data: Intent?,
    ) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == WirelessTabController.REQ_SCAN && resultCode == RESULT_OK) {
            val url = data?.getStringExtra(QRScannerActivity.EXTRA_URL) ?: return
            wirelessController.onScanResult(url)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == WirelessTabController.REQ_CAMERA) {
            val granted = grantResults.firstOrNull() == android.content.pm.PackageManager.PERMISSION_GRANTED
            wirelessController.onCameraPermissionResult(granted)
        }
    }

    // ==================== Performance & Fullscreen ====================

    private fun enablePerformanceMode() {
        try {
            val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock =
                powerManager.newWakeLock(
                    PowerManager.PARTIAL_WAKE_LOCK,
                    "SideScreen::PerformanceMode",
                )
            wakeLock?.acquire(30 * 60 * 1000L)
        } catch (e: Exception) {
            log("⚠️ Performance mode failed: ${e.message}")
        }
    }

    private fun enableFullscreenMode() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes.layoutInDisplayCutoutMode =
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            @Suppress("DEPRECATION")
            window.setDecorFitsSystemWindows(false)
            window.insetsController?.let { controller ->
                controller.hide(WindowInsets.Type.statusBars() or WindowInsets.Type.navigationBars())
                controller.systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            }
        } else {
            @Suppress("DEPRECATION")
            window.decorView.systemUiVisibility = (
                View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
                    or View.SYSTEM_UI_FLAG_FULLSCREEN
                    or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                    or View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                    or View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
                    or View.SYSTEM_UI_FLAG_LAYOUT_STABLE
            )
        }
    }

    private fun disableFullscreenMode() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.insetsController?.show(WindowInsets.Type.statusBars() or WindowInsets.Type.navigationBars())
        } else {
            @Suppress("DEPRECATION")
            window.decorView.systemUiVisibility = View.SYSTEM_UI_FLAG_VISIBLE
        }
    }

    // ==================== Surface & UI Setup ====================

    @SuppressLint("ClickableViewAccessibility")
    private fun setupSurface() {
        binding.surfaceView.holder.addCallback(
            object : SurfaceHolder.Callback {
                override fun surfaceCreated(holder: SurfaceHolder) {
                    mainDiag("surfaceCreated")
                }

                override fun surfaceChanged(
                    holder: SurfaceHolder,
                    format: Int,
                    width: Int,
                    height: Int,
                ) {
                    mainDiag("surfaceChanged: ${width}x$height")
                    currentSurfaceHolder = holder
                    initializeDecoderForCurrentSurface()
                }

                override fun surfaceDestroyed(holder: SurfaceHolder) {
                    mainDiag("surfaceDestroyed")
                    if (!decoderUsingTextureView) {
                        videoDecoder?.release()
                        videoDecoder = null
                    }
                    currentSurfaceHolder = null
                }
            },
        )

        binding.textureView.surfaceTextureListener =
            object : TextureView.SurfaceTextureListener {
                override fun onSurfaceTextureAvailable(
                    surface: SurfaceTexture,
                    width: Int,
                    height: Int,
                ) {
                    currentTextureSurface = Surface(surface)
                    initializeDecoderForCurrentSurface()
                }

                override fun onSurfaceTextureSizeChanged(
                    surface: SurfaceTexture,
                    width: Int,
                    height: Int,
                ) {
                    applyTextureTransform()
                }

                override fun onSurfaceTextureDestroyed(surface: SurfaceTexture): Boolean {
                    if (decoderUsingTextureView) {
                        videoDecoder?.release()
                        videoDecoder = null
                    }
                    currentTextureSurface?.release()
                    currentTextureSurface = null
                    return true
                }

                override fun onSurfaceTextureUpdated(surface: SurfaceTexture) = Unit
            }

        if (binding.textureView.isAvailable && currentTextureSurface == null) {
            binding.textureView.surfaceTexture?.let { currentTextureSurface = Surface(it) }
        }

        binding.surfaceView.setOnTouchListener { view, event ->
            handleTouch(view, event)
            true
        }
        binding.textureView.setOnTouchListener { view, event ->
            handleTouch(view, event)
            true
        }
    }

    private fun setupUI() {
        binding.connectButton.setOnClickListener {
            var host =
                binding.hostInput.text
                    .toString()
                    .trim()
                    .ifEmpty { "127.0.0.1" }
            val port =
                binding.portInput.text
                    .toString()
                    .trim()
                    .toIntOrNull() ?: (54321 + prefs.selectedDisplaySlot)

            if (host.equals("localhost", ignoreCase = true)) {
                host = "127.0.0.1"
            }

            if (host.isBlank()) {
                showError("Please enter a host address")
                return@setOnClickListener
            }

            val slot = prefs.selectedDisplaySlot
            val title = if (port == 54321 + slot) "Mac · Display ${slot + 1}" else "$host:$port"
            updateStatus("Connecting…")
            connect(host, port, title, slot)
        }

        binding.disconnectButton.setOnClickListener { disconnect() }
        updateStatus("Checking USB connection…")
    }

    private fun setupDisplaySlotSelector() {
        val savedSlot = prefs.selectedDisplaySlot
        val initialId =
            when (savedSlot) {
                1 -> R.id.slotDisplay2
                2 -> R.id.slotDisplay3
                else -> R.id.slotDisplay1
            }
        binding.displaySlotGroup.check(initialId)
        applyDisplaySlot(savedSlot)

        binding.displaySlotGroup.addOnButtonCheckedListener { _, checkedId, isChecked ->
            if (!isChecked) return@addOnButtonCheckedListener
            val slot =
                when (checkedId) {
                    R.id.slotDisplay2 -> 1
                    R.id.slotDisplay3 -> 2
                    else -> 0
                }
            prefs.selectedDisplaySlot = slot
            applyDisplaySlot(slot)
            if (activeMenu == MainMenu.USB && !isConnected) {
                updateChecklist()
            }
        }
    }

    private fun applyDisplaySlot(slot: Int) {
        val port = 54321 + slot
        binding.portInput.setText(port.toString())
        binding.connectButton.text = "Connect Display ${slot + 1}"
    }

    private fun setupGuidedChecklistHelp() {
        binding.rowDeveloperMode.setOnClickListener {
            showSetupHelpDialog(
                title = "Developer Options",
                message = "Open Android Settings → About device → tap Build number 7 times.",
                settingsAction = Settings.ACTION_DEVICE_INFO_SETTINGS,
                actionLabel = "Open About Device",
            )
        }
        binding.rowUsbDebugging.setOnClickListener {
            showSetupHelpDialog(
                title = "USB Debugging",
                message = "Open Developer options and enable USB debugging, then tap Allow when connected to Mac.",
                settingsAction = Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS,
                actionLabel = "Open Developer Options",
            )
        }
        binding.rowUsbConnected.setOnClickListener {
            showSetupHelpDialog(
                title = "USB-C Cable",
                message = "Connect your device to your Mac with a USB-C data cable.",
                settingsAction = null,
                actionLabel = null,
            )
        }
        binding.rowMacServer.setOnClickListener {
            val slot = prefs.selectedDisplaySlot + 1
            val port = 54321 + prefs.selectedDisplaySlot
            showSetupHelpDialog(
                title = "Mac Host Not Detected",
                message =
                    "Start Side Screen on your Mac and ensure Display $slot (port $port) is active in USB-C mode.",
                settingsAction = null,
                actionLabel = null,
            )
        }
    }

    private fun showSetupHelpDialog(
        title: String,
        message: String,
        settingsAction: String?,
        actionLabel: String?,
    ) {
        val builder =
            MaterialAlertDialogBuilder(this)
                .setTitle(title)
                .setMessage(message)
                .setNegativeButton("Close", null)
        if (settingsAction != null && actionLabel != null) {
            builder.setPositiveButton(actionLabel) { _, _ ->
                runCatching { startActivity(Intent(settingsAction)) }
                    .onFailure { runCatching { startActivity(Intent(Settings.ACTION_SETTINGS)) } }
            }
        }
        builder.show()
    }

    private fun showError(message: String) {
        runOnUiThread {
            if (isFinishing || isDestroyed) return@runOnUiThread
            try {
                android.app.AlertDialog
                    .Builder(this)
                    .setTitle("Connection Error")
                    .setMessage(message)
                    .setPositiveButton("OK", null)
                    .show()
            } catch (_: WindowManager.BadTokenException) {
            }
        }
    }

    private fun updateStatus(status: String) {
        runOnUiThread {
            binding.statusText.text = status
        }
    }

    // ==================== Floating HUD & In-Stream Controls ====================

    @SuppressLint("ClickableViewAccessibility", "InflateParams")
    private fun setupDraggableOverlay() {
        binding.statusBar.setOnTouchListener { view, event ->
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    isDraggingOverlay = true
                    overlayDx = view.x - event.rawX
                    overlayDy = view.y - event.rawY
                    true
                }

                MotionEvent.ACTION_MOVE -> {
                    if (isDraggingOverlay) {
                        var newX = event.rawX + overlayDx
                        var newY = event.rawY + overlayDy
                        val parent = view.parent as View
                        newX = OverlayBounds.clamp(newX, parent.width, view.width)
                        newY = OverlayBounds.clamp(newY, parent.height, view.height)
                        view.animate().x(newX).y(newY).setDuration(0).start()
                    }
                    true
                }

                MotionEvent.ACTION_UP -> {
                    if (isDraggingOverlay) {
                        prefs.overlayX = view.x
                        prefs.overlayY = view.y
                        isDraggingOverlay = false
                    }
                    true
                }

                else -> false
            }
        }
    }

    private fun restoreOverlayPosition() {
        val x = prefs.overlayX
        val y = prefs.overlayY
        if (x >= 0 && y >= 0) {
            binding.statusBar.post {
                binding.statusBar.x = x
                binding.statusBar.y = y
            }
        }
        val opacity = prefs.overlayOpacity
        updateOverlayOpacity(opacity)
        updateSettingsButtonOpacity(opacity)
        updateOverlayVisibility(prefs.showStatsOverlay)
    }

    private fun updateOverlayOpacity(opacity: Float) {
        binding.statusBar.alpha = opacity
    }

    private fun updateOverlayVisibility(show: Boolean) {
        if (isConnected && show) {
            binding.statusBar.visibility = View.VISIBLE
            val x = prefs.overlayX
            val y = prefs.overlayY
            if (x >= 0 && y >= 0) {
                binding.statusBar.post {
                    binding.statusBar.x = x
                    binding.statusBar.y = y
                }
            }
        } else {
            binding.statusBar.visibility = View.GONE
        }
    }

    @SuppressLint("InflateParams", "SetTextI18n")
    private fun showSettingsDialog() {
        val dialog = Dialog(this)
        dialog.requestWindowFeature(Window.FEATURE_NO_TITLE)
        dialog.setContentView(R.layout.dialog_settings)
        dialog.window?.setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))

        val view = dialog.findViewById<View>(android.R.id.content)
        val cleanScreenSwitch = view.findViewById<SwitchMaterial>(R.id.cleanScreenSwitch)
        val audioPlaybackSwitch = view.findViewById<SwitchMaterial>(R.id.audioPlaybackSwitch)
        val showStatsSwitch = view.findViewById<SwitchMaterial>(R.id.showStatsSwitch)
        val hideSettingsSwitch = view.findViewById<SwitchMaterial>(R.id.hideSettingsSwitch)
        val opacitySlider = view.findViewById<Slider>(R.id.opacitySlider)
        val opacityValue = view.findViewById<TextView>(R.id.opacityValue)
        val resetButton = view.findViewById<View>(R.id.resetPositionButton)
        val resetSettingsBtn = view.findViewById<View>(R.id.resetSettingsButton)
        val disconnectButton = view.findViewById<View>(R.id.disconnectSettingsButton)
        val closeButton = view.findViewById<View>(R.id.closeButton)

        disconnectButton.visibility = if (isConnected) View.VISIBLE else View.GONE

        val cornerTopLeft = view.findViewById<MaterialButton>(R.id.cornerTopLeft)
        val cornerTopRight = view.findViewById<MaterialButton>(R.id.cornerTopRight)
        val cornerBottomLeft = view.findViewById<MaterialButton>(R.id.cornerBottomLeft)
        val cornerBottomRight = view.findViewById<MaterialButton>(R.id.cornerBottomRight)
        val positionTopCenter = view.findViewById<MaterialButton>(R.id.positionTopCenter)
        val positionBottomCenter = view.findViewById<MaterialButton>(R.id.positionBottomCenter)
        val positionCenterLeft = view.findViewById<MaterialButton>(R.id.positionCenterLeft)
        val positionCenterRight = view.findViewById<MaterialButton>(R.id.positionCenterRight)

        var dialogSyncing = false

        fun refreshDialogOverlaySwitches() {
            dialogSyncing = true
            cleanScreenSwitch.isChecked = prefs.cleanScreenMode
            showStatsSwitch.isChecked = prefs.showStatsOverlay
            hideSettingsSwitch.isChecked = prefs.hideSettingsButton
            dialogSyncing = false
            syncControlsMenuSwitches()
            refreshOverviewDashboard()
        }

        refreshDialogOverlaySwitches()
        audioPlaybackSwitch.isChecked = prefs.audioPlaybackEnabled
        opacitySlider.value = prefs.overlayOpacity
        opacityValue.text = "${(prefs.overlayOpacity * 100).toInt()}%"

        fun updatePositionSelection(selectedPosition: Int) {
            val buttons =
                listOf(
                    cornerBottomRight,
                    cornerBottomLeft,
                    cornerTopRight,
                    cornerTopLeft,
                    positionTopCenter,
                    positionBottomCenter,
                    positionCenterLeft,
                    positionCenterRight,
                )
            buttons.forEachIndexed { index, button ->
                if (index == selectedPosition) {
                    button.backgroundTintList = ColorStateList.valueOf(0x403B82F6)
                    button.strokeColor = ColorStateList.valueOf(0xFF3B82F6.toInt())
                } else {
                    button.backgroundTintList = null
                    button.strokeColor = ColorStateList.valueOf(0xFF364661.toInt())
                }
            }
        }
        updatePositionSelection(prefs.settingsButtonCorner)

        cleanScreenSwitch.setOnCheckedChangeListener { _, isChecked ->
            if (dialogSyncing) return@setOnCheckedChangeListener
            prefs.cleanScreenMode = isChecked
            updateOverlayVisibility(prefs.showStatsOverlay)
            if (isConnected) applySettingsButtonVisibility()
            refreshDialogOverlaySwitches()
            if (isChecked) {
                Toast
                    .makeText(
                        this,
                        "Clean Screen enabled — swipe Back anytime to reveal controls",
                        Toast.LENGTH_LONG,
                    ).show()
            }
        }

        audioPlaybackSwitch.setOnCheckedChangeListener { _, isChecked ->
            prefs.audioPlaybackEnabled = isChecked
            audioPlayer.isEnabled = isChecked
            binding.audioBadgeText.visibility =
                if (audioStreamActive && isChecked) View.VISIBLE else View.GONE
            syncControlsMenuSwitches()
        }

        showStatsSwitch.setOnCheckedChangeListener { _, isChecked ->
            if (dialogSyncing) return@setOnCheckedChangeListener
            prefs.showStatsOverlay = isChecked
            updateOverlayVisibility(isChecked)
            refreshDialogOverlaySwitches()
        }

        hideSettingsSwitch.setOnCheckedChangeListener { _, isChecked ->
            if (dialogSyncing) return@setOnCheckedChangeListener
            prefs.hideSettingsButton = isChecked
            if (isConnected) applySettingsButtonVisibility()
            refreshDialogOverlaySwitches()
            if (isChecked) {
                Toast
                    .makeText(
                        this,
                        "Floating button hidden — swipe Back to reveal it",
                        Toast.LENGTH_LONG,
                    ).show()
            }
        }

        opacitySlider.addOnChangeListener { _, value, _ ->
            prefs.overlayOpacity = value
            updateOverlayOpacity(value)
            updateSettingsButtonOpacity(value)
            opacityValue.text = "${(value * 100).toInt()}%"
        }

        resetButton.setOnClickListener {
            prefs.overlayX = -1f
            prefs.overlayY = -1f
            val dm = resources.displayMetrics
            binding.statusBar
                .animate()
                .x(dm.widthPixels - binding.statusBar.width - 48f)
                .y(48f)
                .setDuration(300)
                .start()
        }

        val cornerClick: (Int) -> Unit = { pos ->
            prefs.settingsButtonCorner = pos
            updatePositionSelection(pos)
            updateSettingsButtonPosition(pos)
        }
        cornerBottomRight.setOnClickListener { cornerClick(0) }
        cornerBottomLeft.setOnClickListener { cornerClick(1) }
        cornerTopRight.setOnClickListener { cornerClick(2) }
        cornerTopLeft.setOnClickListener { cornerClick(3) }
        positionTopCenter.setOnClickListener { cornerClick(4) }
        positionBottomCenter.setOnClickListener { cornerClick(5) }
        positionCenterLeft.setOnClickListener { cornerClick(6) }
        positionCenterRight.setOnClickListener { cornerClick(7) }
        resetSettingsBtn.setOnClickListener { cornerClick(0) }

        disconnectButton.setOnClickListener {
            dialog.dismiss()
            disconnect()
        }

        closeButton.setOnClickListener { dialog.dismiss() }

        dialog.show()
        dialog.window?.setLayout(WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.WRAP_CONTENT)
    }

    private fun updateSettingsButtonOpacity(opacity: Float) {
        binding.settingsButton.alpha = opacity
    }

    private fun setupSettingsButton() {
        binding.settingsButton.setOnClickListener { showSettingsDialog() }

        onBackPressedDispatcher.addCallback(
            this,
            object : androidx.activity.OnBackPressedCallback(true) {
                override fun handleOnBackPressed() {
                    if (isConnected && prefs.hideSettingsButton &&
                        binding.settingsButton.visibility != View.VISIBLE
                    ) {
                        revealSettingsButtonTemporarily()
                    } else if (isConnected) {
                        showSettingsDialog()
                    } else {
                        isEnabled = false
                        onBackPressedDispatcher.onBackPressed()
                        isEnabled = true
                    }
                }
            },
        )
    }

    private fun applySettingsButtonVisibility() {
        binding.settingsButton.visibility =
            if (prefs.hideSettingsButton) View.GONE else View.VISIBLE
    }

    private val revealHandler = Handler(Looper.getMainLooper())
    private val hideSettingsButtonRunnable =
        Runnable {
            if (isConnected && prefs.hideSettingsButton) {
                binding.settingsButton.visibility = View.GONE
            }
        }

    private fun revealSettingsButtonTemporarily() {
        binding.settingsButton.visibility = View.VISIBLE
        revealHandler.removeCallbacks(hideSettingsButtonRunnable)
        revealHandler.postDelayed(hideSettingsButtonRunnable, 6_000L)
    }

    private fun restoreSettingsButtonPosition() {
        updateSettingsButtonPosition(prefs.settingsButtonCorner)
    }

    private fun updateSettingsButtonPosition(position: Int) {
        val constraintLayout = binding.root
        val constraintSet = ConstraintSet()
        constraintSet.clone(constraintLayout)

        val buttonId = binding.settingsButton.id
        val marginDp = (24 * resources.displayMetrics.density).toInt()

        constraintSet.clear(buttonId, ConstraintSet.TOP)
        constraintSet.clear(buttonId, ConstraintSet.BOTTOM)
        constraintSet.clear(buttonId, ConstraintSet.START)
        constraintSet.clear(buttonId, ConstraintSet.END)

        when (position) {
            1 -> {
                constraintSet.connect(
                    buttonId,
                    ConstraintSet.BOTTOM,
                    ConstraintSet.PARENT_ID,
                    ConstraintSet.BOTTOM,
                    marginDp,
                )
                constraintSet.connect(
                    buttonId,
                    ConstraintSet.START,
                    ConstraintSet.PARENT_ID,
                    ConstraintSet.START,
                    marginDp,
                )
            }

            2 -> {
                constraintSet.connect(buttonId, ConstraintSet.TOP, ConstraintSet.PARENT_ID, ConstraintSet.TOP, marginDp)
                constraintSet.connect(buttonId, ConstraintSet.END, ConstraintSet.PARENT_ID, ConstraintSet.END, marginDp)
            }

            3 -> {
                constraintSet.connect(buttonId, ConstraintSet.TOP, ConstraintSet.PARENT_ID, ConstraintSet.TOP, marginDp)
                constraintSet.connect(
                    buttonId,
                    ConstraintSet.START,
                    ConstraintSet.PARENT_ID,
                    ConstraintSet.START,
                    marginDp,
                )
            }

            4 -> {
                constraintSet.connect(buttonId, ConstraintSet.TOP, ConstraintSet.PARENT_ID, ConstraintSet.TOP, marginDp)
                constraintSet.connect(buttonId, ConstraintSet.START, ConstraintSet.PARENT_ID, ConstraintSet.START, 0)
                constraintSet.connect(buttonId, ConstraintSet.END, ConstraintSet.PARENT_ID, ConstraintSet.END, 0)
            }

            5 -> {
                constraintSet.connect(
                    buttonId,
                    ConstraintSet.BOTTOM,
                    ConstraintSet.PARENT_ID,
                    ConstraintSet.BOTTOM,
                    marginDp,
                )
                constraintSet.connect(buttonId, ConstraintSet.START, ConstraintSet.PARENT_ID, ConstraintSet.START, 0)
                constraintSet.connect(buttonId, ConstraintSet.END, ConstraintSet.PARENT_ID, ConstraintSet.END, 0)
            }

            6 -> {
                constraintSet.connect(buttonId, ConstraintSet.TOP, ConstraintSet.PARENT_ID, ConstraintSet.TOP, 0)
                constraintSet.connect(buttonId, ConstraintSet.BOTTOM, ConstraintSet.PARENT_ID, ConstraintSet.BOTTOM, 0)
                constraintSet.connect(
                    buttonId,
                    ConstraintSet.START,
                    ConstraintSet.PARENT_ID,
                    ConstraintSet.START,
                    marginDp,
                )
            }

            7 -> {
                constraintSet.connect(buttonId, ConstraintSet.TOP, ConstraintSet.PARENT_ID, ConstraintSet.TOP, 0)
                constraintSet.connect(buttonId, ConstraintSet.BOTTOM, ConstraintSet.PARENT_ID, ConstraintSet.BOTTOM, 0)
                constraintSet.connect(buttonId, ConstraintSet.END, ConstraintSet.PARENT_ID, ConstraintSet.END, marginDp)
            }

            else -> {
                constraintSet.connect(
                    buttonId,
                    ConstraintSet.BOTTOM,
                    ConstraintSet.PARENT_ID,
                    ConstraintSet.BOTTOM,
                    marginDp,
                )
                constraintSet.connect(buttonId, ConstraintSet.END, ConstraintSet.PARENT_ID, ConstraintSet.END, marginDp)
            }
        }

        binding.settingsButton.translationX = 0f
        binding.settingsButton.translationY = 0f
        constraintSet.applyTo(constraintLayout)
    }

    // ==================== Decoder & Stream Callbacks ====================

    private fun warnIfAvcOnlyWithoutNegotiation() {
        if (!CodecCapabilities.hasHevcDecoder && streamClient?.codecNegotiated != true) {
            runOnUiThread {
                updateStatus("Device has no HEVC decoder. Update Side Screen on Mac for H.264.")
            }
        }
    }

    private fun onStreamCodecSelected(isHevc: Boolean) {
        val expectedMime = if (isHevc) MediaFormat.MIMETYPE_VIDEO_HEVC else MediaFormat.MIMETYPE_VIDEO_AVC
        runOnUiThread {
            val dec = videoDecoder
            when {
                dec == null -> initializeDecoderForCurrentSurface()
                dec.mime != expectedMime -> {
                    dec.release()
                    videoDecoder = null
                    initializeDecoderForCurrentSurface()
                }
            }
        }
    }

    private fun updateResolutionOverlay() {
        if (displayWidth <= 0 || displayHeight <= 0) return
        val stream = "${displayWidth}x$displayHeight"
        val differs = desktopWidth > 0 && (desktopWidth != displayWidth || desktopHeight != displayHeight)
        binding.resolutionText.text = if (differs) "$stream (${desktopWidth}x$desktopHeight)" else stream
    }

    private fun shouldUseTextureView(): Boolean = displayFlipHorizontal || displayFlipVertical

    private fun activeVideoSurface(): Pair<Surface, Boolean>? {
        return if (shouldUseTextureView()) {
            currentTextureSurface?.takeIf { it.isValid }?.let { it to true }
        } else {
            currentSurfaceHolder?.surface?.takeIf { it.isValid }?.let { it to false }
        }
    }

    private fun initializeDecoderForCurrentSurface() {
        if (displayWidth <= 0 || displayHeight <= 0) return
        if (!CodecCapabilities.hasHevcDecoder && streamClient?.codecNegotiated != true) return

        val (surface, useTextureView) = activeVideoSurface() ?: return

        if (videoDecoder != null && decoderUsingTextureView == useTextureView) {
            try {
                videoDecoder?.updateResolution(displayWidth, displayHeight)
                return
            } catch (_: Exception) {
            }
        }

        videoDecoder?.release()
        videoDecoder = null
        decoderUsingTextureView = useTextureView

        try {
            val displayObj =
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    display
                } else {
                    @Suppress("DEPRECATION")
                    windowManager.defaultDisplay
                }
            val mime =
                if (streamClient?.streamCodecIsHevc == false) {
                    MediaFormat.MIMETYPE_VIDEO_AVC
                } else {
                    MediaFormat.MIMETYPE_VIDEO_HEVC
                }
            videoDecoder = VideoDecoder(surface, displayObj, displayWidth, displayHeight, mime)
            videoDecoder?.onFrameDecoded = { buffer -> streamClient?.releaseBuffer(buffer) }
            videoDecoder?.onKeyframeRequired = { force, reason -> streamClient?.requestKeyframe(force, reason) }
            videoDecoder?.onDecoderStalled = {
                val panel = PanelGeometry.of(displayObj)
                val cap =
                    panel?.let {
                        CodecCapabilities.maxStreamSize(mime, it.width, it.height, CodecCapabilities.REFERENCE_FPS)
                    }
                runOnUiThread {
                    val capText = cap?.let { " (max ~${it.first}×${it.second})" } ?: ""
                    Toast
                        .makeText(
                            this,
                            "Stream resolution exceeds decoder limit$capText. Lower resolution or FPS on Mac.",
                            Toast.LENGTH_LONG,
                        ).show()
                }
            }
            streamClient?.requestKeyframe(force = true, reason = "decoder initialized")
        } catch (e: Exception) {
            decoderUsingTextureView = false
            runOnUiThread {
                updateStatus("Video decoder failed: ${e.message}")
                if (isConnected) {
                    Toast.makeText(this, "Video decoder failed — reconnect to retry.", Toast.LENGTH_LONG).show()
                }
            }
        }
    }

    private fun setupStreamClientCallbacks() {
        streamClient?.onFrameReceived = { frameData, frameSize, timestamp, isKeyframe ->
            val dec = videoDecoder
            if (dec != null) {
                dec.decode(frameData, frameSize, timestamp, isKeyframe)
            } else {
                streamClient?.releaseBuffer(frameData)
            }
        }

        videoDecoder?.onFrameDecoded = { buffer -> streamClient?.releaseBuffer(buffer) }
        videoDecoder?.onKeyframeRequired = { force, reason -> streamClient?.requestKeyframe(force, reason) }

        streamClient?.onLatencyMeasured = { rttMs ->
            runOnUiThread {
                binding.latencyText.text = String.format("%.1f ms", rttMs)
            }
        }

        streamClient?.onConnectionStatus = { connected ->
            runOnUiThread {
                isConnected = connected
                reviewPrompter.onConnectionChanged(connected)
                binding.connectButton.isEnabled = !connected
                binding.disconnectButton.isEnabled = connected
                binding.statusIndicator.setBackgroundResource(
                    if (connected) R.drawable.status_indicator_green else R.drawable.status_indicator_red,
                )

                if (connected) {
                    updateStatus("Connected · $activeConnectTitle")
                    binding.headerBadgeText.text = "Live"
                    historyStore.record(
                        title = activeConnectTitle,
                        mode = activeConnectMode,
                        host = activeConnectHost,
                        port = activeConnectPort,
                        displaySlot = activeConnectSlot,
                    )
                    refreshOverviewDashboard()
                    startPingTimer()
                    stopChecklistUpdates()
                    enableFullscreenMode()
                    binding.settingsPanel.visibility = View.GONE
                    applySettingsButtonVisibility()
                    restoreSettingsButtonPosition()
                    updateOverlayVisibility(prefs.showStatsOverlay)

                    if (activeConnectMode == ConnectionMode.WIRELESS) {
                        val entry = pairedHostStorage.load()
                        wirelessController.onConnectSuccess(
                            entry?.macName ?: activeConnectTitle,
                            entry?.host ?: activeConnectHost,
                        )
                    }
                } else {
                    updateStatus("Disconnected")
                    binding.headerBadgeText.text = "Idle"
                    stopPingTimer()
                    disableFullscreenMode()
                    resetOrientationToSensor()
                    binding.settingsPanel.visibility = View.VISIBLE
                    binding.settingsButton.visibility = View.GONE
                    binding.statusBar.visibility = View.GONE
                    refreshOverviewDashboard()
                    if (activeMenu == MainMenu.WIFI) {
                        wirelessController.onStreamDisconnected()
                    } else if (activeMenu == MainMenu.USB) {
                        startChecklistUpdates()
                    }
                }
            }
        }

        streamClient?.onDesktopSize = { w, h ->
            desktopWidth = w
            desktopHeight = h
            runOnUiThread { updateResolutionOverlay() }
        }

        streamClient?.onCodecSelected = { isHevc -> onStreamCodecSelected(isHevc) }

        streamClient?.onDisplaySize = { width, height, rotation, flipHorizontal, flipVertical ->
            warnIfAvcOnlyWithoutNegotiation()
            displayWidth = width
            displayHeight = height
            displayRotation = rotation
            displayFlipHorizontal = flipHorizontal
            displayFlipVertical = flipVertical
            runOnUiThread {
                updateResolutionOverlay()
                applyRotation(rotation, flipHorizontal, flipVertical)
                initializeDecoderForCurrentSurface()
            }
        }

        streamClient?.onStats = { fps, mbps ->
            runOnUiThread {
                binding.fpsText.text = String.format("%.1f", fps)
                binding.bitrateText.text = String.format("%.1f Mbps", mbps)
            }
        }

        streamClient?.onAudioFrame = { pcmData, length, sampleRate, channels ->
            audioPlayer.writePcm(pcmData, length, sampleRate, channels)
            if (!audioStreamActive) {
                audioStreamActive = true
                runOnUiThread {
                    binding.audioBadgeText.visibility =
                        if (prefs.audioPlaybackEnabled) View.VISIBLE else View.GONE
                }
            }
        }
    }

    // ==================== Code Pairing & Connections ====================

    private fun showCodePairingDialog() {
        val view = layoutInflater.inflate(R.layout.dialog_code_pairing, null)
        val hostField = view.findViewById<android.widget.EditText>(R.id.codePairHost)
        val portField = view.findViewById<android.widget.EditText>(R.id.codePairPort)
        val codeField = view.findViewById<android.widget.EditText>(R.id.codePairCode)
        val errorText = view.findViewById<TextView>(R.id.codePairError)

        pairedHostStorage.load()?.let { cached ->
            hostField.setText(cached.host)
            portField.setText(cached.port.toString())
        }

        val dialog =
            MaterialAlertDialogBuilder(this)
                .setTitle("Pair with 8-Digit Code")
                .setView(view)
                .setPositiveButton("Pair", null)
                .setNegativeButton("Cancel", null)
                .create()

        dialog.setOnShowListener {
            val pairButton = dialog.getButton(android.app.AlertDialog.BUTTON_POSITIVE)
            pairButton.setOnClickListener {
                val host = hostField.text.toString().trim()
                val port = portField.text.toString().trim().toIntOrNull()
                val code = codeField.text.toString().filter { it.isDigit() }

                errorText.visibility = View.GONE
                when {
                    host.isEmpty() -> {
                        errorText.text = "Enter the Mac IP address shown in the Wireless tab."
                        errorText.visibility = View.VISIBLE
                        return@setOnClickListener
                    }

                    port == null || port !in 1..65535 -> {
                        errorText.text = "Port must be between 1 and 65535."
                        errorText.visibility = View.VISIBLE
                        return@setOnClickListener
                    }

                    code.length != AuthHandshake.PAIR_CODE_LEN -> {
                        errorText.text = "The pairing code is ${AuthHandshake.PAIR_CODE_LEN} digits."
                        errorText.visibility = View.VISIBLE
                        return@setOnClickListener
                    }
                }
                val validPort = port ?: return@setOnClickListener
                pairButton.isEnabled = false
                pairButton.text = "Pairing…"

                fun showPairError(message: String) {
                    runOnUiThread {
                        pairButton.isEnabled = true
                        pairButton.text = "Pair"
                        errorText.text = message
                        errorText.visibility = View.VISIBLE
                    }
                }

                val deviceName = WirelessTabController.defaultDeviceName(this@MainActivity)
                pairingJob =
                    lifecycleScope.launch(Dispatchers.IO) {
                        try {
                            val client = StreamClient(host, validPort, applicationContext)
                            val result = client.pairWithCode(code, deviceName)
                            ensureActive()
                            runOnUiThread {
                                dialog.dismiss()
                                wirelessController.onCodePairComplete(host, validPort, result.token, result.macName)
                            }
                        } catch (e: StreamClient.PairingError) {
                            showPairError(
                                when (e) {
                                    is StreamClient.PairingError.CodeRejected ->
                                        "Code not accepted. Check your Mac for the latest code."

                                    is StreamClient.PairingError.HostTooOld ->
                                        "Update Side Screen on your Mac to use code pairing."
                                },
                            )
                        } catch (e: StreamClient.WirelessConnectError) {
                            showPairError(
                                when (e) {
                                    is StreamClient.WirelessConnectError.NetworkUnreachable ->
                                        "No response from $host:$port. Check both devices are on the same Wi-Fi."

                                    else -> "Connection error — try again."
                                },
                            )
                        } catch (e: kotlinx.coroutines.CancellationException) {
                            throw e
                        } catch (_: Exception) {
                            showPairError("Pairing failed — try again.")
                        }
                    }
            }
        }
        dialog.setOnDismissListener {
            pairingJob?.cancel()
            pairingJob = null
        }
        dialog.show()
    }

    private fun connectWireless(
        host: String,
        port: Int,
        token: ByteArray,
        deviceName: String,
        macName: String,
    ) {
        activeConnectTitle = macName.ifBlank { host }
        activeConnectMode = ConnectionMode.WIRELESS
        activeConnectHost = host
        activeConnectPort = port
        activeConnectSlot = -1

        lifecycleScope.launch(Dispatchers.IO) {
            try {
                streamClient = StreamClient(host, port, applicationContext)
                setupStreamClientCallbacks()
                streamClient?.connectWireless(token, deviceName)
            } catch (e: StreamClient.WirelessConnectError) {
                runOnUiThread { wirelessController.onConnectError(e) }
            } catch (_: Exception) {
                runOnUiThread {
                    wirelessController.onConnectError(StreamClient.WirelessConnectError.NetworkUnreachable)
                }
            }
        }
    }

    private fun connect(
        host: String,
        port: Int,
        title: String,
        slot: Int,
    ) {
        activeConnectTitle = title
        activeConnectMode = ConnectionMode.USB
        activeConnectHost = host
        activeConnectPort = port
        activeConnectSlot = slot

        lifecycleScope.launch(Dispatchers.IO) {
            try {
                streamClient = StreamClient(host, port, applicationContext)
                setupStreamClientCallbacks()
                streamClient?.connect()
            } catch (e: Exception) {
                val errorMessage =
                    when {
                        e.message?.contains("ECONNREFUSED") == true ->
                            "Mac server is not running. Start Side Screen on your Mac first."

                        e.message?.contains("Network is unreachable") == true ->
                            "Cannot reach Mac. Check your USB-C cable and ADB reverse."

                        e.message?.contains("timeout") == true ->
                            "Connection timed out on port $port."

                        else -> "Connection failed: ${e.message}"
                    }
                updateStatus("Connection failed")
                showError(errorMessage)
            }
        }
    }

    private fun disconnect() {
        stopPingTimer()
        streamClient?.disconnect()
        audioPlayer.release()
        audioStreamActive = false
        displayWidth = 0
        displayHeight = 0
        desktopWidth = 0
        desktopHeight = 0
        displayFlipHorizontal = false
        displayFlipVertical = false
        runOnUiThread {
            binding.audioBadgeText.visibility = View.GONE
            binding.textureView.visibility = View.GONE
            applyTextureTransform()
        }
    }

    private fun startPingTimer() {
        stopPingTimer()
        pingJob =
            lifecycleScope.launch(Dispatchers.IO) {
                while (true) {
                    kotlinx.coroutines.delay(1000)
                    streamClient?.sendPing()
                }
            }
    }

    private fun stopPingTimer() {
        pingJob?.cancel()
        pingJob = null
    }

    private fun cleanup() {
        try {
            disconnect()
            videoDecoder?.release()
            videoDecoder = null
            currentTextureSurface?.release()
            currentTextureSurface = null
            try {
                if (wakeLock?.isHeld == true) wakeLock?.release()
            } catch (_: Exception) {
            }
            wakeLock = null
        } catch (_: Exception) {
        }
    }

    // ==================== Touch & Transform ====================

    private fun handleTouch(
        view: View,
        event: MotionEvent,
    ) {
        val rawX = event.x / view.width.toFloat()
        val rawY = event.y / view.height.toFloat()
        val x = if (displayFlipHorizontal) 1f - rawX else rawX
        val y = if (displayFlipVertical) 1f - rawY else rawY
        val pointerCount = event.pointerCount.coerceAtMost(2)

        var x2 = 0f
        var y2 = 0f
        if (pointerCount >= 2) {
            val rawX2 = event.getX(1) / view.width.toFloat()
            val rawY2 = event.getY(1) / view.height.toFloat()
            x2 = if (displayFlipHorizontal) 1f - rawX2 else rawX2
            y2 = if (displayFlipVertical) 1f - rawY2 else rawY2
        }

        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                inputPredictor.reset()
                inputPredictor.addSample(x, y)
                streamClient?.sendTouch(x, y, 0, pointerCount, x2, y2)
            }

            MotionEvent.ACTION_POINTER_DOWN ->
                streamClient?.sendTouch(x, y, 0, pointerCount, x2, y2)

            MotionEvent.ACTION_MOVE -> {
                if (pointerCount == 1) {
                    inputPredictor.addSample(x, y)
                    val (px, py) = inputPredictor.predictPosition(12f)
                    streamClient?.sendTouch(px, py, 1, 1)
                } else {
                    streamClient?.sendTouch(x, y, 1, pointerCount, x2, y2)
                }
            }

            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                inputPredictor.reset()
                streamClient?.sendTouch(x, y, 2, 1)
            }

            MotionEvent.ACTION_POINTER_UP ->
                streamClient?.sendTouch(x, y, 2, pointerCount, x2, y2)
        }
    }

    private fun applyRotation(
        rotation: Int,
        flipHorizontal: Boolean,
        flipVertical: Boolean,
    ) {
        requestedOrientation =
            when (rotation) {
                90 -> ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
                180 -> ActivityInfo.SCREEN_ORIENTATION_REVERSE_LANDSCAPE
                270 -> ActivityInfo.SCREEN_ORIENTATION_REVERSE_PORTRAIT
                else -> ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
            }

        binding.surfaceView.rotation = 0f
        binding.surfaceView.visibility = View.VISIBLE
        binding.textureView.visibility = if (flipHorizontal || flipVertical) View.VISIBLE else View.GONE
        applyTextureTransform()
    }

    private fun applyTextureTransform() {
        val view = binding.textureView
        val matrix = Matrix()
        val centerX = view.width / 2f
        val centerY = view.height / 2f
        matrix.postScale(
            if (displayFlipHorizontal) -1f else 1f,
            if (displayFlipVertical) -1f else 1f,
            centerX,
            centerY,
        )
        view.setTransform(matrix)
    }

    private fun resetOrientationToSensor() {
        requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_FULL_SENSOR
    }

    private fun log(message: String) {
        runOnUiThread {
            val current = binding.logText.text.toString()
            val lines = current.split("\n").takeLast(5)
            binding.logText.text = (lines + message).joinToString("\n")
        }
    }

    override fun onResume() {
        super.onResume()
        if (!isConnected) {
            appUpdater.checkForUpdate()
            refreshOverviewDashboard()
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        stopChecklistUpdates()
        cleanup()
    }

    // ==================== USB Readiness Polling ====================

    private fun startChecklistUpdates() {
        checklistRunnable?.let { checklistHandler.removeCallbacks(it) }
        checklistRunnable =
            object : Runnable {
                override fun run() {
                    updateChecklist()
                    checklistHandler.postDelayed(this, 2000)
                }
            }
        checklistHandler.post(checklistRunnable!!)
    }

    private fun stopChecklistUpdates() {
        checklistRunnable?.let {
            checklistHandler.removeCallbacks(it)
            checklistRunnable = null
        }
    }

    private fun updateChecklist() {
        if (isConnected) return

        val isDeveloperModeEnabled =
            Settings.Secure.getInt(contentResolver, Settings.Global.DEVELOPMENT_SETTINGS_ENABLED, 0) == 1
        updateChecklistItem(binding.checkDeveloperMode, isDeveloperModeEnabled)

        val isAdbEnabled =
            Settings.Secure.getInt(contentResolver, Settings.Global.ADB_ENABLED, 0) == 1
        updateChecklistItem(binding.checkUsbDebugging, isAdbEnabled)

        val usbManager = getSystemService(Context.USB_SERVICE) as UsbManager
        val isUsbConnected = usbManager.deviceList.isNotEmpty() || isCharging()
        updateChecklistItem(binding.checkUsbConnected, isUsbConnected)

        lifecycleScope.launch(Dispatchers.IO) {
            if (isConnected) return@launch
            val port = binding.portInput.text.toString().toIntOrNull() ?: (54321 + prefs.selectedDisplaySlot)
            val isServerRunning = checkServerRunning("127.0.0.1", port)
            runOnUiThread {
                if (isConnected) return@runOnUiThread
                updateChecklistItem(binding.checkMacServer, isServerRunning)
                val allReady = isDeveloperModeEnabled && isAdbEnabled && isUsbConnected && isServerRunning
                updateMainStatus(allReady)
            }
        }
    }

    private fun updateMainStatus(allReady: Boolean) {
        binding.statusIndicator.setBackgroundResource(
            if (allReady) R.drawable.status_indicator_green else R.drawable.status_indicator_red,
        )
        binding.statusText.text = if (allReady) "USB-C ready to connect" else "Waiting for USB-C host"
        binding.headerBadgeText.text = if (allReady) "Ready" else "USB-C"
        binding.summaryUsbValue.text = if (allReady) "Ready" else "Not ready"
        binding.summaryUsbValue.setTextColor(
            ContextCompat.getColor(
                this,
                if (allReady) R.color.status_live else R.color.text_secondary,
            ),
        )
    }

    private fun updateChecklistItem(
        indicator: View,
        isOk: Boolean,
    ) {
        indicator.setBackgroundResource(
            if (isOk) R.drawable.status_indicator_green else R.drawable.status_indicator_red,
        )
    }

    private fun isCharging(): Boolean {
        val intentFilter = IntentFilter(Intent.ACTION_BATTERY_CHANGED)
        val batteryStatus = registerReceiver(null, intentFilter)
        val status = batteryStatus?.getIntExtra(android.os.BatteryManager.EXTRA_STATUS, -1) ?: -1
        return status == android.os.BatteryManager.BATTERY_STATUS_CHARGING ||
            status == android.os.BatteryManager.BATTERY_STATUS_FULL
    }

    private fun checkServerRunning(
        host: String,
        port: Int,
    ): Boolean {
        var socket: Socket? = null
        return try {
            socket = Socket()
            socket.connect(InetSocketAddress(host, port), 300)
            socket.soTimeout = 200
            val firstByte = socket.getInputStream().read()
            firstByte >= 0
        } catch (_: Exception) {
            false
        } finally {
            try {
                socket?.close()
            } catch (_: Exception) {
            }
        }
    }
}
