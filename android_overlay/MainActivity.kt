package app.syncy.syncy

import android.app.WallpaperManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayInputStream

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "syncy/wallpaper")
            .setMethodCallHandler { call, result ->
                if (call.method != "set") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val bytes = call.argument<ByteArray>("bytes")
                val target = call.argument<Int>("target") ?: 0
                if (bytes == null) {
                    result.error("bad_args", "No image data", null)
                    return@setMethodCallHandler
                }
                val ctx = applicationContext
                Thread {
                    try {
                        val flags = when (target) {
                            1 -> WallpaperManager.FLAG_SYSTEM
                            2 -> WallpaperManager.FLAG_LOCK
                            else -> WallpaperManager.FLAG_SYSTEM or WallpaperManager.FLAG_LOCK
                        }
                        WallpaperManager.getInstance(ctx)
                            .setStream(ByteArrayInputStream(bytes), null, true, flags)
                        runOnUiThread { result.success(null) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("failed", e.message, null) }
                    }
                }.start()
            }
    }
}
