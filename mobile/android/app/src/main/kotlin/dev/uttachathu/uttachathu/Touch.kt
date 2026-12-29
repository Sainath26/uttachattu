package dev.uttachathu.uttachathu

import android.content.Context
import android.media.AudioAttributes
import android.os.Build
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings

/** Plays the vibration patterns written in lib/haptics.dart. */
object Touch {
    /** Below this a motor without strength control would feel too strong, so it stays still. */
    private const val FAINT = 80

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
        val levels = if (motor.hasAmplitudeControl()) strengths else strengths.map {
            if (it >= FAINT) VibrationEffect.DEFAULT_AMPLITUDE else 0
        }
        val effect = VibrationEffect.createWaveform(
            LongArray(times.size) { times[it].toLong() }, levels.toIntArray(), -1)
        if (Build.VERSION.SDK_INT >= 33) {
            motor.vibrate(effect, VibrationAttributes.createForUsage(VibrationAttributes.USAGE_TOUCH))
        } else {
            motor.vibrate(effect, AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION).build())
        }
        return true
    }

    fun stop(context: Context) = vibrator(context).cancel()
}
