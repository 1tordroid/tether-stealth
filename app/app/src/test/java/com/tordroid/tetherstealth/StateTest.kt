package com.tordroid.tetherstealth

import java.time.LocalDate
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class StateTest {
    private val good = "✅ Working | TTL\ndisabled=0\nttl_active=1\nwarp=on\nwarp_enabled=1\nkill_switch=0\nnet_verified=1\nwatchdog=ok"
    private fun st(vararg change: Pair<String, String>) = State.of(State.parse(good) + change)

    @Test fun states() {
        assertEquals(State.UNKNOWN, State.of(State.parse("")))
        assertEquals(State.WORKING, st())
        assertEquals(State.WORKING, st("warp" to "off", "warp_enabled" to "0"))
        assertEquals(State.STARTING, st("warp" to "off"))
        assertEquals(State.WARP_DOWN, st("warp" to "off", "warp_retry" to "1"))
        assertEquals(State.BLOCKED, st("warp" to "off", "warp_retry" to "1", "kill_switch" to "1"))
        assertEquals(State.BLOCKED, st("warp" to "off", "warp_enabled" to "0", "kill_switch" to "1"))
        assertEquals(State.IDLE, st("warp" to "off", "kill_switch" to "1", "watchdog" to "idle"))
        assertEquals(State.ROLLED_BACK, st("watchdog" to "full_rollback"))
        assertEquals(State.RESTART, st("ttl_active" to "0", "watchdog" to "restart_needed"))
        assertEquals(State.DISABLED, st("disabled" to "1"))
    }

    @Test fun oneAlertPerProblem() {
        assertEquals(Alert.SHOW, State.alert(null, State.WARP_DOWN))
        assertEquals(Alert.KEEP, State.alert(State.WARP_DOWN, State.STARTING))
        assertEquals(Alert.KEEP, State.alert(State.WARP_DOWN, State.WARP_DOWN))
        assertEquals(Alert.SHOW, State.alert(State.WARP_DOWN, State.BLOCKED))
        assertEquals(Alert.CLEAR, State.alert(State.WARP_DOWN, State.WORKING))
    }

    @Test fun billCycle() {
        assertEquals(LocalDate.of(2026, 12, 15), Cycle.start(LocalDate.of(2026, 12, 30), 15))
        assertEquals(LocalDate.of(2026, 12, 15), Cycle.start(LocalDate.of(2027, 1, 14), 15))
        assertEquals(LocalDate.of(2027, 2, 28), Cycle.start(LocalDate.of(2027, 3, 1), 31))
        assertEquals(0, Cycle.step(239_000_000_000, 300))
        assertEquals(80, Cycle.step(240_000_000_000, 300))
        assertEquals(95, Cycle.step(285_000_000_000, 300))
    }

    @Test fun carrierLimits() {
        assertEquals(0, Cycle.step(900_000_000_000, 0))
        val file = java.io.File("src/main/assets/carriers.txt").readText()
        val plans = Plans.parse(file)
        assertEquals("every line of our own list is valid", file.lines().count { it.isNotBlank() && !it.startsWith("#") }, plans.size)
        assertEquals(emptyList<Plan>(), Plans.parse("<html>404</html>\n\n1|x|0|m|official|https://a|d|\n1|x|5|m|official|http://a|d|\nx|x|5|m|official|https://a|d|"))
        val p = Plans.parse("7|Unlimited|300|month|official|https://a|2026-12-30|")
        assertEquals(Hint.KNOWN, Plans.hint(0, 0, "", 7, p))
        assertEquals(Hint.NONE, Plans.hint(0, 0, "", 8, p))
        assertEquals(Hint.NONE, Plans.hint(300, 7, "Unlimited", 7, p))
        assertEquals(Hint.CHANGED, Plans.hint(200, 7, "Unlimited", 7, p))
        assertEquals(Hint.NONE, Plans.hint(200, 7, "", 7, p))
        assertEquals(Hint.OTHER_SIM, Plans.hint(300, 7, "Unlimited", 8, p))
        assertEquals(Hint.NONE, Plans.hint(300, 7, "Unlimited", -1, p))
    }

    @Test fun onlySignedUpdates() {
        val pair = java.security.KeyPairGenerator.getInstance("RSA").apply { initialize(2048) }.generateKeyPair()
        val sig = java.security.Signature.getInstance("SHA256withRSA").run { initSign(pair.private); update("tether-stealth 14100 abc".toByteArray()); java.util.Base64.getEncoder().encodeToString(sign()) }
        assertTrue(Update.genuine(pair.public, 14100, "abc", sig))
        assertFalse("other file", Update.genuine(pair.public, 14100, "abd", sig))
        assertFalse("old release under a new number", Update.genuine(pair.public, 14200, "abc", sig))
        assertFalse("no signature", Update.genuine(pair.public, 14100, "abc", ""))
        assertFalse("not Base64", Update.genuine(pair.public, 14100, "abc", "%%"))
    }

    @Test fun routeTellsTheTruth() {
        val auto = mapOf("mode" to "auto", "dpi" to "on", "warp" to "off")
        assertEquals(listOf(Leg.FLOWS, Leg.FLOWS, Leg.FLOWS), Route.of(State.WORKING))
        assertEquals(Leg.CUT, Route.of(State.BLOCKED)[1])
        assertEquals(Leg.CUT, Route.of(State.OFFLINE)[2])
        for (s in listOf(State.UNKNOWN, State.IDLE, State.STARTING, State.RESTART, State.ROLLED_BACK, State.DISABLED)) assertFalse(Leg.FLOWS in Route.of(s))
        assertEquals(R.string.now_byedpi, Route.via(State.WORKING, auto))
        assertEquals(R.string.now_warp, Route.via(State.WORKING, auto + ("warp" to "on")))
        assertEquals("hotspot off: the choice", R.string.mode_auto, Route.via(State.IDLE, auto))
        assertEquals("what is missing", R.string.now_warp, Route.via(State.BLOCKED, auto))
        assertEquals("only the TTL", R.string.now_none, Route.via(State.WORKING, mapOf("mode" to "off")))
    }
}
