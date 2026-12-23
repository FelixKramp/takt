package wtf.openstrap.openstrap_edge

// TAKT (Feature 20): Live-Puls für den Startbildschirm „Pult".
//
// Pult bindet sich an TaktPulseService, solange seine Puls-Karte zu sehen ist,
// und meldet sich mit HELLO an. Ab dann reicht Takt jeden neuen Wert weiter
// (lib/takt/pult_pulse.dart → Kanal „state"). Schaut niemand zu, läuft nichts.
//
// Der Puls geht nur an Pult: geprüft werden Paketname UND Signatur des
// Absenders. Jede andere App bekommt keine Antwort.

import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Message
import android.os.Messenger
import android.os.RemoteException
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Alles läuft auf dem Hauptthread, darum ohne Sperren. */
object TaktPulse {
    private const val TAG = "TaktPulse"
    private const val CHANNEL = "takt/pulse"

    /** Absprache mit Pult (TaktPuls.java): anmelden, abmelden, Stand. */
    private const val HELLO = 1
    private const val BYE = 2
    private const val STATE = 10

    private const val PULT = "local.felix.pult"
    /** SHA-256 des Zertifikats, mit dem Pult signiert ist (öffentlicher Teil). */
    private const val PULT_CERT = "1a9b4beab63f4bcc14cdfc4b0f81921b2c1e98c0c772e4f917fb3c72ac0386c0"

    private var channel: MethodChannel? = null
    private val clients = LinkedHashMap<IBinder, Messenger>()

    fun register(engine: FlutterEngine) {
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "watching" -> result.success(clients.isNotEmpty())
                    "state" -> {
                        publish(call.arguments as? Map<*, *> ?: emptyMap<Any, Any>())
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    internal fun receive(context: Context, message: Message) {
        val client = message.replyTo ?: return
        when (message.what) {
            HELLO -> {
                if (!isPult(context, message.sendingUid)) {
                    Log.w(TAG, "refused: caller is not Pult")
                    return
                }
                clients[client.binder] = client
                watch(context, client)
            }
            BYE -> if (clients.remove(client.binder) != null && clients.isEmpty()) unwatch()
        }
    }

    /** Alle haben sich gelöst, auch ohne BYE (z. B. weil Pult beendet wurde). */
    internal fun clear() {
        if (clients.isEmpty()) return
        clients.clear()
        unwatch()
    }

    private fun watch(context: Context, client: Messenger) {
        val paired = KeepAliveWorker.hasPairedDevice(context)
        // Mit Band gehört der Aufzeichnungsdienst zu Takt; er startet auch Dart.
        val started = !paired || EdgeTrackingService.running ||
            EdgeTrackingService.startFromBackground(context, TAG)
        if (channel != null) channel?.invokeMethod("watch", true)
        else if (!paired || !started) send(client, lastKnown(context, if (paired) "notConnected" else "notPaired"))
        // Sonst startet Dart gerade und fragt selbst nach („watching").
    }

    private fun unwatch() {
        channel?.invokeMethod("watch", false)
    }

    /** Ohne laufendes Dart: der gemerkte letzte Puls (LastPulse in pulse_state.dart, „bpm|ms"). */
    private fun lastKnown(context: Context, reason: String): Bundle {
        val parts = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            .getString("flutter.takt.last_pulse", null)?.split('|').orEmpty()
        return bundle(parts.getOrNull(0)?.toIntOrNull(), parts.getOrNull(1)?.toLongOrNull(), false, reason, IntArray(0))
    }

    private fun publish(state: Map<*, *>) {
        val trace = (state["trace"] as? List<*>).orEmpty().mapNotNull { (it as? Number)?.toInt() }
        val data = bundle(
            (state["bpm"] as? Number)?.toInt(),
            (state["at"] as? Number)?.toLong(),
            state["live"] == true,
            state["reason"] as? String,
            trace.toIntArray(),
        )
        clients.values.toList().forEach { send(it, data) }
    }

    private fun bundle(bpm: Int?, at: Long?, live: Boolean, reason: String?, trace: IntArray) = Bundle().apply {
        putInt("bpm", bpm ?: 0)
        putLong("at", at ?: 0L)
        putBoolean("live", live)
        putString("reason", reason)
        putIntArray("trace", trace)
    }

    private fun send(client: Messenger, data: Bundle) {
        try {
            client.send(Message.obtain(null, STATE).apply { this.data = data })
        } catch (e: RemoteException) {
            clients.remove(client.binder)
            if (clients.isEmpty()) unwatch()
        }
    }

    private fun isPult(context: Context, uid: Int): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return false
        val pm = context.packageManager
        return pm.getPackagesForUid(uid)?.contains(PULT) == true &&
            pm.hasSigningCertificate(uid, unhex(PULT_CERT), PackageManager.CERT_INPUT_SHA256)
    }

    private fun unhex(hex: String) = hex.chunked(2).map { it.toInt(16).toByte() }.toByteArray()
}

class TaktPulseService : Service() {
    private val messenger by lazy {
        Messenger(Handler(Looper.getMainLooper()) { message ->
            TaktPulse.receive(applicationContext, message)
            true
        })
    }

    override fun onBind(intent: Intent?): IBinder = messenger.binder

    override fun onUnbind(intent: Intent?): Boolean {
        TaktPulse.clear()
        return false
    }
}
