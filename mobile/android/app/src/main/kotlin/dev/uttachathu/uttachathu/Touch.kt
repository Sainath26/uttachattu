package dev.uttachathu.uttachathu

import android.content.Context
import android.media.AudioAttributes
import android.os.Build
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import androidx.annotation.RequiresApi

/** Plays the vibration patterns written in lib/haptics.dart. */
object Touch {
    /** Below this a motor without strength control would feel too strong, so it stays still. */
    private const val FAINT = 80

    /** A longer beat is meant as a push, not a click. */
    private const val LONGEST_CLICK = 34

    private fun vibrator(context: Context): Vibrator =
        if (Build.VERSION.SDK_INT >= 31) {
            context.getSystemService(VibratorManager::class.java).defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            context.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        }

    /** False when this phone cannot play patterns, so that Android's own signal is used instead. */
    @Suppress("DEPRECATION")
    fun play(context: Context, times: List<Int>, strengths: List<Int>): Boolean {
        val motor = vibrator(context)
        if (Build.VERSION.SDK_INT < 26 || !motor.hasVibrator()) return false
        // Touch feedback turned off in Android's settings stays off here too.
        if (Settings.System.getInt(context.contentResolver, Settings.System.HAPTIC_FEEDBACK_ENABLED, 1) == 0) return true
        val clicks = if (Build.VERSION.SDK_INT >= 30) clicks(motor, times, strengths) else null
        val levels = if (motor.hasAmplitudeControl()) strengths else strengths.map {
            if (it >= FAINT) VibrationEffect.DEFAULT_AMPLITUDE else 0
        }
        val effect = clicks ?: VibrationEffect.createWaveform(
            LongArray(times.size) { times[it].toLong() }, levels.toIntArray(), -1)
        if (Build.VERSION.SDK_INT >= 33) {
            motor.vibrate(effect, VibrationAttributes.createForUsage(VibrationAttributes.USAGE_TOUCH))
        } else {
            motor.vibrate(effect, AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION).build())
        }
        return true
    }

    /**
     * Separate short beats as the phone's own click, which is far crisper than switching the motor on
     * for the same time. Null for a pattern that swells, or when the phone has no such click.
     */
    @RequiresApi(30)
    private fun clicks(motor: Vibrator, times: List<Int>, strengths: List<Int>): VibrationEffect? {
        val click = VibrationEffect.Composition.PRIMITIVE_CLICK
        if (!motor.areAllPrimitivesSupported(click)) return null
        val length = if (Build.VERSION.SDK_INT >= 31) motor.getPrimitiveDurations(click)[0] else 12
        val composition = VibrationEffect.startComposition()
        var now = 0
        var free = 0 // when the last click ends
        var beating = false
        for ((time, strength) in times.zip(strengths)) {
            if (strength > 0) {
                if (beating || time > LONGEST_CLICK) return null
                composition.addPrimitive(click, strength / 255f, maxOf(0, now - free))
                free = maxOf(now, free) + length
            }
            beating = strength > 0
            now += time
        }
        return if (free > 0) composition.compose() else null
    }

    fun stop(context: Context) = vibrator(context).cancel()
}
