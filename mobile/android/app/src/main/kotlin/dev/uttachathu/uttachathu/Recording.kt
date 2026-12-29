package dev.uttachathu.uttachathu

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import java.io.File
import java.io.RandomAccessFile
import java.util.Locale

/**
 * One walk, run or ride. Every place is written to a file in the app's own folder at once, so that
 * nothing is lost if Android stops the app. The app reads the file and does all the sums. The lines
 * are described in lib/track.dart. All calls are on the main thread.
 */
object Recording {
    const val NONE = "none"
    const val RUNNING = "recording"
    const val PAUSED = "paused"
    const val STOPPED = "stopped"

    private var active: String? = null
    private var watching = false
    private var listening = false
    private var last: Location? = null
    private var wall = System.currentTimeMillis()
    private var elapsed = SystemClock.elapsedRealtime()
    private var since = 0L // places from before this are left out

    private fun file(context: Context) = File(context.filesDir, "recording.txt")

    fun state(context: Context) = active ?: if (file(context).exists()) STOPPED else NONE

    /** Follows the time since the start, so that changing the phone's clock moves nothing. */
    private fun time(at: Long = SystemClock.elapsedRealtime()) = wall + (at - elapsed)

    private fun setClock() {
        wall = System.currentTimeMillis()
        elapsed = SystemClock.elapsedRealtime()
        since = elapsed
    }

    private fun write(context: Context, line: String) = file(context).appendText(line + "\n")

    fun start(context: Context, kind: String, title: String, text: String) {
        check(state(context) == NONE) { "A recording exists" }
        setClock()
        write(context, "h,$wall,$kind")
        active = RUNNING
        begin(context, title, text)
    }

    /** Goes on with a recording that Android or a restart cut short. The gap counts as a pause. */
    fun reopen(context: Context, title: String, text: String) {
        check(state(context) == STOPPED) { "Nothing to go on with" }
        val end = file(context).readLines().mapNotNull { it.split(",").getOrNull(1)?.toLongOrNull() }.lastOrNull()
        setClock()
        write(context, "\ns,${end ?: wall}\nr,$wall")
        active = RUNNING
        begin(context, title, text)
    }

    private fun begin(context: Context, title: String, text: String) {
        val intent = Intent(context, RecordService::class.java).putExtra("title", title).putExtra("text", text)
        try {
            if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent) else context.startService(intent)
        } catch (error: RuntimeException) {
            active = null
            throw error
        }
        listen(context)
    }

    fun pause(context: Context) {
        if (active != RUNNING) return
        write(context, "s,${time()}")
        active = PAUSED
        listen(context)
        RecordService.now?.rest(true)
    }

    fun resume(context: Context) {
        if (active != PAUSED) return
        since = SystemClock.elapsedRealtime()
        write(context, "r,${time()}")
        active = RUNNING
        listen(context)
        RecordService.now?.rest(false)
    }

    /** Ends it. The file stays until the app has saved it. */
    fun stop(context: Context) {
        if (active == RUNNING) write(context, "s,${time()}")
        active = null
        listen(context)
        context.stopService(Intent(context, RecordService::class.java))
    }

    fun discard(context: Context) {
        stop(context)
        file(context).delete()
    }

    /** Looks for satellites while the start screen is open, without writing anything. */
    fun watch(context: Context, on: Boolean) {
        watching = on
        listen(context)
    }

    fun read(context: Context, from: Int): Map<String, Any?> {
        val file = file(context)
        val bytes = if (!file.exists()) ByteArray(0) else RandomAccessFile(file, "r").use {
            val start = minOf(from.toLong(), it.length())
            it.seek(start)
            ByteArray((it.length() - start).toInt()).also(it::readFully)
        }
        val fresh = last?.takeIf {
            SystemClock.elapsedRealtimeNanos() - it.elapsedRealtimeNanos < 10_000_000_000L
        }
        return mapOf(
            "state" to state(context), "text" to String(bytes, Charsets.US_ASCII), "now" to time(),
            "accuracy" to fresh?.accuracy?.toDouble(), "lat" to fresh?.latitude, "lon" to fresh?.longitude)
    }

    private lateinit var app: Context

    private val listener = object : LocationListener {
        override fun onLocationChanged(location: Location) {
            last = location
            val at = location.elapsedRealtimeNanos / 1_000_000
            if (active != RUNNING || at < since) return
            val height = if (location.hasAltitude()) String.format(Locale.US, "%.1f", location.altitude) else ""
            write(app, String.format(Locale.US, "p,%d,%.6f,%.6f,%s,%.1f",
                time(at), location.latitude, location.longitude, height,
                if (location.hasAccuracy()) location.accuracy else 99f))
        }

        // Android before 11 calls these, and stops the app when they are missing.
        @Deprecated("Deprecated in Java")
        override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) = Unit
        override fun onProviderEnabled(provider: String) = Unit
        override fun onProviderDisabled(provider: String) = Unit
    }

    /** Asks for places only while they are needed, because GPS uses a lot of battery. */
    @SuppressLint("MissingPermission")
    private fun listen(context: Context) {
        app = context.applicationContext
        val wanted = watching || active == RUNNING
        if (wanted == listening) return
        val manager = app.getSystemService(LocationManager::class.java)
        try {
            if (wanted) {
                manager.requestLocationUpdates(LocationManager.GPS_PROVIDER, 1000L, 0f, listener, Looper.getMainLooper())
            } else {
                manager.removeUpdates(listener)
            }
            listening = wanted
        } catch (error: SecurityException) {
            Log.w("Recording", "Location is not allowed")
        } catch (error: IllegalArgumentException) {
            Log.w("Recording", "This phone has no GPS")
        }
    }

    /** Android ended the service by itself. */
    fun cutShort(context: Context) {
        if (active == null) return
        active = null
        listen(context)
    }
}

/** Keeps a recording going with the screen off, and says so in a notification. */
class RecordService : Service() {
    private var awake: PowerManager.WakeLock? = null
    private var title = ""
    private var text = ""

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        title = intent?.getStringExtra("title") ?: "Uttachathu"
        text = intent?.getStringExtra("text") ?: ""
        try {
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(ID, notice(), ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
            } else {
                startForeground(ID, notice())
            }
        } catch (error: RuntimeException) {
            Log.w("Recording", "Could not start: ${error.javaClass.simpleName}")
            Recording.cutShort(this)
            stopSelf()
            return START_NOT_STICKY
        }
        now = this
        rest(false)
        return START_NOT_STICKY
    }

    /** The phone may sleep during a pause. */
    @SuppressLint("WakelockTimeout")
    fun rest(on: Boolean) {
        if (on) {
            awake?.release()
            awake = null
        } else if (awake == null) {
            awake = getSystemService(PowerManager::class.java)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "uttachathu:recording").apply { acquire() }
        }
    }

    @Suppress("DEPRECATION")
    private fun notice(): Notification {
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL, title, NotificationManager.IMPORTANCE_LOW))
            Notification.Builder(this, CHANNEL)
        } else {
            Notification.Builder(this)
        }
        val open = PendingIntent.getActivity(
            this, 1, packageManager.getLaunchIntentForPackage(packageName),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        if (Build.VERSION.SDK_INT >= 31) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        return builder
            .setSmallIcon(R.drawable.ic_scan_tile)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(open)
            .setOngoing(true)
            .build()
    }

    override fun onDestroy() {
        now = null
        rest(true)
        Recording.cutShort(this)
        super.onDestroy()
    }

    companion object {
        private const val ID = 4201
        private const val CHANNEL = "recording"
        var now: RecordService? = null
    }
}
