package wtf.openstrap.openstrap_edge

// TAKT (Feature 25, B1): Erinnerung im Skigebiet.
//
// Dart gibt die Talstationen der geladenen Gebiete herein
// (lib/takt/ski/remind/ski_remind.dart), die Play-Dienste bewachen sie. Bleibt
// das Handy ein paar Minuten an einer davon, kommt höchstens einmal am Tag eine
// Nachricht mit einem Knopf zum Starten, auch wenn Takt nicht läuft. Gemeldet
// wird nur, welche Station es war. Der Ort selbst wird weder gelesen noch
// gespeichert.

import android.Manifest
import android.annotation.SuppressLint
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.os.Build
import android.provider.Settings
import android.util.Log
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import com.google.android.gms.location.Geofence
import com.google.android.gms.location.GeofencingEvent
import com.google.android.gms.location.GeofencingRequest
import com.google.android.gms.location.LocationServices
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.time.LocalDate

object TaktSkiFence {
    private const val CHANNEL = "takt/ski_fence"
    private const val PREFS = "takt_ski_fence"
    private const val KEY_STATIONS = "stations"
    private const val KEY_BOOT = "boot"
    private const val KEY_DAY = "day"
    private const val TAG = "TaktSkiFence"
    private const val NOTIFICATION_CHANNEL = "takt_ski_remind"
    private const val NOTIFICATION_ID = 4225
    private const val EXTRA_TAP = "takt_ski_tap"

    /** So lange muss das Handy an der Station bleiben. Vorbeifahren zählt nicht. */
    private const val STAY_MS = 2 * 60 * 1000

    /** Angetippt, aber von Dart noch nicht abgeholt: "start" oder "open". */
    @Volatile
    private var tap: String? = null

    fun register(engine: FlutterEngine, context: Context) {
        val app = context.applicationContext
        armIfLost(app)
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "set" -> {
                    val stations = JSONArray()
                    for (s in call.argument<List<Map<String, Any>>>("stations").orEmpty()) {
                        stations.put(JSONObject(s))
                    }
                    prefs(app).edit().putString(KEY_STATIONS, stations.toString()).apply()
                    forget(app) { arm(app) { result.success(it) } }
                }
                "armed" -> result.success(armed(app))
                "clear" -> {
                    prefs(app).edit().clear().apply()
                    NotificationManagerCompat.from(app).cancel(NOTIFICATION_ID)
                    forget(app) { result.success(null) }
                }
                "done" -> {
                    prefs(app).edit().putString(KEY_DAY, LocalDate.now().toString()).apply()
                    NotificationManagerCompat.from(app).cancel(NOTIFICATION_ID)
                    result.success(null)
                }
                "askAlways" -> {
                    askAlways()
                    result.success(null)
                }
                "takeTap" -> {
                    result.success(tap)
                    tap = null
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Öffnet Androids Seite „Immer zulassen". Geht nur, solange Takt offen ist. */
    private fun askAlways() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        CompanionBridge.currentActivity?.let {
            ActivityCompat.requestPermissions(
                it, arrayOf(Manifest.permission.ACCESS_BACKGROUND_LOCATION), 4727
            )
        }
    }

    private fun prefs(ctx: Context): SharedPreferences =
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun stations(ctx: Context): JSONArray =
        try {
            JSONArray(prefs(ctx).getString(KEY_STATIONS, "[]"))
        } catch (_: Exception) {
            JSONArray()
        }

    /** Zählt jeden Neustart des Handys: Danach sind alle Orte vergessen. */
    private fun boots(ctx: Context): Int =
        Settings.Global.getInt(ctx.contentResolver, Settings.Global.BOOT_COUNT, 0)

    private fun armed(ctx: Context): Boolean = prefs(ctx).getInt(KEY_BOOT, -1) == boots(ctx)

    private fun client(ctx: Context) = LocationServices.getGeofencingClient(ctx)

    private fun pendingIntent(ctx: Context): PendingIntent {
        // MUTABLE: Die Play-Dienste hängen das Ergebnis an den Intent an.
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0)
        return PendingIntent.getBroadcast(ctx, 4725, Intent(ctx, TaktSkiFenceReceiver::class.java), flags)
    }

    private fun forget(ctx: Context, done: () -> Unit) {
        lost(ctx)
        try {
            client(ctx).removeGeofences(pendingIntent(ctx)).addOnCompleteListener { done() }
        } catch (e: Exception) {
            Log.w(TAG, "forget: $e")
            done()
        }
    }

    /** Die Play-Dienste haben die Orte verloren (Standort war aus). */
    fun lost(ctx: Context) {
        prefs(ctx).edit().remove(KEY_BOOT).apply()
    }

