package wtf.openstrap.openstrap_edge

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.Log
import androidx.core.app.NotificationCompat
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.sin

/**
 * TAKT: Echter „Find My“-Suchalarm für Doppeltippen auf dem WHOOP-Band.
 *
 * - Spielt einen durchdringenden Find-My-Sonar-Ping-Loop direkt über
 *   `AudioAttributes.USAGE_ALARM` (umgeht Lautlos & Vibrieren und spielt
 *   auch bei verbundenen Bluetooth-Kopfhörern laut über den Handy-Lautsprecher).
 * - Fordert transienten Audio-Fokus an (pausiert laufende Musik/Podcasts).
 * - Dreht `STREAM_ALARM` temporär auf Maximum hoch und stellt beim Stoppen den
 *   vorherigen Pegel sauber wieder her.
 * - Vibriert dauerhaft im Alarm-Rhythmus (API 33+: `VibrationAttributes.USAGE_ALARM`).
 * - Zeigt eine Sperrbildschirm-Benachrichtigung mit entsperrfreiem
 *   „Gefunden · Stopp“-Button (auch Wegwischen stoppt den Alarm).
 * - Zweites Doppeltippen oder 60-Sekunden-Timeout stoppt alles zuverlässig.
 */
object TaktFindPhoneAlarm {
    private const val TAG = "TaktFindPhoneAlarm"
    const val ACTION_STOP = "wtf.openstrap.openstrap_edge.STOP_FIND_PHONE"
    private const val CHANNEL_ID = "takt_find_phone_alarm"
    private const val NOTIFICATION_ID = 4219
    private const val RING_TIMEOUT_MS = 60_000L
    private const val SAMPLE_RATE = 44_100

    private val lock = Any()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var stopRunnable: Runnable? = null
    private var audioTrack: AudioTrack? = null
    private var audioFocusRequest: AudioFocusRequest? = null
    private var activeVibrator: Vibrator? = null
    private var savedAlarmVolume: Int? = null
    private var savedAppContext: Context? = null

    @Volatile
    var isRinging: Boolean = false
        private set

    /** Toggle: startet den Suchalarm, oder stoppt ihn, falls er bereits läuft. */
    fun toggle(context: Context): Boolean {
        val app = context.applicationContext
        synchronized(lock) {
            if (isRinging) {
                stopLocked(app)
                return true
            }
            return startLocked(app)
        }
    }

    /** Stoppt den laufenden Suchalarm explizit (Notification, UI, Timeout). */
    fun stop(context: Context?) {
        val app = context?.applicationContext ?: savedAppContext
        synchronized(lock) {
            stopLocked(app)
        }
    }

