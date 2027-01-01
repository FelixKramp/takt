package wtf.openstrap.openstrap_edge

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Feature 25, B1: one reminder a day, and none while a route is being recorded. */
class TaktSkiFenceTest {
    @Test
    fun b1FirstArrivalOfTheDayReminds() {
        assertTrue(TaktSkiFence.due("2027-01-02", null, recording = false))
        assertTrue(TaktSkiFence.due("2027-01-02", "2027-01-01", recording = false))
    }

    @Test
    fun b1SecondArrivalOfTheDayStaysQuiet() {
        assertFalse(TaktSkiFence.due("2027-01-02", "2027-01-02", recording = false))
    }

    @Test
    fun b1NoReminderWhileRecording() {
        assertFalse(TaktSkiFence.due("2027-01-02", null, recording = true))
    }
}