    /** Nach einem Neustart des Handys neu anmelden. Sonst passiert nichts. */
    fun armIfLost(ctx: Context) {
        if (!armed(ctx)) arm(ctx) {}
    }

    @SuppressLint("MissingPermission") // Ohne Erlaubnis sagen die Play-Dienste ab.
    private fun arm(ctx: Context, done: (Boolean) -> Unit) {
        val stations = stations(ctx)
        if (stations.length() == 0) {
            prefs(ctx).edit().putInt(KEY_BOOT, boots(ctx)).apply()
            return done(true)
        }
        try {
            val fences = (0 until stations.length()).map { i ->
                val s = stations.getJSONObject(i)
                Geofence.Builder()
                    .setRequestId("$i")
                    .setCircularRegion(s.getDouble("lat"), s.getDouble("lng"), s.getDouble("r").toFloat())
                    .setExpirationDuration(Geofence.NEVER_EXPIRE)
                    .setTransitionTypes(Geofence.GEOFENCE_TRANSITION_DWELL)
                    .setLoiteringDelay(STAY_MS)
                    .build()
            }
            val request = GeofencingRequest.Builder()
                .setInitialTrigger(GeofencingRequest.INITIAL_TRIGGER_DWELL)
                .addGeofences(fences)
                .build()
            client(ctx).addGeofences(request, pendingIntent(ctx))
                .addOnSuccessListener {
                    prefs(ctx).edit().putInt(KEY_BOOT, boots(ctx)).apply()
                    done(true)
                }
                .addOnFailureListener {
                    Log.w(TAG, "arm failed: $it")
                    done(false)
                }
        } catch (e: Exception) {
            Log.w(TAG, "arm: $e")
            done(false)
        }
    }

    /** Höchstens eine Nachricht am Tag, und keine, solange ein Weg aufgezeichnet wird. */
    @JvmStatic
    fun due(today: String, lastDay: String?, recording: Boolean): Boolean =
        !recording && lastDay != today

    fun arrived(ctx: Context, requestId: String?) {
        val today = LocalDate.now().toString()
        if (!due(today, prefs(ctx).getString(KEY_DAY, null), EdgeTrackingService.locationSessionActive)) return
        val stations = stations(ctx)
        val station = requestId?.toIntOrNull()?.let { stations.optJSONObject(it) } ?: return
        val nm = NotificationManagerCompat.from(ctx)
        if (!nm.areNotificationsEnabled()) return
        nm.createNotificationChannel(
            NotificationChannel(
                NOTIFICATION_CHANNEL,
                ctx.getString(R.string.takt_ski_remind_channel),
                NotificationManager.IMPORTANCE_HIGH,
            )
        )
        val notification = NotificationCompat.Builder(ctx, NOTIFICATION_CHANNEL)
            .setSmallIcon(android.R.drawable.ic_menu_mylocation)
            .setContentTitle(ctx.getString(R.string.takt_ski_remind_title))
            .setContentText(ctx.getString(R.string.takt_ski_remind_text, station.optString("name")))
            .setContentIntent(tapIntent(ctx, "open"))
            .addAction(0, ctx.getString(R.string.takt_ski_remind_start), tapIntent(ctx, "start"))
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .build()
        try {
            nm.notify(NOTIFICATION_ID, notification)
            prefs(ctx).edit().putString(KEY_DAY, today).apply()
        } catch (e: SecurityException) {
            Log.w(TAG, "notify: $e")
        }
    }

    private fun tapIntent(ctx: Context, what: String): PendingIntent {
        val intent = (ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)
            ?: Intent(ctx, MainActivity::class.java))
            .setAction("takt.ski.$what")
            .putExtra(EXTRA_TAP, what)
        return PendingIntent.getActivity(
            ctx, 4726, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    /**
     * Aus MainActivity: merkt sich, ob die Nachricht angetippt wurde. Dart holt es
     * beim nächsten Vorkommen ab ("takeTap"), egal ob die App gerade erst startet.
     * Ein Öffnen über „Zuletzt verwendet" bringt denselben Intent noch einmal und
     * zählt nicht.
     */
    fun noteTap(ctx: Context, intent: Intent?) {
        val what = intent?.getStringExtra(EXTRA_TAP) ?: return
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        intent.removeExtra(EXTRA_TAP)
        NotificationManagerCompat.from(ctx).cancel(NOTIFICATION_ID)
        tap = what
    }
}

class TaktSkiFenceReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext
        val event = GeofencingEvent.fromIntent(intent) ?: return
        if (event.hasError()) return TaktSkiFence.lost(app)
        if (event.geofenceTransition != Geofence.GEOFENCE_TRANSITION_DWELL) return
        TaktSkiFence.arrived(app, event.triggeringGeofences?.firstOrNull()?.requestId)
    }
}
