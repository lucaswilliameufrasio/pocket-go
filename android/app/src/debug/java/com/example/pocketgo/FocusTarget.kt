package com.example.pocketgo

import android.content.Context
import android.graphics.*
import android.view.View
import kotlin.math.cos
import kotlin.math.sin

/** Yellow square with the sun slider, in the same place and colour as the iPhone camera. */
internal class FocusTarget(context: Context) : View(context) {
  private val density = resources.displayMetrics.density
  private val line = Paint(Paint.ANTI_ALIAS_FLAG).apply {
    color = Color.parseColor("#FFD60A")
    style = Paint.Style.STROKE
    strokeWidth = 1.5f * density
  }
  private val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = line.color }
  private var centerX = 0f
  private var centerY = 0f
  private var level = 0f
  private val fade = Runnable { animate().alpha(0.55f).setDuration(250).start() }

  init {
    visibility = INVISIBLE
    importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
  }

  fun show(x: Float, y: Float, locked: Boolean) {
    centerX = x
    centerY = y
    level = 0f
    line.strokeWidth = (if (locked) 3f else 1.5f) * density
    visibility = VISIBLE
    pivotX = x
    pivotY = y
    scaleX = 1.4f
    scaleY = 1.4f
    animate().scaleX(1f).scaleY(1f).setDuration(200).start()
    wake()
  }

  fun hide() {
    removeCallbacks(fade)
    visibility = INVISIBLE
  }

  /** From -1 (darkest) to 1 (brightest). */
  fun level(value: Float) {
    if (value == level) {
      return
    }
    level = value
    if (visibility == VISIBLE) {
      wake()
    }
  }

  private fun wake() {
    removeCallbacks(fade)
    alpha = 1f
    postDelayed(fade, 1500)
    invalidate()
  }

  override fun onDraw(canvas: Canvas) {
    val half = 38 * density
    canvas.drawRect(centerX - half, centerY - half, centerX + half, centerY + half, line)
    val side = if (centerX + half + 36 * density > width) -1 else 1
    val sliderX = centerX + side * (half + 20 * density)
    val travel = 60 * density
    val sunY = centerY - level * travel
    val gap = 14 * density
    if (sunY - gap > centerY - travel) {
      canvas.drawLine(sliderX, centerY - travel, sliderX, sunY - gap, line)
    }
    if (sunY + gap < centerY + travel) {
      canvas.drawLine(sliderX, sunY + gap, sliderX, centerY + travel, line)
    }
    canvas.drawCircle(sliderX, sunY, 4.5f * density, fill)
    for (ray in 0 until 8) {
      val angle = Math.PI * ray / 4
      val x = cos(angle).toFloat()
      val y = sin(angle).toFloat()
      canvas.drawLine(sliderX + x * 7 * density, sunY + y * 7 * density,
        sliderX + x * 10 * density, sunY + y * 10 * density, line)
    }
  }
}
