package wtf.openstrap.openstrap_edge

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * TAKT (Feature 21): Stromsparender Handy-Sensor-Stream für Ski- & Snowboard-
 * Tracking (Beschleunigung, Gyroskop, Gravitation ~25 Hz, Barometer ~2 Hz).
 * Registriert Sensor-Listener ausschließlich solange Dart den EventChannel
 * abonniert hat (0 % Verbrauch außerhalb laufender Ski-Workouts).
 */
object TaktSkiSensors {
    private const val EVENT_CHANNEL = "takt/ski_sensors"
    private const val INFO_CHANNEL = "takt/ski_sensors_info"
    private const val EMIT_INTERVAL_MS = 40L // ~25 Hz

    fun register(engine: FlutterEngine, context: Context) {
        val app = context.applicationContext
        val main = Handler(Looper.getMainLooper())

        MethodChannel(engine.dartExecutor.binaryMessenger, INFO_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "capabilities" -> {
                        val sm = app.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
                        result.success(
                            mapOf(
                                "accel" to (sm?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) != null),
                                "gyro" to (sm?.getDefaultSensor(Sensor.TYPE_GYROSCOPE) != null),
                                "barometer" to (sm?.getDefaultSensor(Sensor.TYPE_PRESSURE) != null),
                            )
                        )
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(engine.dartExecutor.binaryMessenger, EVENT_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                private var listener: SensorEventListener? = null
                private var mgr: SensorManager? = null

                @Volatile
                private var active: Boolean = false

                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    // Doppeltes onListen ohne vorheriges onCancel darf keinen alten Listener leaken.
                    onCancel(null)
                    if (events == null) return
                    val sm = app.getSystemService(Context.SENSOR_SERVICE) as? SensorManager ?: return
                    val acc = sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
                    val gyro = sm.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
                    val grav = sm.getDefaultSensor(Sensor.TYPE_GRAVITY)
                    val baro = sm.getDefaultSensor(Sensor.TYPE_PRESSURE)
                    if (acc == null && gyro == null && baro == null) return

                    mgr = sm
                    active = true
                    var ax: Double? = null
                    var ay: Double? = null
                    var az: Double? = null
                    var gx: Double? = null
                    var gy: Double? = null
                    var gz: Double? = null
                    var gravX: Double? = null
                    var gravY: Double? = null
                    var gravZ: Double? = null
                    var pressureHpa: Double? = null
                    var lastSendMono = 0L

                    val l = object : SensorEventListener {
                        override fun onSensorChanged(event: SensorEvent) {
                            if (!active) return
                            when (event.sensor.type) {
                                Sensor.TYPE_ACCELEROMETER -> {
                                    ax = event.values[0].toDouble()
                                    ay = event.values[1].toDouble()
                                    az = event.values[2].toDouble()
                                }
                                Sensor.TYPE_GYROSCOPE -> {
                                    gx = event.values[0].toDouble()
                                    gy = event.values[1].toDouble()
                                    gz = event.values[2].toDouble()
                                }
                                Sensor.TYPE_GRAVITY -> {
                                    gravX = event.values[0].toDouble()
                                    gravY = event.values[1].toDouble()
                                    gravZ = event.values[2].toDouble()
                                }
                                Sensor.TYPE_PRESSURE -> {
                                    pressureHpa = event.values[0].toDouble()
                                }
                            }
                            val nowMono = SystemClock.elapsedRealtime()
                            if (nowMono - lastSendMono < EMIT_INTERVAL_MS) return
                            lastSendMono = nowMono
                            val packet = listOf<Any?>(
                                System.currentTimeMillis(),
                                ax, ay, az,
                                gx, gy, gz,
                                gravX, gravY, gravZ,
                                pressureHpa,
                            )
                            main.post {
                                if (!active) return@post
                                try {
                                    events.success(packet)
                                } catch (_: Exception) {}
                            }
                        }

                        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
                    }
                    listener = l
                    if (acc != null) sm.registerListener(l, acc, SensorManager.SENSOR_DELAY_GAME)
                    if (gyro != null) sm.registerListener(l, gyro, SensorManager.SENSOR_DELAY_GAME)
                    if (grav != null) sm.registerListener(l, grav, SensorManager.SENSOR_DELAY_GAME)
                    if (baro != null) sm.registerListener(l, baro, SensorManager.SENSOR_DELAY_NORMAL)
                }

                override fun onCancel(arguments: Any?) {
                    active = false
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
