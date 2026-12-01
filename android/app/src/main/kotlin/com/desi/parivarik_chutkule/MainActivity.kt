package com.desi.parivarik_chutkule

import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.WindowManager
import android.view.inputmethod.InputMethodManager
import android.webkit.CookieManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.math.hypot

/**
 * Host activity for the reading app.
 *
 * Besides hosting the Flutter engine it owns a small set of native "system
 * guard" helpers that the Dart layer drives through [CHANNEL_NAME]: window
 * security flags, audio/clipboard cleanup, system-dialog awareness and a few
 * hardware panic triggers (volume double press, three-finger tap and a
 * two-finger parallel swipe).
 *
 * Every delayed task and every outbound channel call is funnelled through the
 * single [mainHandler] so nothing survives activity teardown.
 */
class MainActivity : FlutterActivity() {

    companion object {
        private const val CHANNEL_NAME = "com.desi.parivarik_chutkule/system_guard"

        /** Grace period after the last input before a touch burst restarts. */
        private const val TOUCH_THROTTLE_MS = 2000L

        /** Window in which two volume-down presses count as one double press. */
        private const val VOLUME_DOUBLE_WINDOW_MS = 600L

        /** Delay before a system dialog is treated as closed again. */
        private const val DIALOG_RESET_DELAY_MS = 500L

        /** How long audio focus is held so WebView sound cuts instantly. */
        private const val AUDIO_FOCUS_HOLD_MS = 400L

        /** Required travel for each finger during a parallel swipe, in dp. */
        private const val SWIPE_DISTANCE_DP = 50f

        /** Minimum alignment between the two finger vectors (cosine). */
        private const val SWIPE_PARALLEL_DOT = 0.7f
    }

    /** Single handler used for every delayed task and channel call. */
    private val mainHandler = Handler(Looper.getMainLooper())

    private var channel: MethodChannel? = null

    private var isPortalActive = false
    private var isSystemDialogActive = false

    private var twoFingerEnabled = true
    private var threeFingerEnabled = true
    private var volumeDoubleEnabled = true

    // Volume double-press tracking.
    private var lastVolumeDownTime = 0L
    private var consumeNextVolDownUp = false

    // Touch activity throttling.
    private var lastTouchEmitTime = 0L

    // Two-finger parallel swipe tracking.
    private var twoFingerTracking = false
    private var swipeEmitted = false
    private var firstPointerId = -1
    private var secondPointerId = -1
    private var startX0 = 0f
    private var startY0 = 0f
    private var startX1 = 0f
    private var startY1 = 0f

    /** Resets the system-dialog flag once the platform window settles. */
    private val resetDialogRunnable = Runnable {
        isSystemDialogActive = false
        emit("onSystemDialogChanged", false)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val created = MethodChannel(flutterEngine.dartExecutor, CHANNEL_NAME)
        created.setMethodCallHandler { call, result -> handleCall(call, result) }
        channel = created
    }

    override fun onDestroy() {
        mainHandler.removeCallbacksAndMessages(null)
        channel?.setMethodCallHandler(null)
        channel = null
        super.onDestroy()
    }

    // --------------------------------------------------------- channel bridge

    /** Sends an event back to Dart on the main thread, swallowing teardown races. */
    private fun emit(method: String, arguments: Any? = null) {
        mainHandler.post {
            try {
                channel?.invokeMethod(method, arguments)
            } catch (_: Exception) {
                // Channel can be detached while the activity is finishing.
            }
        }
    }

    private fun handleCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "setSecureFlag" -> {
                setSecureFlag(call.arguments as? Boolean ?: false)
                result.success(null)
            }

            "setPortalActive" -> {
                isPortalActive = call.arguments as? Boolean ?: false
                result.success(null)
            }

            "syncTriggerFlags" -> {
                syncTriggerFlags(call.arguments as? Map<*, *>)
                result.success(null)
            }

            "markSystemDialogActive" -> {
                markSystemDialogActive(call.arguments as? Boolean ?: false)
                result.success(null)
            }

            "flushCookies" -> {
                flushCookies()
                result.success(null)
            }

            "setKeepScreenOn" -> {
                setKeepScreenOn(call.arguments as? Boolean ?: false)
                result.success(null)
            }

