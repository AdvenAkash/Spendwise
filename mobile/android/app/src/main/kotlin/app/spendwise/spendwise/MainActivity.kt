package app.spendwise.spendwise

import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val prefs = getSharedPreferences("updates", MODE_PRIVATE)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "spendwise/updates")
            .setMethodCallHandler { call, result ->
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
                    "open" -> {
                        val tag = call.arguments as String
                        if (!Regex("v?[0-9]+[.][0-9]+[.][0-9]+").matches(tag)) {
                            result.error("invalid", "Invalid release", null)
                        } else {
                            val url = "https://github.com/AdvenAkash/Spendwise/releases/download/" +
                                "$tag/Spendwise-Release-universal.apk"
                            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
