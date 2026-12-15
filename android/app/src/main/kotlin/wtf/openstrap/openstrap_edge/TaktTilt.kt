package wtf.openstrap.openstrap_edge

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel

/**
 * TAKT: Leichtgewichtiger Beschleunigungssensor-Stream für die
 * Batterie-Flüssigkeit im Heute-Ring. Registriert den Sensor nur, solange ein
 * Dart-Listener aktiv ist (kein Stromverbrauch im Hintergrund).
 */
object TaktTilt {
    private const val CHANNEL = "takt/tilt"

    fun register(engine: FlutterEngine, context: Context) {
        val app = context.applicationContext
        val main = Handler(Looper.getMainLooper())
        EventChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                private var listener: SensorEventListener? = null
                private var mgr: SensorManager? = null

                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    if (events == null) return
                    val sm = app.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
                    val acc = sm?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
                    if (sm == null || acc == null) return
                    mgr = sm
                    var lastSend = 0L
                    val l = object : SensorEventListener {
                        override fun onSensorChanged(event: SensorEvent) {
                            val now = System.currentTimeMillis()
                            if (now - lastSend < 24L) return // ~40 Hz cap
                            lastSend = now
                            val ax = event.values[0].toDouble()
                            val ay = event.values[1].toDouble()
                            main.post { events.success(listOf(ax, ay)) }
                        }

                        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
                    }
                    listener = l
                    sm.registerListener(l, acc, SensorManager.SENSOR_DELAY_GAME)
                }

                override fun onCancel(arguments: Any?) {
                    val l = listener
                    if (l != null) {
                        mgr?.unregisterListener(l)
                    }
                    listener = null
                    mgr = null
                }
            }
        )
    }
}