            "instantCleanup" -> {
                instantCleanup()
                result.success(null)
            }

            else -> result.notImplemented()
        }
    }

    // -------------------------------------------------------------- window ops

    private fun setSecureFlag(enabled: Boolean) {
        runOnUiThread {
            if (enabled) {
                window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            } else {
                window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            }
        }
    }

    private fun setKeepScreenOn(enabled: Boolean) {
        runOnUiThread {
            if (enabled) {
                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            } else {
                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
        }
    }

    // ---------------------------------------------------------- trigger flags

    private fun syncTriggerFlags(flags: Map<*, *>?) {
        if (flags == null) {
            return
        }
        (flags["twoFingerEnabled"] as? Boolean)?.let { twoFingerEnabled = it }
        (flags["threeFingerEnabled"] as? Boolean)?.let { threeFingerEnabled = it }
        (flags["volumeDoubleEnabled"] as? Boolean)?.let { volumeDoubleEnabled = it }
    }

    // ----------------------------------------------------------- dialog state

    private fun markSystemDialogActive(active: Boolean) {
        if (active) {
            mainHandler.removeCallbacks(resetDialogRunnable)
            isSystemDialogActive = true
            emit("onSystemDialogChanged", true)
        } else {
            scheduleDialogReset()
        }
    }

    /** Schedules the deferred "dialog closed" reset, replacing any pending one. */
    private fun scheduleDialogReset() {
        mainHandler.removeCallbacks(resetDialogRunnable)
        mainHandler.postDelayed(resetDialogRunnable, DIALOG_RESET_DELAY_MS)
    }

    // ---------------------------------------------------------- cleanup hooks

    private fun flushCookies() {
        try {
            CookieManager.getInstance().flush()
        } catch (_: Exception) {
            // Cookie store may not be ready yet; nothing to flush.
        }
    }

    /**
     * Cuts media sound, drops the on-screen keyboard and wipes the clipboard.
     *
     * Audio is stopped by briefly stealing and releasing audio focus; device
     * volume itself is never altered.
     */
    private fun instantCleanup() {
        try {
            val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val request = AudioFocusRequest
                .Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                .build()
            audioManager.requestAudioFocus(request)
            mainHandler.postDelayed({
                try {
                    audioManager.abandonAudioFocusRequest(request)
                } catch (_: Exception) {
                    // Focus was already released.
                }
            }, AUDIO_FOCUS_HOLD_MS)
        } catch (_: Exception) {
            // Audio service unavailable; keep going with the rest of the cleanup.
        }

        try {
            val inputManager =
                getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
            inputManager.hideSoftInputFromWindow(window.decorView.windowToken, 0)
        } catch (_: Exception) {
            // Keyboard already dismissed.
        }

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val clipboard =
                    getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                clipboard.clearPrimaryClip()
            }
        } catch (_: Exception) {
            // Clipboard is not accessible on this window.
        }

        flushCookies()
    }

    // ----------------------------------------------------- system dialog hook

    @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
    override fun startActivityForResult(intent: Intent?, requestCode: Int, options: Bundle?) {
        mainHandler.removeCallbacks(resetDialogRunnable)
        isSystemDialogActive = true
        emit("onSystemDialogChanged", true)
        super.startActivityForResult(intent, requestCode, options)
    }

    @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        scheduleDialogReset()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        scheduleDialogReset()
    }

    override fun onResume() {
        super.onResume()
        if (isSystemDialogActive) {
            scheduleDialogReset()
        }
    }

    // -------------------------------------------------------- focus watchdog

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus && isPortalActive && !isSystemDialogActive) {
            emit("focusLost")
        }
    }

    // ------------------------------------------------------------ hardware key

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.keyCode == KeyEvent.KEYCODE_VOLUME_DOWN &&
            isPortalActive &&
            volumeDoubleEnabled
        ) {
            when (event.action) {
                KeyEvent.ACTION_DOWN -> {
                    if (event.repeatCount == 0) {
                        val now = System.currentTimeMillis()
                        if (now - lastVolumeDownTime <= VOLUME_DOUBLE_WINDOW_MS) {
                            lastVolumeDownTime = 0L
                            consumeNextVolDownUp = true
                            emit("volumeDoublePress")
                            return true
                        }
                        lastVolumeDownTime = now
                    }
                }

                KeyEvent.ACTION_UP -> {
                    if (consumeNextVolDownUp) {
                        consumeNextVolDownUp = false
                        return true
                    }
                }
            }
        }
        return super.dispatchKeyEvent(event)
    }

    // -------------------------------------------------------------- touch flow

    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        if (isPortalActive) {
            emitTouchActivity(ev)
            detectThreeFingerTap(ev)
            detectTwoFingerSwipe(ev)
        }
        return super.dispatchTouchEvent(ev)
    }

    /** Reports ongoing touch activity at most once every two seconds. */
    private fun emitTouchActivity(ev: MotionEvent) {
        val action = ev.actionMasked
        if (action != MotionEvent.ACTION_DOWN && action != MotionEvent.ACTION_MOVE) {
            return
        }
        val now = System.currentTimeMillis()
        if (now - lastTouchEmitTime >= TOUCH_THROTTLE_MS) {
            lastTouchEmitTime = now
            emit("nativeTouchActivity")
        }
    }

    /** Fires when a third finger lands, i.e. a three-finger tap begins. */
    private fun detectThreeFingerTap(ev: MotionEvent) {
        if (threeFingerEnabled &&
            ev.actionMasked == MotionEvent.ACTION_POINTER_DOWN &&
            ev.pointerCount >= 3
        ) {
            emit("threeFingerTap")
        }
    }

    /**
     * Detects two fingers travelling together in the same direction.
     *
     * Both fingers must cover at least [SWIPE_DISTANCE_DP] and their movement
     * vectors must be aligned (normalised dot product above
     * [SWIPE_PARALLEL_DOT]). The event is reported once per gesture.
     */
    private fun detectTwoFingerSwipe(ev: MotionEvent) {
        if (!twoFingerEnabled) {
            return
        }
        when (ev.actionMasked) {
            MotionEvent.ACTION_DOWN,
            MotionEvent.ACTION_POINTER_DOWN -> {
                if (ev.pointerCount == 2) {
                    startTwoFingerTracking(ev)
                }
            }

            MotionEvent.ACTION_MOVE -> {
                if (!twoFingerTracking || swipeEmitted || ev.pointerCount < 2) {
                    return
                }
                val index0 = ev.findPointerIndex(firstPointerId)
                val index1 = ev.findPointerIndex(secondPointerId)
                if (index0 < 0 || index1 < 0) {
                    return
                }

                val deltaX0 = ev.getX(index0) - startX0
                val deltaY0 = ev.getY(index0) - startY0
                val deltaX1 = ev.getX(index1) - startX1
                val deltaY1 = ev.getY(index1) - startY1

                val length0 = hypot(deltaX0, deltaY0)
                val length1 = hypot(deltaX1, deltaY1)
                val minDistance = SWIPE_DISTANCE_DP * resources.displayMetrics.density
                if (length0 < minDistance || length1 < minDistance) {
                    return
                }

                val dot = (deltaX0 * deltaX1 + deltaY0 * deltaY1) / (length0 * length1)
                if (dot > SWIPE_PARALLEL_DOT) {
                    swipeEmitted = true
                    emit("twoFingerSwipe")
                }
            }

            MotionEvent.ACTION_POINTER_UP -> {
                if (ev.pointerCount - 1 < 2) {
                    resetTwoFingerTracking()
                }
            }

            MotionEvent.ACTION_UP,
            MotionEvent.ACTION_CANCEL -> resetTwoFingerTracking()
        }
    }

    private fun startTwoFingerTracking(ev: MotionEvent) {
        firstPointerId = ev.getPointerId(0)
        secondPointerId = ev.getPointerId(1)
        startX0 = ev.getX(0)
        startY0 = ev.getY(0)
        startX1 = ev.getX(1)
        startY1 = ev.getY(1)
        twoFingerTracking = true
        swipeEmitted = false
    }

    private fun resetTwoFingerTracking() {
        twoFingerTracking = false
        swipeEmitted = false
        firstPointerId = -1
        secondPointerId = -1
    }
}
