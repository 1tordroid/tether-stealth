package com.tordroid.tetherstealth

import java.time.LocalDate
import java.time.YearMonth

/** What the module reports, as one plain state. No Android classes here, so it is unit-tested. */
enum class State(val title: Int, val detail: Int, val problem: Boolean = false) {
    UNKNOWN(R.string.s_unknown, R.string.s_unknown_d),
    WORKING(R.string.s_working, R.string.s_working_d),
    IDLE(R.string.s_idle, R.string.s_idle_d),
    STARTING(R.string.s_starting, R.string.s_starting_d),
    RESTART(R.string.s_restart, R.string.s_restart_d),
    OFFLINE(R.string.s_offline, R.string.s_offline_d),
    WARP_DOWN(R.string.s_warp_down, R.string.s_warp_down_d, true),
    BLOCKED(R.string.s_blocked, R.string.s_blocked_d, true),
    ROLLED_BACK(R.string.s_rolled_back, R.string.s_rolled_back_d, true),
    DISABLED(R.string.s_disabled, R.string.s_disabled_d, true);

    companion object {
        fun of(s: Map<String, String>): State {
            val warpFailed = s["warp_enabled"] == "1" && s["warp"] != "on" && s["warp_retry"] == "1"
            return when {
                s["disabled"] == null -> UNKNOWN
                s["disabled"] == "1" -> DISABLED
                s["watchdog"] == "restart_needed" -> RESTART
                s["watchdog"] == "full_rollback" -> ROLLED_BACK
                s["watchdog"] == "idle" -> IDLE
                s["watchdog"] == "offline" -> OFFLINE
                // With the kill switch on and WARP turned off by hand, nobody will retry: blocked for good
                s["kill_switch"] == "1" && s["warp"] != "on" && (warpFailed || s["warp_enabled"] == "0") -> BLOCKED
                warpFailed -> WARP_DOWN
                s["ttl_active"] == "1" && s["net_verified"] == "1" && (s["warp"] == "on" || s["warp_enabled"] == "0") -> WORKING
                else -> STARTING
            }
        }

        fun parse(text: String): Map<String, String> =
            text.lineSequence().mapNotNull { Regex("^([a-z_]+)=(.*)$").find(it.trim())?.destructured }.associate { (k, v) -> k to v }

        /** One alert per problem. A retry in between (STARTING, OFFLINE) does not make the same problem new. */
        fun alert(lastAlert: State?, now: State): Alert = when {
            now.problem -> if (now == lastAlert) Alert.KEEP else Alert.SHOW
            now == WORKING || now == IDLE || now == RESTART -> Alert.CLEAR
            else -> Alert.KEEP
        }
    }
}

enum class Alert { SHOW, KEEP, CLEAR }

enum class Leg { FLOWS, WAITS, CUT }

object Route {
    /** Devices to phone, phone to ByeDPI or WARP, and from there to the internet. */
    fun of(s: State): List<Leg> = when (s) {
        State.WORKING, State.WARP_DOWN -> listOf(Leg.FLOWS, Leg.FLOWS, Leg.FLOWS)
        State.BLOCKED -> listOf(Leg.FLOWS, Leg.CUT, Leg.WAITS)
        State.OFFLINE -> listOf(Leg.FLOWS, Leg.FLOWS, Leg.CUT)
        else -> listOf(Leg.WAITS, Leg.WAITS, Leg.WAITS)
    }

    /** What carries the traffic, or, while nothing flows, what is chosen. */
    fun via(state: State, s: Map<String, String>): Int = when {
        state == State.BLOCKED -> R.string.now_warp
        s["warp"] == "on" && state != State.IDLE -> R.string.now_warp
        s["dpi"] == "on" && state != State.IDLE -> R.string.now_byedpi
        Route.of(state).last() == Leg.FLOWS -> R.string.now_none
        else -> when (s["mode"]) { "auto" -> R.string.mode_auto; "warp" -> R.string.now_warp; "byedpi" -> R.string.now_byedpi; else -> R.string.now_none }
    }
}

object Cycle {
    /** First day of the running bill cycle. Day 31 means the last day in shorter months. */
    fun start(today: LocalDate, day: Int): LocalDate {
        fun inMonth(m: YearMonth) = m.atDay(day.coerceIn(1, m.lengthOfMonth()))
        val month = YearMonth.from(today)
        return inMonth(month).takeIf { !it.isAfter(today) } ?: inMonth(month.minusMonths(1))
    }

    /** Highest step reached (0, 80 or 95). */
    fun step(bytes: Long, limitGb: Int): Int = if (limitGb < 1) 0 else (bytes / 10_000_000.0 / limitGb).let { if (it >= 95) 95 else if (it >= 80) 80 else 0 }
}

/** A published fair-use limit. The app cannot see which plan somebody bought, so it only ever offers these. */
data class Plan(val carrier: Int, val name: String, val gb: Int, val period: String, val official: Boolean, val source: String, val checked: String, val note: String)

enum class Hint { NONE, KNOWN, OTHER_SIM, CHANGED }

object Plans {
    /** Skips lines it does not understand: the list comes from the internet. */
    fun parse(text: String): List<Plan> = text.lineSequence().filter { !it.startsWith("#") }.mapNotNull { line ->
        val f = line.trim().split('|')
        val id = f[0].toIntOrNull()
        val gb = f.getOrNull(2)?.toIntOrNull()
        if (f.size != 8 || id == null || id < 1 || gb == null || gb !in 1..100_000 || !f[5].startsWith("https://") || f.any { it.length > 300 }) null
        else Plan(id, f[1], gb, f[3], f[4] == "official", f[5], f[6], f[7])
    }.toList()

    /** [limitCarrier] and [limitPlan] are what the person had when saving the limit. A carrier below 1 is unknown. */
    fun hint(limitGb: Int, limitCarrier: Int, limitPlan: String, carrier: Int, plans: List<Plan>): Hint {
        val here = plans.filter { it.carrier == carrier }
        return when {
            carrier < 1 -> Hint.NONE
            limitGb < 1 -> if (here.isEmpty()) Hint.NONE else Hint.KNOWN
            limitCarrier > 0 && limitCarrier != carrier -> Hint.OTHER_SIM
            here.any { it.name == limitPlan } && here.none { it.name == limitPlan && it.gb == limitGb } -> Hint.CHANGED
            else -> Hint.NONE
        }
    }
}
