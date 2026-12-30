package com.tordroid.tetherstealth

import android.app.AppOpsManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.app.usage.NetworkStatsManager
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.database.MatrixCursor
import android.net.ConnectivityManager
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.os.Process
import android.provider.OpenableColumns
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import android.telephony.SubscriptionManager
import android.telephony.TelephonyManager
import android.util.AtomicFile
import android.widget.RemoteViews
import java.io.File
import java.net.URL
import java.time.LocalDate
import java.time.ZoneId
import javax.net.ssl.HttpsURLConnection
import kotlin.concurrent.thread

/** The module sends its status here whenever it changes, so the app never has to poll. */
class EventReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        val text = i.getStringExtra("status")?.take(4000) ?: return
        Module.update(c, text)
        // Tells the module that the app took over the alert; without this it posts a plain one itself
        val shown = c.getSystemService(android.app.NotificationManager::class.java).areNotificationsEnabled()
        if (isOrderedBroadcast) resultCode = if (shown) 1 else 0
    }
}

class KillTile : TileService() {
    override fun onStartListening() = draw()

    override fun onClick() = unlockAndRun {
        qsTile?.apply { state = Tile.STATE_UNAVAILABLE; updateTile() }
        thread {
            Module.ctl("kill toggle")
            Module.refresh(applicationContext)
            mainExecutor.execute { draw() }
        }
    }

    private fun draw() {
        val s = Module.status(this)
        qsTile?.apply {
            state = if (State.of(s) in setOf(State.UNKNOWN, State.DISABLED, State.RESTART)) Tile.STATE_UNAVAILABLE
            else if (s["kill_switch"] == "1") Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
            subtitle = getString(State.of(s).title)
            updateTile()
        }
    }

    companion object {
        fun redraw(c: Context) = requestListeningState(c, ComponentName(c, KillTile::class.java))
    }
}

class StatusWidget : AppWidgetProvider() {
    override fun onUpdate(c: Context, m: AppWidgetManager, ids: IntArray) = m.updateAppWidget(ids, view(c))

    companion object {
        fun redraw(c: Context) = AppWidgetManager.getInstance(c)?.updateAppWidget(ComponentName(c, StatusWidget::class.java), view(c)) ?: Unit

        private fun view(c: Context): RemoteViews {
            val s = Module.status(c)
            fun word(on: Boolean) = if (on) "on" else "off"
            return RemoteViews(c.packageName, R.layout.widget).apply {
                setTextViewText(R.id.w_title, c.getString(State.of(s).title))
                setTextViewText(R.id.w_sub, if (s.isEmpty()) c.getString(R.string.app_name) else "${c.getString(Route.via(State.of(s), s))}, kill switch ${word(s["kill_switch"] == "1")}")
                setOnClickPendingIntent(android.R.id.background, PendingIntent.getActivity(c, 2, Intent(c, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE))
            }
        }
    }
}

/** The carrier of the SIM used for mobile data, and the list of published limits. */
object Carrier {
    private const val LIST = "https://raw.githubusercontent.com/1tordroid/tether-stealth/main/app/app/src/main/assets/carriers.txt"
    private fun file(c: Context) = File(c.filesDir, "carriers.txt")
    private fun sim(c: Context) = c.getSystemService(TelephonyManager::class.java).createForSubscriptionId(SubscriptionManager.getDefaultDataSubscriptionId())

    fun id(c: Context) = try { sim(c).simCarrierId } catch (_: Exception) { -1 }
    fun name(c: Context) = try { sim(c).run { simCarrierIdName?.toString() ?: simOperatorName } } catch (_: Exception) { "" }.orEmpty()

    fun plans(c: Context): List<Plan> {
        val own = Plans.parse(c.assets.open("carriers.txt").bufferedReader().use { it.readText() })
        val new = try { Plans.parse(file(c).readText()) } catch (_: Exception) { emptyList() }
        // An app update can bring a newer list than the last download
        return if (new.maxOfOrNull { it.checked }.orEmpty() >= own.maxOfOrNull { it.checked }.orEmpty()) new.ifEmpty { own } else own
    }

