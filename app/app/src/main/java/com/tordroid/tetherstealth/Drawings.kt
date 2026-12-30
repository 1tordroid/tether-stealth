package com.tordroid.tetherstealth

import android.content.Context
import android.graphics.Canvas
import android.graphics.DashPathEffect
import android.graphics.Paint
import android.util.AttributeSet
import android.util.TypedValue
import android.view.View

private fun View.dp(v: Float) = v * resources.displayMetrics.density

/** The way hotspot traffic takes right now, drawn like a transit line: devices, phone, ByeDPI or WARP, internet. */
class RouteView(c: Context, a: AttributeSet) : View(c, a) {
    private val line = Paint(Paint.ANTI_ALIAS_FLAG)
    private val label = Paint(Paint.ANTI_ALIAS_FLAG).apply { textAlign = Paint.Align.CENTER }
    private val size = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 13f, resources.displayMetrics)
    private var legs = Route.of(State.UNKNOWN)
    private var names = listOf("", "", "", "")

    private var ink = 0
    private var faint = 0

    fun show(legs: List<Leg>, names: List<String>, spoken: String, color: Int) {
        ink = color
        faint = color and 0xFFFFFF or (0x73 shl 24)
        this.legs = legs
        this.names = names
        contentDescription = spoken
        invalidate()
    }

    override fun onMeasure(w: Int, h: Int) = setMeasuredDimension(getDefaultSize(suggestedMinimumWidth, w), (dp(36f) + size * 1.4f).toInt())

    override fun onDraw(c: Canvas) {
        val column = width / 4f
        val y = dp(14f)
        val r = dp(7f)
        fun x(i: Int) = column * (i + 0.5f)
        for ((i, leg) in legs.withIndex()) {
            val from = x(i) + r
            val to = x(i + 1) - r
            line.style = Paint.Style.STROKE
            line.strokeWidth = dp(4f)
            line.color = if (leg == Leg.WAITS) faint else ink
            line.pathEffect = if (leg == Leg.WAITS) DashPathEffect(floatArrayOf(dp(4f), dp(5f)), 0f) else null
            if (leg == Leg.CUT) {
                val middle = (from + to) / 2
                c.drawLine(from, y, middle - dp(6f), y, line)
                c.drawLine(middle - dp(6f), y - dp(10f), middle - dp(6f), y + dp(10f), line)
            } else c.drawLine(from, y, to, y, line)
        }
        line.pathEffect = null
        for (i in 0..3) {
            // A station belongs to the leg that reaches it; the devices belong to the first one
            val on = legs[(i - 1).coerceAtLeast(0)] == Leg.FLOWS
            line.color = if (on) ink else faint
            line.style = if (on && i == 2) Paint.Style.FILL_AND_STROKE else Paint.Style.STROKE
            c.drawCircle(x(i), y, r, line)
            label.color = ink
            label.textSize = size
            // Very large text sizes: shrink the word to its column, never let two words touch
            val wide = label.measureText(names[i])
            if (wide > column * 0.94f) label.textSize = size * column * 0.94f / wide
            c.drawText(names[i], x(i), y + dp(14f) + size, label)
        }
    }
}

/** Used data against the limit, with marks where the warnings come. */
class MeterView(c: Context, a: AttributeSet) : View(c, a) {
    private val p = Paint(Paint.ANTI_ALIAS_FLAG)
    var part = 0f
        set(v) { field = v.coerceIn(0f, 1f); invalidate() }

    override fun onDraw(c: Canvas) {
        val top = dp(6f)
        val bottom = height - dp(6f)
        val r = dp(3f)
        p.color = context.getColor(R.color.line)
        c.drawRoundRect(0f, top, width.toFloat(), bottom, r, r, p)
        p.color = context.getColor(if (part >= 0.95f) R.color.alarm else R.color.accent)
        if (part > 0) c.drawRoundRect(0f, top, (width * part).coerceAtLeast(r * 2), bottom, r, r, p)
        p.color = context.getColor(R.color.ink)
        for (m in floatArrayOf(0.8f, 0.95f)) c.drawRect(width * m - dp(1f), 0f, width * m + dp(1f), height.toFloat(), p)
    }
}
