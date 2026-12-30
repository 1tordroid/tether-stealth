package com.tordroid.tetherstealth

import android.app.Activity
import android.app.AlertDialog
import android.content.ClipData
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import android.view.View
import android.view.WindowInsets
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.RadioButton
import android.widget.Switch
import android.widget.TextView
import android.widget.Toast
import java.security.MessageDigest
import kotlin.concurrent.thread

/** Opened by "Share logs" in an alert. Not exported, so no other app can start a log collection. */
class ShareActivity : MainActivity()

open class MainActivity : Activity() {
    private var busy = false
    private var dialog: AlertDialog? = null
    private var restartAsked = false
    private companion object { val installing = java.util.concurrent.atomic.AtomicBoolean() }  // shared: a theme change makes a second activity
    private val redraw = SharedPreferences.OnSharedPreferenceChangeListener { _, k -> if (k == "status") draw() }

    private fun text(id: Int) = findViewById<TextView>(id)
    private val switches = listOf(R.id.kill to "kill", R.id.auto to "hotspot")
    private val modes = mapOf(R.id.m_auto to "auto", R.id.m_byedpi to "byedpi", R.id.m_warp to "warp", R.id.m_off to "off")

    override fun onCreate(b: Bundle?) {
        super.onCreate(b)
        setContentView(R.layout.main)
        findViewById<View>(R.id.root).setOnApplyWindowInsetsListener { v, i ->
            val s = i.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout())
            // Tablets and landscape: one readable column instead of lines across the whole screen
            val side = ((resources.configuration.screenWidthDp - 620) / 2 * resources.displayMetrics.density).toInt()
            v.setPadding(maxOf(s.left, side), s.top, maxOf(s.right, side), s.bottom)
            i
        }
        for ((id, help) in mapOf(R.id.m_auto to R.string.mode_auto_help, R.id.m_byedpi to R.string.dpi_help, R.id.m_warp to R.string.warp_help,
            R.id.m_off to R.string.mode_off_help, R.id.kill to R.string.kill_help, R.id.auto to R.string.auto_help)) explain(text(id), help)
        // The switch shows the module's answer, not the wish: it is redrawn after every command
        for ((id, name) in switches) findViewById<Switch>(id).setOnClickListener {
            run("$name ${if ((it as Switch).isChecked) "on" else "off"}")
        }
        for ((id, name) in modes) findViewById<View>(id).setOnClickListener { run("mode $name") }
        findViewById<View>(R.id.enable).setOnClickListener { run("enable") { Toast.makeText(this, R.string.enable_done, Toast.LENGTH_LONG).show() } }
        findViewById<View>(R.id.panic).setOnClickListener {
            AlertDialog.Builder(this).setTitle(R.string.panic).setMessage(R.string.panic_ask)
                .setPositiveButton(R.string.panic) { _, _ -> run("panic") }.setNegativeButton(R.string.cancel, null).show()
        }
        findViewById<View>(R.id.share).setOnClickListener { share("new") }
        for ((id, page) in mapOf(R.id.how to (R.string.how to R.string.how_text), R.id.about to (R.string.about to R.string.about_text)))
            findViewById<View>(id).setOnClickListener { AlertDialog.Builder(this).setTitle(page.first).setMessage(page.second).setPositiveButton(R.string.ok, null).show() }
        findViewById<View>(R.id.check_update).setOnClickListener { thread { checkUpdate(true) } }
        findViewById<View>(R.id.meter_button).setOnClickListener { if (Meter.allowed(this)) askLimit() else turnOnMeter() }
        text(R.id.version).text = getString(if (official()) R.string.version else R.string.version_unofficial, BuildConfig.VERSION_NAME)
        if (b == null) {
            if (checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
                requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 0)
            if (this is ShareActivity) share("last")
        }
    }

    override fun onResume() {
        super.onResume()
        Module.prefs(this).registerOnSharedPreferenceChangeListener(redraw)
        draw()
        thread {
            Module.refresh(applicationContext)
            val found = Module.ctl("conflicts")
            runOnUiThread { 
                text(R.id.conflicts).text = found?.trim()
                for (id in listOf(R.id.conflicts_head, R.id.conflicts)) findViewById<View>(id).visibility = if (found.isNullOrBlank()) View.GONE else View.VISIBLE
            }
        }
        thread { checkUpdate() }
        thread { Carrier.refresh(applicationContext); runOnUiThread { if (!isDestroyed) draw() } }
    }

    override fun onPause() {
        Module.prefs(this).unregisterOnSharedPreferenceChangeListener(redraw)
        super.onPause()
    }

    /** The help belongs to its control: one touch target, and read out together. */
    private fun explain(v: TextView, help: Int) {
        val name = v.text.length
        v.text = android.text.SpannableString("${v.text}\n${getString(help)}").apply {
            setSpan(android.text.style.RelativeSizeSpan(14f / 17), name, length, 0)
            setSpan(android.text.style.ForegroundColorSpan(getColor(R.color.ink_soft)), name, length, 0)
        }
    }

    private fun draw() {
        val s = Module.status(this)
        val state = State.of(s)
        if (!busy) {
            text(R.id.title).setText(state.title)
            text(R.id.detail).setText(state.detail)
        }
        val usable = !busy && state !in setOf(State.UNKNOWN, State.DISABLED, State.RESTART)
        val on = mapOf(R.id.kill to "kill_switch", R.id.auto to "auto_hotspot")
        for ((id, key) in on) findViewById<Switch>(id).apply { isChecked = s[key] == "1"; isEnabled = usable }
        for ((id, name) in modes) findViewById<RadioButton>(id).apply { isChecked = s["mode"] == name; isEnabled = usable }
        val via = getString(Route.via(state, s))
        val flows = Route.of(state).last() == Leg.FLOWS
        val strong = state.problem || flows
        val ink = if (strong) android.graphics.Color.WHITE else getColor(R.color.on_wait)
        findViewById<View>(R.id.hero).background.setTint(getColor(if (state.problem) R.color.hero_bad else if (flows) R.color.hero_ok else R.color.hero_wait))
        for (id in listOf(R.id.title, R.id.detail)) text(id).setTextColor(ink)
        findViewById<RouteView>(R.id.route).show(Route.of(state), listOf(getString(R.string.st_devices), getString(R.string.st_phone), via, getString(R.string.st_internet)),
            if (flows) getString(R.string.mode_now, via) else getString(state.title), ink)
        findViewById<View>(R.id.enable).visibility = if (state == State.DISABLED) View.VISIBLE else View.GONE
        for (id in listOf(R.id.share, R.id.panic, R.id.enable)) findViewById<View>(id).isEnabled = !busy
        s["update_ready"]?.let { askRestart(it) }
        thread {
            val r = Meter.read(this)
            val hint = when (if (r == null) Hint.NONE else Carrier.hint(this)) {
                Hint.NONE -> ""
                Hint.KNOWN -> "\n" + getString(R.string.hint_known, Carrier.name(this))
                Hint.OTHER_SIM -> "\n" + getString(R.string.hint_other_sim)
                Hint.CHANGED -> "\n" + getString(R.string.hint_changed, Carrier.name(this))
            }
            runOnUiThread {
                findViewById<Button>(R.id.meter_button).setText(if (!Meter.allowed(this)) R.string.meter_on else if (Meter.limitGb(this) > 0) R.string.meter_change else R.string.meter_set)
                findViewById<MeterView>(R.id.meter_bar).apply {
                    visibility = if (r == null || r.limitGb < 1) View.GONE else View.VISIBLE
                    if (r != null && r.limitGb > 0) part = (r.bytes / 1e9 / r.limitGb).toFloat()
                }
                text(R.id.meter_big).visibility = if (r == null) View.GONE else View.VISIBLE
                if (r != null) {
                    text(R.id.meter_big).text = Meter.amount(r)
                    text(R.id.meter_text).text = (if (r.limitGb > 0) getString(R.string.meter_of, r.limitGb, Meter.day(r)) else getString(R.string.meter_since, Meter.day(r))) + hint
                } else text(R.id.meter_text).setText(R.string.meter_off)
            }
        }
    }

    /** Runs [work] away from the screen with all controls locked, then redraws. */
    private fun background(
        work: () -> Boolean,
        failed: () -> Unit = { AlertDialog.Builder(this).setMessage(R.string.failed).setPositiveButton(R.string.ok, null).show() },
        then: () -> Unit,
    ) {
        if (busy) return
        busy = true
        draw()
        text(R.id.title).setText(R.string.working)
        thread {
            val ok = work()
            runOnUiThread {
                busy = false
                if (isDestroyed) return@runOnUiThread
                draw()
                if (ok) then() else failed()
            }
        }
    }

    private fun run(command: String, then: () -> Unit = {}) =
        background({ (Module.ctl(command) != null) and Module.refresh(applicationContext) }, then = then)

    private fun share(which: String) {
        AlertDialog.Builder(this).setTitle(R.string.share_logs).setMessage(R.string.share_ask)
            .setPositiveButton(R.string.share_go) { _, _ -> collect(which) }.setNegativeButton(R.string.cancel, null).show()
    }

    private fun collect(which: String) = background({ Module.logs(which, LogProvider.file(this)) }) {
        val send = Intent(Intent.ACTION_SEND).setType("application/gzip").putExtra(Intent.EXTRA_STREAM, LogProvider.URI)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        send.clipData = ClipData.newRawUri(null, LogProvider.URI)
        startActivity(Intent.createChooser(send, getString(R.string.share_logs)))
    }

    private fun turnOnMeter() = background({ Module.allowMeter() }) { Meter.schedule(this); draw() }

    private fun askLimit() {
        val v = layoutInflater.inflate(R.layout.limit, null)
        val gb = v.findViewById<EditText>(R.id.gb).apply { setText(Meter.limitGb(context).takeIf { it > 0 }?.toString().orEmpty()) }
        val day = v.findViewById<EditText>(R.id.day).apply { setText("${Meter.day(context)}") }
        val id = Carrier.id(this)
        val name = Carrier.name(this).ifEmpty { getString(R.string.carrier_unknown) }
        val plans = Carrier.plans(this).filter { it.carrier == id }
        v.findViewById<TextView>(R.id.known).text = if (plans.isEmpty()) getString(R.string.known_none, name) else plans.joinToString("\n\n", getString(R.string.known, name) + "\n\n") {
            getString(if (it.official) R.string.known_official else R.string.known_reported, it.name, it.gb, it.period, it.checked, it.source) + if (it.note.isEmpty()) "" else "\n" + it.note
        }
        for (p in plans) v.findViewById<LinearLayout>(R.id.plans).addView(Button(this, null, 0, R.style.Quiet).apply {
            text = getString(R.string.use_limit, p.gb, p.name)
            setOnClickListener { gb.setText("${p.gb}") }
        })
        val d = AlertDialog.Builder(this).setTitle(R.string.meter).setView(v).setPositiveButton(R.string.save, null).setNegativeButton(R.string.cancel, null).show()
        d.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
            val g = gb.text.toString().ifEmpty { "0" }.toIntOrNull()?.takeIf { it in 0..100_000 }
            val n = day.text.toString().toIntOrNull()?.takeIf { it in 1..31 }
            if (g == null) gb.error = getString(R.string.meter_bad)
            else if (n == null) day.error = getString(R.string.meter_bad)
            else {
                Module.prefs(this).edit().putInt("limit_gb", g).putInt("cycle_day", n).putInt("limit_carrier", id)
                    .putString("limit_plan", plans.find { it.gb == g }?.name.orEmpty()).apply()
                d.dismiss()
                draw()
            }
        }
    }

    /** A newer release: Update or Exit. Later appears where the update cannot work: after a failed try and in rebuilt copies. */
    private fun checkUpdate(asked: Boolean = false) {
        val r = Update.newest()
        runOnUiThread {
            if (isDestroyed || busy || installing.get() || dialog?.isShowing == true) return@runOnUiThread
            if (r == null || r.code <= BuildConfig.VERSION_CODE) {
                if (asked) Toast.makeText(this, if (r == null) R.string.update_unknown else R.string.update_none, Toast.LENGTH_LONG).show()
                return@runOnUiThread
            }
            val stuck = !official() || Module.prefs(this).getInt("update_tried", 0) == r.code
            dialog = AlertDialog.Builder(this).setTitle(getString(R.string.update_title, r.version)).setMessage(R.string.update_text).setCancelable(false)
                .setPositiveButton(R.string.update) { _, _ -> install(r) }
                .setNeutralButton(R.string.update_page) { _, _ -> openPage() }
                .setNegativeButton(if (stuck) R.string.later else R.string.exit) { _, _ -> if (!stuck) finishAndRemoveTask() }.show()
        }
    }

    private fun openPage() = startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(Update.PAGE)))

    /** The installer replaces this app too, so it may end here; the module opens it again and [askRestart] follows. */
    private fun install(r: Release) = background({
        if (!installing.compareAndSet(false, true)) return@background true
        Module.prefs(this).edit().putInt("update_tried", r.code).commit()
        try { fetchAndInstall(r) } finally { installing.set(false) }
    }, {
        AlertDialog.Builder(this).setMessage(R.string.update_failed).setPositiveButton(R.string.ok, null)
            .setNeutralButton(R.string.update_page) { _, _ -> openPage() }.show()
    }) {}

    private fun fetchAndInstall(r: Release): Boolean {
        val sha = Update.download(this, r) { p -> runOnUiThread { text(R.id.title).text = getString(R.string.update_loading, p) } }
        if (sha != null) runOnUiThread { text(R.id.title).setText(R.string.update_installing) }
        val ok = sha != null && Module.ctl("update $sha") != null
        Update.file(this).delete()
        return ok and Module.refresh(applicationContext)
    }

    private fun askRestart(version: String) {
        if (restartAsked || busy) return
        restartAsked = true
        dialog?.dismiss()
        dialog = AlertDialog.Builder(this).setTitle(getString(R.string.restart_title, version)).setMessage(R.string.restart_text)
            .setPositiveButton(R.string.restart_now) { _, _ -> thread { Module.restart() } }.setNegativeButton(R.string.later, null).show()
    }

    /** The code is public and may be rebuilt by anybody, so a foreign signature is shown, not blocked. */
    private fun official(): Boolean {
        val info = packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNING_CERTIFICATES).signingInfo ?: return false
        return info.apkContentsSigners.any { s ->
            MessageDigest.getInstance("SHA-256").digest(s.toByteArray()).joinToString("") { "%02x".format(it) } == BuildConfig.CERT_SHA256
        }
    }
}