    private fun startLocked(app: Context): Boolean {
        stopLocked(app)
        savedAppContext = app

        // 1. Fail-safe 60-Sekunden-Timeout ZUERST planen (kann nie ewig bimmeln).
        val timeout = Runnable { stop(app) }
        stopRunnable = timeout
        mainHandler.postDelayed(timeout, RING_TIMEOUT_MS)

        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()

        // 2. Transienten Audio-Fokus anfordern (pausiert/duckt Musik) & Alarm-Pegel anheben.
        val am = app.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        if (am != null) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                        .setAudioAttributes(attrs)
                        .build()
                    am.requestAudioFocus(req)
                    audioFocusRequest = req
                }
            } catch (e: Exception) {
                Log.w(TAG, "Audio focus request failed: $e")
            }

            try {
                val cur = am.getStreamVolume(AudioManager.STREAM_ALARM)
                val max = am.getStreamMaxVolume(AudioManager.STREAM_ALARM)
                if (max > 0 && cur < max) {
                    savedAlarmVolume = cur
                    am.setStreamVolume(AudioManager.STREAM_ALARM, max, 0)
                }
            } catch (e: Exception) {
                Log.w(TAG, "Could not raise alarm volume (DND?): $e")
                savedAlarmVolume = null
            }
        }

        // 3. Find-My-Sonar-Ping-PCM erzeugen und als Endlos-Loop auf USAGE_ALARM starten.
        val pcm = buildFindMySonarPcm()
        val byteLen = pcm.size * 2
        val format = AudioFormat.Builder()
            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
            .setSampleRate(SAMPLE_RATE)
            .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
            .build()

        var track: AudioTrack? = null
        try {
            val built = AudioTrack.Builder()
                .setAudioAttributes(attrs)
                .setAudioFormat(format)
                .setBufferSizeInBytes(byteLen)
                .setTransferMode(AudioTrack.MODE_STATIC)
                .build()
            track = built

            val written = built.write(pcm, 0, pcm.size)
            if (written <= 0) {
                Log.e(TAG, "AudioTrack write failed: $written")
                built.release()
                stopLocked(app)
                return false
            }
            val loopEnd = minOf(written, built.bufferSizeInFrames)
            val loopRes = built.setLoopPoints(0, loopEnd, -1)
            if (loopRes != AudioTrack.SUCCESS) {
                Log.e(TAG, "AudioTrack setLoopPoints failed: $loopRes (end=$loopEnd)")
                built.release()
                stopLocked(app)
                return false
            }
            built.setVolume(AudioTrack.getMaxVolume())
            built.play()
            audioTrack = built
            isRinging = true
        } catch (e: Exception) {
            Log.e(TAG, "AudioTrack start failed: $e")
            try {
                track?.release()
            } catch (_: Exception) {}
            stopLocked(app)
            return false
        }

        // 4. Durchgehendes starkes Alarm-Vibrationsmuster starten.
        startAlarmVibration(app)

        // 5. Sperrbildschirm-Benachrichtigung mit „Gefunden · Stopp“-Button zeigen.
        showStopNotification(app)
        Log.i(TAG, "Find-My alarm started (USAGE_ALARM, 60s timeout)")
        return true
    }

    private fun stopLocked(app: Context?) {
        stopRunnable?.let { mainHandler.removeCallbacks(it) }
        stopRunnable = null
        isRinging = false

        audioTrack?.let { t ->
            try {
                if (t.playState == AudioTrack.PLAYSTATE_PLAYING) {
                    t.pause()
                    t.flush()
                    t.stop()
                }
            } catch (_: Exception) {}
            try {
                t.release()
            } catch (_: Exception) {}
        }
        audioTrack = null

        val focusReq = audioFocusRequest
        audioFocusRequest = null
        if (focusReq != null && app != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                val am = app.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                am?.abandonAudioFocusRequest(focusReq)
            } catch (_: Exception) {}
        }

        activeVibrator?.let { v ->
            try {
                v.cancel()
            } catch (_: Exception) {}
        }
        activeVibrator = null

        val prevVol = savedAlarmVolume
        savedAlarmVolume = null
        if (prevVol != null && app != null) {
            try {
                val am = app.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                am?.setStreamVolume(AudioManager.STREAM_ALARM, prevVol, 0)
            } catch (_: Exception) {}
        }

        if (app != null) {
            try {
                val nm = app.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                nm?.cancel(NOTIFICATION_ID)
            } catch (_: Exception) {}
        }
    }

    @Suppress("DEPRECATION")
    private fun startAlarmVibration(app: Context) {
        try {
            val vibrator: Vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                (app.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
            } else {
                app.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
            }
            activeVibrator = vibrator
            val timings = longArrayOf(0, 450, 180, 450, 380)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                val effect = VibrationEffect.createWaveform(timings, 0)
                val vAttrs = VibrationAttributes.Builder()
                    .setUsage(VibrationAttributes.USAGE_ALARM)
                    .build()
                vibrator.vibrate(effect, vAttrs)
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val effect = VibrationEffect.createWaveform(timings, 0)
                val aAttrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .build()
                vibrator.vibrate(effect, aAttrs)
            } else {
                vibrator.vibrate(timings, 0)
            }
        } catch (e: Exception) {
            Log.w(TAG, "Alarm vibration failed: $e")
        }
    }

    private fun showStopNotification(app: Context) {
        try {
            val nm = app.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                ?: return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    "Handy suchen",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Stopp-Button, wenn das Handy über Band-Doppeltippen klingelt."
                    setSound(null, null)
                    enableVibration(false)
                    lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                }
                nm.createNotificationChannel(ch)
            }

            val stopIntent = Intent(app, TaktStopRingReceiver::class.java).apply {
                action = ACTION_STOP
            }
            val stopPi = PendingIntent.getBroadcast(
                app,
                NOTIFICATION_ID,
                stopIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            // Entsperrfreie Action für den Sperrbildschirm (Android 14–16).
            val stopAction = NotificationCompat.Action.Builder(
                0,
                "Gefunden · Stopp",
                stopPi
            ).setAuthenticationRequired(false).build()

            val notification = NotificationCompat.Builder(app, CHANNEL_ID)
                .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
                .setContentTitle("Handy suchen aktiv")
                .setContentText("„Gefunden · Stopp“ tippen oder wegwischen (oder erneut am Band doppeltippen)")
                .setPriority(NotificationCompat.PRIORITY_MAX)
                .setCategory(NotificationCompat.CATEGORY_ALARM)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setOngoing(true)
                .setAutoCancel(true)
                .setSilent(true)
                .setContentIntent(stopPi)
                .setDeleteIntent(stopPi)
                .addAction(stopAction)
                .build()

            nm.notify(NOTIFICATION_ID, notification)
        } catch (e: Exception) {
            Log.w(TAG, "Could not show Find-My stop notification: $e")
        }
    }

    /**
     * Synthetisiert eine 0,90-Sekunden-Schleife im Stil von Apple/Google „Find My“:
     * drei kurze, scharfe, harmonische Sonar-Pings (C7 -> E7 -> G7 + helle Obertöne),
     * die auch unter Kissen, Decken oder Jacken sofort durchdringen.
     */
    private fun buildFindMySonarPcm(): ShortArray {
        val totalSamples = (SAMPLE_RATE * 0.90).toInt()
        val out = ShortArray(totalSamples)
        val pulses = arrayOf(
            Triple(0.00, 0.14, 2093.0), // C7
            Triple(0.16, 0.14, 2637.0), // E7
            Triple(0.32, 0.24, 3136.0), // G7
        )
        for ((startSec, durSec, freq) in pulses) {
            val s0 = (startSec * SAMPLE_RATE).toInt()
            val len = (durSec * SAMPLE_RATE).toInt()
            val attackSamples = (0.004 * SAMPLE_RATE).toInt().coerceAtLeast(1)
            for (i in 0 until len) {
                val idx = s0 + i
                if (idx >= totalSamples) break
                val t = i.toDouble() / SAMPLE_RATE
                val attack = if (i < attackSamples) i.toDouble() / attackSamples else 1.0
                val decay = exp(-t * 9.5)
                val env = attack * decay
                val wave = 0.62 * sin(2.0 * PI * freq * t) +
                    0.26 * sin(2.0 * PI * (freq * 1.5) * t) +
                    0.12 * sin(2.0 * PI * (freq * 2.0) * t)
                val sample = (wave * env * 30_000.0).toInt()
                val mixed = (out[idx].toInt() + sample).coerceIn(-32_767, 32_767)
                out[idx] = mixed.toShort()
            }
        }
        return out
    }
}

/** Stoppt den Suchalarm per Klick oder Wegwischen der Sperrbildschirm-Benachrichtigung. */
class TaktStopRingReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action == TaktFindPhoneAlarm.ACTION_STOP) {
            TaktFindPhoneAlarm.stop(context)
        }
    }
}
