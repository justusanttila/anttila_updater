package dev.anttila.anttila_updater

import android.content.Context
import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** The FileProvider that shares downloaded updates with the install screen. */
class UpdateFileProvider : FileProvider()

/**
 * Opens Android's install screen for a downloaded APK. Android shows the
 * "allow installs from this app" step itself when the user hasn't allowed
 * it yet, and restarts the app once the update is installed.
 */
class AnttilaUpdaterPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private var context: Context? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "dev.anttila.anttila_updater")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        context = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "installApk" -> {
                val context = context
                val path = call.argument<String>("path")
                if (context == null || path == null) {
                    result.error("unavailable", "No context or path", null)
                    return
                }
                try {
                    val uri = FileProvider.getUriForFile(
                        context,
                        "${context.packageName}.anttila_updater",
                        File(path),
                    )
                    val intent = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(uri, "application/vnd.android.package-archive")
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    context.startActivity(intent)
                    result.success(null)
                } catch (e: Exception) {
                    result.error("install_failed", e.message, null)
                }
            }
            else -> result.notImplemented()
        }
    }
}
