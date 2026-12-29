package dev.uttachathu.uttachathu

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.content.ClipData
import android.content.Intent
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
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
    private var waitingForPlace: MethodChannel.Result? = null
    private var waitingForFile: MethodChannel.Result? = null
    private var toSave: ByteArray? = null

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
                    "location" -> location(call.argument<Boolean>("ask")!!, result)
                    "openLocation" -> {
                        startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
                        result.success(null)
                    }
                    "recordWatch" -> {
                        Recording.watch(this, call.argument<Boolean>("on")!!)
                        result.success(null)
                    }
                    "recordStart", "recordReopen" -> try {
                        val title = call.argument<String>("title")!!
                        val text = call.argument<String>("text")!!
                        if (call.method == "recordStart") {
                            Recording.start(this, call.argument<String>("kind")!!, title, text)
                        } else {
                            Recording.reopen(this, title, text)
                        }
                        result.success(null)
                    } catch (error: RuntimeException) {
                        result.error("record_failed", error.javaClass.simpleName, null)
                    }
                    "recordPause" -> {
                        Recording.pause(this)
                        result.success(null)
                    }
                    "recordResume" -> {
                        Recording.resume(this)
                        result.success(null)
                    }
                    "recordStop" -> {
                        Recording.stop(this)
                        result.success(null)
                    }
                    "recordDiscard" -> {
                        Recording.discard(this)
                        result.success(null)
                    }
                    "recordRead" -> result.success(Recording.read(this, call.argument<Int>("from")!!))
                    "saveFile" -> pickFile(result, Intent(Intent.ACTION_CREATE_DOCUMENT)
                        .setType("application/json")
                        .putExtra(Intent.EXTRA_TITLE, call.argument<String>("name")), call.argument("bytes"))
                    "openFile" -> pickFile(result, Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*"), null)
                    else -> result.notImplemented()
                }
            }
    }

    /** precise, approximate, denied, or off when location is switched off for the whole phone. */
    private fun place(): String = when {
        checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ->
            if (getSystemService(LocationManager::class.java)
                    .isProviderEnabled(LocationManager.GPS_PROVIDER)) "precise" else "off"
        checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED -> "approximate"
        else -> "denied"
    }

    private fun location(ask: Boolean, result: MethodChannel.Result) {
        if (!ask || waitingForPlace != null || place() == "precise" || place() == "off") {
            result.success(place())
            return
        }
        waitingForPlace = result
        requestPermissions(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.ACCESS_COARSE_LOCATION), ASK_LOCATION)
    }

    /** Android's own file screen, so the app needs no access to the phone's files. */
    @Suppress("DEPRECATION")
    private fun pickFile(result: MethodChannel.Result, intent: Intent, bytes: ByteArray?) {
        if (waitingForFile != null) {
            result.error("busy", null, null)
            return
        }
        try {
            startActivityForResult(intent.addCategory(Intent.CATEGORY_OPENABLE), if (bytes == null) OPEN_FILE else SAVE_FILE)
            toSave = bytes
            waitingForFile = result
        } catch (error: Exception) {
            result.error("file_failed", error.javaClass.simpleName, null)
        }
    }

    @Deprecated("Deprecated in Java")
    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != SAVE_FILE && requestCode != OPEN_FILE) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = waitingForFile
        val bytes = toSave
        waitingForFile = null
        toSave = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result?.success(null)
            return
        }
        val screen = Handler(Looper.getMainLooper())
        Thread {
            try {
                val found: Any = if (requestCode == SAVE_FILE) {
                    contentResolver.openOutputStream(uri, "wt")!!.use { it.write(bytes) }
                    true
                } else {
                    contentResolver.openInputStream(uri)!!.use { it.readBytes() }
                }
                screen.post { result?.success(found) }
            } catch (error: Exception) {
                screen.post { result?.error("file_failed", error.javaClass.simpleName, null) }
            }
        }.start()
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
        if (requestCode == ASK_LOCATION) {
            waitingForPlace?.success(place())
            waitingForPlace = null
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
        const val ASK_LOCATION = 4108
        const val SAVE_FILE = 4109
        const val OPEN_FILE = 4110
    }
}