    /** Fetches the whole list, so nobody learns which carrier this phone has. */
    fun refresh(c: Context) {
        try {
            val h = URL(LIST).openConnection() as HttpsURLConnection
            h.connectTimeout = 8000
            h.readTimeout = 8000
            val text = Update.small(h)
            if (Plans.parse(text).isNotEmpty()) AtomicFile(file(c)).run { startWrite().let { it.write(text.toByteArray()); finishWrite(it) } }
        } catch (_: Exception) {}  // the last list stays
    }

    fun hint(c: Context) = Module.prefs(c).run { Plans.hint(Meter.limitGb(c), getInt("limit_carrier", 0), getString("limit_plan", "")!!, id(c), plans(c)) }
}

/** Mobile data of the whole phone, from Android's own counters. */
object Meter {
    class Reading(val bytes: Long, val since: LocalDate, val limitGb: Int)

    fun allowed(c: Context) = c.getSystemService(AppOpsManager::class.java)
        .unsafeCheckOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), c.packageName) == AppOpsManager.MODE_ALLOWED

    fun limitGb(c: Context) = Module.prefs(c).getInt("limit_gb", 0)  // 0 = none set
    fun day(c: Context) = Module.prefs(c).getInt("cycle_day", 1)

    fun read(c: Context): Reading? {
        if (!allowed(c)) return null
        val since = Cycle.start(LocalDate.now(), day(c))
        val from = since.atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli()
        val b = try {
            @Suppress("DEPRECATION")
            c.getSystemService(NetworkStatsManager::class.java).querySummaryForDevice(ConnectivityManager.TYPE_MOBILE, null, from, System.currentTimeMillis())
        } catch (_: Exception) { return null }  // no SIM service yet, or access was taken away
        return Reading((b?.rxBytes ?: 0) + (b?.txBytes ?: 0), since, limitGb(c))
    }

    fun amount(r: Reading) = "%.1f GB".format(r.bytes / 1e9)
    fun day(r: Reading): String = r.since.format(java.time.format.DateTimeFormatter.ofPattern("d MMM"))
    fun text(c: Context, r: Reading) =
        c.getString(if (r.limitGb > 0) R.string.meter_value else R.string.meter_value_none, amount(r), r.limitGb, day(r))

    /** One alert per step and cycle. */
    fun check(c: Context) {
        val r = read(c) ?: return
        val step = Cycle.step(r.bytes, r.limitGb)
        val key = "${r.since} ${r.limitGb} $step"
        if (step == 0 || Module.prefs(c).getString("data_alerted", "") == key) return
        Module.prefs(c).edit().putString("data_alerted", key).apply()
        Module.notifyData(c, step, text(c, r))
    }

    fun schedule(c: Context) {
        val js = c.getSystemService(JobScheduler::class.java)
        if (js.getPendingJob(1) == null) js.schedule(JobInfo.Builder(1, ComponentName(c, MeterJob::class.java)).setPeriodic(3_600_000).setPersisted(true).build())
    }
}

class MeterJob : JobService() {
    override fun onStartJob(p: JobParameters): Boolean {
        thread { Meter.check(this); jobFinished(p, false) }
        return true
    }

    override fun onStopJob(p: JobParameters) = false
}

/** Hands out exactly one file, the log bundle, to the app the user picked in the share sheet. */
class LogProvider : ContentProvider() {
    override fun onCreate() = true
    override fun getType(uri: Uri) = "application/gzip"
    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor = ParcelFileDescriptor.open(file(context!!), ParcelFileDescriptor.MODE_READ_ONLY)
    override fun query(u: Uri, p: Array<String>?, s: String?, a: Array<String>?, o: String?) =
        MatrixCursor(arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)).apply { addRow(arrayOf<Any>(NAME, file(context!!).length())) }

    override fun insert(u: Uri, v: ContentValues?): Uri? = null
    override fun update(u: Uri, v: ContentValues?, s: String?, a: Array<String>?) = 0
    override fun delete(u: Uri, s: String?, a: Array<String>?) = 0

    companion object {
        private const val NAME = "tether-stealth-logs.tar.gz"
        val URI: Uri = Uri.parse("content://com.tordroid.tetherstealth.logs/$NAME")
        fun file(c: Context) = File(c.cacheDir, NAME)
    }
}
