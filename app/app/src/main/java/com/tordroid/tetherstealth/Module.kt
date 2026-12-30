package com.tordroid.tetherstealth

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import java.io.File
import java.util.concurrent.TimeUnit

/** The module's command line tool, run as root, and the last status it reported. */
object Module {
    private const val CTL = "sh /data/adb/modules/tether_stealth_warp/system/bin/tsctl"
    private const val APP = "com.tordroid.tetherstealth"

    fun prefs(c: Context) = c.getSharedPreferences("app", Context.MODE_PRIVATE)

    /** [command] is always a fixed text from this app. Output goes to [out] or is returned; null when it failed. */
    private fun root(command: String, out: File? = null): String? {
        val p = try { ProcessBuilder("su", "-c", command).start() } catch (_: java.io.IOException) { return null }
        p.outputStream.close()
        // A root manager that never answers must not hold the app for ever
        val guard = Thread { if (!p.waitFor(120, TimeUnit.SECONDS)) p.destroyForcibly() }.apply { isDaemon = true; start() }
        Thread { try { p.errorStream.skip(Long.MAX_VALUE) } catch (_: java.io.IOException) {} }.apply { isDaemon = true; start() }
        return try {
            val text = if (out == null) p.inputStream.bufferedReader().readText()
            else { out.outputStream().use { p.inputStream.copyTo(it) }; "" }
            guard.join()
            text.takeIf { p.exitValue() == 0 }
        } catch (_: java.io.IOException) { null }
    }

    fun ctl(args: String) = root("$CTL $args")
    fun logs(which: String, to: File) = root("$CTL bundle $which", to) != null && to.length() > 0
    fun restart() = root("svc power reboot")
    fun allowMeter() = root("appops set $APP GET_USAGE_STATS allow") != null

    fun status(c: Context): Map<String, String> = State.parse(prefs(c).getString("status", "")!!)

    fun refresh(c: Context): Boolean {
        val text = ctl("status")
        if (text != null) { update(c, text); return true }
        // No answer: an old status must not go on saying "protected"
        prefs(c).edit().remove("status").apply()
        StatusWidget.redraw(c)
        KillTile.redraw(c)
        return false
    }

    /** New status, from the module's broadcast or from [refresh]: store, alert, redraw widget and tile. */
    @Synchronized
    fun update(c: Context, text: String) {
        val now = State.of(State.parse(text))
        val last = prefs(c).getString("alerted", null)?.let { n -> State.entries.find { it.name == n } }
        val e = prefs(c).edit().putString("status", text)
        val nm = c.getSystemService(NotificationManager::class.java)
        when (State.alert(last, now)) {
            Alert.SHOW -> { e.putString("alerted", now.name); notifyProblem(c, nm, now) }
            Alert.CLEAR -> { e.remove("alerted"); nm.cancel(1) }
            Alert.KEEP -> {}
        }
        e.apply()
        StatusWidget.redraw(c)
        KillTile.redraw(c)
    }

    private fun open(c: Context, code: Int, share: Boolean) = PendingIntent.getActivity(
        c, code, Intent(c, if (share) ShareActivity::class.java else MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    private fun notifyProblem(c: Context, nm: NotificationManager, s: State) {
        nm.createNotificationChannel(NotificationChannel("problems", c.getString(R.string.ch_problems), NotificationManager.IMPORTANCE_DEFAULT))
        nm.notify(1, Notification.Builder(c, "problems").setSmallIcon(R.drawable.ic_shield)
            .setContentTitle(c.getString(s.title)).setContentText(c.getString(s.detail))
            .setStyle(Notification.BigTextStyle().bigText(c.getString(s.detail)))
            .setContentIntent(open(c, 0, false)).setAutoCancel(true)
            .addAction(Notification.Action.Builder(Icon.createWithResource(c, R.drawable.ic_shield), c.getString(R.string.share_logs), open(c, 1, true)).build())
            .build())
    }

    fun notifyData(c: Context, step: Int, text: String) {
        val nm = c.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel("data", c.getString(R.string.ch_data), NotificationManager.IMPORTANCE_DEFAULT))
        nm.notify(2, Notification.Builder(c, "data").setSmallIcon(R.drawable.ic_shield)
            .setContentTitle(c.getString(R.string.data_alert, step)).setContentText(text).setContentIntent(open(c, 0, false)).setAutoCancel(true).build())
    }
}
