package wtf.openstrap.openstrap_edge

import android.content.pm.ServiceInfo
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Feature 25, A4: recording a route does not hang on the Bluetooth permission. */
class TaktRouteServiceTypesTest {
    private val bt = ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
    private val loc = ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
    private val fine = "android.permission.ACCESS_FINE_LOCATION"
    private val connect = "android.permission.BLUETOOTH_CONNECT"

    private fun types(route: Boolean, vararg granted: String) =
        EdgeTrackingService.serviceTypes(36, route) { it in granted }

    @Test
    fun a4RouteRunsOnLocationAloneWithoutBluetooth() {
        assertEquals(loc, types(true, fine))
    }

    @Test
    fun a4RouteAndBandClaimBoth() {
        assertEquals(bt or loc, types(true, fine, connect))
    }

    @Test
    fun withoutARouteLocationIsNeverClaimed() {
        assertEquals(bt, types(false, fine, connect))
        assertNull(types(false, fine))
    }

    @Test
    fun aRouteWithoutLocationPermissionKeepsTheBand() {
        assertEquals(bt, types(true, connect))
        assertNull(types(true))
    }
}
