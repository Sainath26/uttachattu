package dev.uttachathu.uttachathu

import android.Manifest
import android.app.NotificationManager
import android.content.ClipData
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterActivityLaunchConfigs.BackgroundMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import org.json.JSONObject

/** Lets the app chosen on the share screen read the shared picture, and nothing else. */
class SharedFiles : FileProvider()

open class MainActivity : FlutterActivity() {
    private val sharedFolder get() = File(cacheDir, "shared")
    private var waiting: MethodChannel.Result? = null

    override fun getBackgroundMode(): BackgroundMode = BackgroundMode.transparent

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        sharedFolder.deleteRecursively() // the picture shared last time
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "uttachathu/host")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openSettings" -> {
                        startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.fromParts("package", packageName, null)))
                        result.success(null)
                    }
                    "androidVersion" -> result.success(Build.VERSION.SDK_INT)
                    "vibrate" -> result.success(
                        Touch.play(this, call.argument("times")!!, call.argument("strengths")!!))
                    "stopVibration" -> {
                        Touch.stop(this)
                        result.success(null)
                    }
                    "allowNotifications" -> allowNotifications(result)
                    "addReminder" -> {
                        Reminders.add(this, JSONObject()
                            .put("id", call.argument<Int>("id"))
                            .put("title", call.argument<String>("title"))
                            .put("body", call.argument<String>("body"))
                            .put("at", call.argument<Number>("at")!!.toLong()))
                        result.success(null)
                    }
                    "removeReminder" -> {
                        Reminders.remove(this, call.argument<Int>("id")!!)
                        result.success(null)
                    }
                    "reminders" -> result.success(Reminders.all(this).map {
                        mapOf("id" to it.getInt("id"), "title" to it.getString("title"),
                            "body" to it.getString("body"), "at" to it.getLong("at"))
                    })
                    "shareImage" -> shareImage(call, result)
                    "powerButton" -> result.success(QuickAccess.openAssistantSettings(this))
                    "addWidget" -> result.success(QuickAccess.addWidget(this))
                    "addTile" -> result.success(QuickAccess.addTile(this))
                    else -> result.notImplemented()
                }
            }
    }

    private fun notificationsOn() =
        getSystemService(NotificationManager::class.java).areNotificationsEnabled()

    private fun allowNotifications(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 33 || waiting != null ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
            result.success(notificationsOn())
            return
        }
        waiting = result
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), ASK_NOTIFICATIONS)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == ASK_NOTIFICATIONS) {
            waiting?.success(notificationsOn())
            waiting = null
        }
    }

    private fun shareImage(call: MethodCall, result: MethodChannel.Result) {
        try {
            sharedFolder.mkdirs()
            val file = File(sharedFolder, "uttachathu.png")
            file.writeBytes(call.argument<ByteArray>("png")!!)
            val uri = FileProvider.getUriForFile(this, "$packageName.shared", file)
            val send = Intent(Intent.ACTION_SEND)
                .setType("image/png")
                .putExtra(Intent.EXTRA_STREAM, uri)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            send.clipData = ClipData.newRawUri(null, uri) // also grants reading, and shows a preview
            startActivity(Intent.createChooser(send, null))
            result.success(null)
        } catch (error: Exception) {
            result.error("share_failed", error.javaClass.simpleName, null)
        }
    }

    private companion object {
        const val ASK_NOTIFICATIONS = 4107
    }
}
