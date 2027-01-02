package app.spendwise.spendwise

import android.os.Build
import android.os.Bundle
import android.view.ViewGroup
import android.view.ViewTreeObserver
import android.view.WindowManager
import android.widget.Button
import android.widget.FrameLayout
import android.widget.TextView
import androidx.core.view.WindowCompat
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private val privacy by lazy { getSharedPreferences("privacy", MODE_PRIVATE) }
    private val locked get() = privacy.getBoolean("lock", false)
    private val secure get() = privacy.getBoolean("screens", false)
    private val methods = BiometricManager.Authenticators.BIOMETRIC_WEAK or
        BiometricManager.Authenticators.DEVICE_CREDENTIAL
    private var shield: FrameLayout? = null
    private var lightStatusBar = false
    // Flutter may apply its first system bar style after the native cover appears.
    private val lockContrast = ViewTreeObserver.OnPreDrawListener {
        val bars = WindowCompat.getInsetsController(window, window.decorView)
        if (bars.isAppearanceLightStatusBars) {
            lightStatusBar = true
            bars.isAppearanceLightStatusBars = false
        }
        true
    }
    private var pending: ((Boolean) -> Unit)? = null
    private lateinit var prompt: BiometricPrompt

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        if (Build.VERSION.SDK_INT >= 33) setRecentsScreenshotEnabled(false)
        prompt = BiometricPrompt(this, ContextCompat.getMainExecutor(this),
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                    finishPrompt(true)
                }
                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                    finishPrompt(false)
                }
            })
        if (locked) cover()
    }

    private fun finishPrompt(success: Boolean) {
        val callback = pending
        pending = null
        callback?.invoke(success)
    }

    private fun authenticate(done: (Boolean) -> Unit) {
        if (pending != null || BiometricManager.from(this).canAuthenticate(methods) !=
            BiometricManager.BIOMETRIC_SUCCESS) {
            done(false)
            return
        }
        pending = done
        prompt.authenticate(BiometricPrompt.PromptInfo.Builder()
            .setTitle("Unlock Spendwise")
            .setAllowedAuthenticators(methods).build())
    }

    private val timer = android.os.Handler(android.os.Looper.getMainLooper())
    private val timeout = Runnable { if (locked) cover() }

    private fun resetTimeout() {
        timer.removeCallbacks(timeout)
        if (locked && shield == null) timer.postDelayed(timeout, 120000L)
    }

    override fun onUserInteraction() {
        super.onUserInteraction()
        resetTimeout()
    }

    private fun cover() {
        if (shield != null) return
        val content = findViewById<ViewGroup>(android.R.id.content)
        val panel = layoutInflater.inflate(R.layout.app_lock, content, false) as FrameLayout
        panel.findViewById<Button>(R.id.unlock).setOnClickListener { unlock() }
        val bars = WindowCompat.getInsetsController(window, window.decorView)
        lightStatusBar = bars.isAppearanceLightStatusBars
        bars.isAppearanceLightStatusBars = false
        shield = panel
        for (i in 0 until content.childCount) {
            content.getChildAt(i).importantForAccessibility =
                android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
        }
        content.addView(panel, FrameLayout.LayoutParams(-1, -1))
        panel.viewTreeObserver.addOnPreDrawListener(lockContrast)
        panel.requestFocus()
    }

    private fun unlock() {
        if (pending != null) return
        authenticate { ok ->
            if (ok) reveal()
            else shield?.findViewById<TextView>(R.id.lock_hint)?.setText(R.string.lock_retry)
        }
    }

    private fun reveal() {
        val content = findViewById<ViewGroup>(android.R.id.content)
        shield?.let {
            it.viewTreeObserver.removeOnPreDrawListener(lockContrast)
            content.removeView(it)
            WindowCompat.getInsetsController(window, window.decorView)
                .isAppearanceLightStatusBars = lightStatusBar
        }
        shield = null
        resetTimeout()
        for (i in 0 until content.childCount) {
            content.getChildAt(i).importantForAccessibility =
                android.view.View.IMPORTANT_FOR_ACCESSIBILITY_AUTO
        }
    }
    override fun onPause() {
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        if (locked) cover()
        timer.removeCallbacks(timeout)
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        resetTimeout()
        if (!secure) window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        PaymentListener.bind(this, messenger)
        val display = getSharedPreferences("display", MODE_PRIVATE)
        MethodChannel(messenger, "spendwise/display").setMethodCallHandler { call, result ->
            when (call.method) {
                "read" -> result.success(display.getStringSet("options", null)?.toList())
                "summary" -> {
                    SummaryWidget.publish(this, call.arguments as Map<*, *>)
                    result.success(null)
                }
                "save" -> {
                    val options = call.arguments as List<*>
                    display.edit().putStringSet("options", options.filterIsInstance<String>().toSet()).apply()
                    SummaryWidget.refresh(this)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(messenger, "spendwise/privacy").setMethodCallHandler { call, result ->
            when (call.method) {
                "settings" -> result.success(mapOf("lock" to locked, "screens" to secure))
                "lock" -> authenticate { ok ->
                    if (ok) privacy.edit().putBoolean("lock", call.arguments as Boolean).apply()
                    if (ok) {
                        SummaryWidget.refresh(this)
                        reveal()
                    }
                    result.success(ok)
                }
                "screens" -> {
                    privacy.edit().putBoolean("screens", call.arguments as Boolean).apply()
                    SummaryWidget.refresh(this)
                    if (secure) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        val prefs = getSharedPreferences("updates", MODE_PRIVATE)
        MethodChannel(messenger, "spendwise/updates").setMethodCallHandler { call, result ->
            when (call.method) {
                "read" -> result.success(prefs.all + mapOf(
                    "version" to packageManager.getPackageInfo(packageName, 0).versionName
                ))
                "save" -> {
                    val edit = prefs.edit()
                    for (key in listOf("last", "skip", "later", "until")) {
                        call.argument<String>(key)?.let { edit.putString(key, it) }
                    }
                    edit.apply()
                    result.success(null)
                }
                "verify" -> {
                    val file = java.io.File(cacheDir, "spendwise-update.apk")
                    Thread {
                        val valid = runCatching {
                            val pm = packageManager
                            val current = pm.getPackageInfo(packageName, android.content.pm.PackageManager.GET_SIGNATURES)
                            val next = pm.getPackageArchiveInfo(file.path, android.content.pm.PackageManager.GET_SIGNATURES)
                            next != null && next.packageName == packageName &&
                                next.versionName == call.arguments && next.versionCode > current.versionCode &&
                                !current.signatures.isNullOrEmpty() &&
                                current.signatures.contentEquals(next.signatures)
                        }.getOrDefault(false)
                        runOnUiThread { result.success(valid) }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }
    }
}
