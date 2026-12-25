package com.example.pocketgo

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.view.*
import android.widget.*
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.camera.core.*
import androidx.camera.core.resolutionselector.*
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import com.google.zxing.*
import com.google.zxing.common.*
import com.google.zxing.qrcode.QRCodeReader
import java.util.concurrent.Executors
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * QR reader with the iPhone camera gestures: tap to focus and meter an area, drag to change
 * the brightness, long press to hold the area even when the scene changes.
 */
class ScannerActivity : AppCompatActivity() {
  private val worker = Executors.newSingleThreadExecutor()
  private lateinit var preview: PreviewView
  private lateinit var target: FocusTarget
  private lateinit var hint: TextView
  private var camera: Camera? = null
  private var finished = false

  private var held = false
  private var locked = false
  private var manualExposure = false
  private var exposure = 0f
  private var sceneRequest = 0

  private val permission = registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
    if (granted) {
      openCamera()
    } else {
      close("Permita a câmera ou insira o endereço manualmente.")
    }
  }

  private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    buildLayout()
    if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
      openCamera()
    } else if (savedInstanceState == null) {
      permission.launch(Manifest.permission.CAMERA)
    }
  }

  override fun onDestroy() {
    finished = true
    worker.shutdown()
    super.onDestroy()
  }

  @SuppressLint("ClickableViewAccessibility")
  private fun buildLayout() {
    val root = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
    preview = PreviewView(this).apply {
      scaleType = PreviewView.ScaleType.FILL_CENTER
      contentDescription = "Câmera. Toque para focar e arraste para ajustar o brilho."
    }
    root.addView(preview, -1, -1)
    root.addView(View(this).apply {
      background = GradientDrawable().apply {
        setStroke(dp(3), Color.parseColor("#83B6FF"))
        cornerRadius = dp(24).toFloat()
      }
    }, FrameLayout.LayoutParams(dp(260), dp(260), Gravity.CENTER))
    target = FocusTarget(this)
    root.addView(target, -1, -1)
    hint = TextView(this).apply {
      setTextColor(Color.WHITE)
      textSize = 16f
      gravity = Gravity.CENTER
      setShadowLayer(8f, 0f, 0f, Color.BLACK)
    }
    root.addView(hint, FrameLayout.LayoutParams(-1, -2, Gravity.CENTER).apply {
      topMargin = dp(190)
      leftMargin = dp(32)
      rightMargin = dp(32)
    })
    val cancel = Button(this).apply {
      text = "Cancelar"
      isAllCaps = false
      setTextColor(Color.WHITE)
      background = GradientDrawable().apply {
        setColor(0x8C000000.toInt())
        cornerRadius = dp(24).toFloat()
      }
      setPadding(dp(16), 0, dp(16), 0)
      setOnClickListener { finish() }
    }
    val cancelLayout = FrameLayout.LayoutParams(-2, dp(48), Gravity.TOP or Gravity.START).apply {
      topMargin = dp(44)
      leftMargin = dp(20)
    }
    root.addView(cancel, cancelLayout)
    root.setOnApplyWindowInsetsListener { _, insets ->
      cancelLayout.topMargin = insets.systemWindowInsetTop + dp(12)
      cancel.layoutParams = cancelLayout
      insets
    }
    showHint()

    val gestures = GestureDetector(this, object : GestureDetector.SimpleOnGestureListener() {
      override fun onDown(event: MotionEvent) = true

      override fun onSingleTapUp(event: MotionEvent): Boolean {
        preview.performClick()
        hold(event.x, event.y, false)
        return true
      }

      override fun onLongPress(event: MotionEvent) {
        preview.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
        hold(event.x, event.y, true)
      }

      override fun onScroll(first: MotionEvent?, event: MotionEvent, dx: Float, dy: Float): Boolean {
        if (!held) {
          return false
        }
        manualExposure = true
        // Dragging half the screen goes from neutral to the limit, like the sun slider on iPhone.
        setExposure(exposure + dy / preview.height * 2 * EXPOSURE_LIMIT)
        return true
      }
    })
    preview.setOnTouchListener { _, event -> gestures.onTouchEvent(event) }
    setContentView(root)
  }

  private fun showHint() {
    hint.text = when {
      locked -> "Foco e brilho travados nesta área\nToque em outro ponto para soltar"
      held -> "Arraste para cima ou para baixo para ajustar o brilho"
      else -> "Aponte para o QR do Pocket Go\nToque nele para focar"
    }
  }

  private fun openCamera() {
    val future = ProcessCameraProvider.getInstance(this)
    future.addListener({
      if (finished) {
        return@addListener
      }
      try {
        startCamera(future.get())
      } catch (error: Exception) {
        android.util.Log.w("PocketScanner", "Camera unavailable", error)
        close("Câmera indisponível. Insira o endereço manualmente.")
      }
    }, ContextCompat.getMainExecutor(this))
  }

  private fun startCamera(provider: ProcessCameraProvider) {
    val ratio = AspectRatioStrategy.RATIO_16_9_FALLBACK_AUTO_STRATEGY
    val view = Preview.Builder()
      .setResolutionSelector(ResolutionSelector.Builder().setAspectRatioStrategy(ratio).build()).build()
    val analysis = ImageAnalysis.Builder()
      .setResolutionSelector(ResolutionSelector.Builder().setAspectRatioStrategy(ratio)
        .setResolutionStrategy(ResolutionStrategy(android.util.Size(1920, 1080),
          ResolutionStrategy.FALLBACK_RULE_CLOSEST_LOWER_THEN_HIGHER)).build())
      .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST).build()
    val frames = FrameReader(
      onCode = { value -> runOnUiThread { deliver(value) } },
      onOverexposed = { step -> runOnUiThread { correctExposure(step) } },
      onSceneChanged = { runOnUiThread { release() } },
    )
    reader = frames
    analysis.setAnalyzer(worker, frames)
    provider.unbindAll()
    val opened = provider.bindToLifecycle(this, CameraSelector.DEFAULT_BACK_CAMERA, view, analysis)
    camera = opened
    view.surfaceProvider = preview.surfaceProvider
    preview.previewStreamState.observe(this) { state ->
      if (state == PreviewView.StreamState.STREAMING && !held) {
        meterCenter()
      }
    }
  }

  private var reader: FrameReader? = null

  /** Measures the light inside the frame instead of the whole room. Focus stays continuous. */
  private fun meterCenter() {
    val point = preview.meteringPointFactory.createPoint(preview.width / 2f, preview.height / 2f, 0.2f)
    camera?.cameraControl?.startFocusAndMetering(
      FocusMeteringAction.Builder(point, FocusMeteringAction.FLAG_AE).disableAutoCancel().build())
  }

  private fun hold(x: Float, y: Float, lock: Boolean) {
    val control = camera?.cameraControl ?: return
    held = true
    locked = lock
    manualExposure = false
    setExposure(0f)
    target.show(x, y, lock)
    showHint()
    reader?.meterAt(x / preview.width, y / preview.height, preview.width.toFloat() / preview.height)
    val factory = preview.meteringPointFactory
    val action = FocusMeteringAction.Builder(factory.createPoint(x, y, 0.12f)).disableAutoCancel().build()
    control.startFocusAndMetering(action).addListener({ watchSceneSoon() }, ContextCompat.getMainExecutor(this))
    watchSceneSoon()
  }

  /**
   * Takes the reference scene once focus and exposure settle. A large brightness change clips
   * different tones, so the old reference would look like another scene.
   */
  private fun watchSceneSoon() {
    val request = ++sceneRequest
    reader?.watch(null)
    preview.postDelayed({
      if (request == sceneRequest && held && !locked) {
        reader?.watch(SceneWatch())
      }
    }, 700)
  }

  /** Back to automatic, as the iPhone does when the camera points somewhere else. */
  private fun release() {
    if (!held || locked) {
      return
    }
    held = false
    manualExposure = false
    sceneRequest++
    reader?.watch(null)
    reader?.meterAt(0.5f, 0.5f, 1f)
    target.hide()
    setExposure(0f)
    showHint()
    camera?.cameraControl?.cancelFocusAndMetering()
    meterCenter()
  }

  private fun correctExposure(step: Float) {
    if (manualExposure) {
      return
    }
    setExposure((exposure + step).coerceIn(-2f, 0f))
  }

  private fun setExposure(value: Float) {
    val opened = camera ?: return
    exposure = value.coerceIn(-EXPOSURE_LIMIT, EXPOSURE_LIMIT)
    target.level(exposure / EXPOSURE_LIMIT)
    val state = opened.cameraInfo.exposureState
    if (!state.isExposureCompensationSupported) {
      return
    }
    val range = state.exposureCompensationRange
    val index = (exposure / state.exposureCompensationStep.toFloat()).roundToInt().coerceIn(range.lower, range.upper)
    if (index != state.exposureCompensationIndex) {
      opened.cameraControl.setExposureCompensationIndex(index)
      if (held) {
        watchSceneSoon()
      }
    }
  }

  private fun deliver(value: String) {
    if (finished || isFinishing) {
      return
    }
    finished = true
    preview.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
    setResult(Activity.RESULT_OK, Intent().putExtra(RESULT, value))
    finish()
  }

  private fun close(message: String) {
    Toast.makeText(this, message, Toast.LENGTH_LONG).show()
    finish()
  }

  companion object {
    const val RESULT = "code"
    private const val EXPOSURE_LIMIT = 3f
  }
}

/** Detects that the camera now points elsewhere. Ignores brightness, which the user can change. */
internal class SceneWatch {
  private var reference: FloatArray? = null
  private var different = 0

  fun changed(scene: FloatArray): Boolean {
    val mean = scene.average().toFloat().coerceAtLeast(1f)
    val normalized = FloatArray(scene.size) { scene[it] / mean }
    val first = reference
    if (first == null) {
      reference = normalized
      return false
    }
    var difference = 0f
    for (index in normalized.indices) {
      difference += abs(normalized[index] - first[index])
    }
    different = if (difference / normalized.size > 0.4f) different + 1 else 0
    return different >= 12
  }
}

/** Recovers the contrast of a washed out QR by spreading only the bright tones. */
internal class HighlightSource(source: LuminanceSource) : LuminanceSource(source.width, source.height) {
  private val stretched = source.matrix.copyOf().also { pixels ->
    for (index in pixels.indices) {
      val light = pixels[index].toInt() and 0xff
      pixels[index] = ((light - 160).coerceAtLeast(0) * 255 / 95).toByte()
    }
  }

  override fun getMatrix() = stretched

  override fun getRow(y: Int, row: ByteArray?): ByteArray {
    val result = if (row == null || row.size < width) ByteArray(width) else row
    stretched.copyInto(result, 0, y * width, (y + 1) * width)
    return result
  }
}

/** Some cameras deliver pure white below 235, so 255 would never be reached there. */
private const val BLOWN_OUT = 225

private class FrameReader(
  private val onCode: (String) -> Unit,
  private val onOverexposed: (Float) -> Unit,
  private val onSceneChanged: () -> Unit,
) : ImageAnalysis.Analyzer {
  private class Area(val x: Float, val y: Float, val viewRatio: Float)

  private val qr = QRCodeReader()
  private val hints = mapOf(DecodeHintType.TRY_HARDER to true)
  private var pixels = ByteArray(0)
  private var lastCorrection = 0L
  private var done = false
  @Volatile private var scene: SceneWatch? = null
  @Volatile private var area = Area(0.5f, 0.5f, 1f)

  fun watch(value: SceneWatch?) {
    scene = value
  }

  fun meterAt(x: Float, y: Float, viewRatio: Float) {
    area = Area(x, y, viewRatio)
  }

  override fun analyze(image: ImageProxy) {
    image.use {
      if (done) {
        return
      }
      val plane = it.planes[0]
      val stride = plane.rowStride
      val size = stride * it.height
      if (pixels.size != size) {
        pixels = ByteArray(size)
      }
      plane.buffer.rewind()
      plane.buffer.get(pixels, 0, minOf(size, plane.buffer.remaining()))

      val value = decode(PlanarYUVLuminanceSource(pixels, stride, it.height, 0, 0, it.width, it.height, false))
      if (value != null) {
        done = true
        onCode(value)
        return
      }
      checkExposure(stride, it.width, it.height, it.imageInfo.rotationDegrees)
      val watch = scene
      if (watch != null && watch.changed(summary(stride, it.width, it.height))) {
        scene = null
        onSceneChanged()
      }
    }
  }

  private fun decode(source: LuminanceSource): String? {
    val attempts = sequence {
      yield(HybridBinarizer(source))
      yield(GlobalHistogramBinarizer(source))
      yield(HybridBinarizer(HighlightSource(source)))
      yield(HybridBinarizer(source.invert()))
    }
    for (binarizer in attempts) {
      try {
        return qr.decode(BinaryBitmap(binarizer), hints).text
      } catch (_: ReaderException) {
        // No readable QR with this contrast; try the next one.
      } finally {
        qr.reset()
      }
    }
    return null
  }

  /** Lowers the exposure while the measured area is blown out, and restores it when dark. */
  private fun checkExposure(stride: Int, width: Int, height: Int, rotation: Int) {
    val now = android.os.SystemClock.elapsedRealtime()
    if (now - lastCorrection < 350) {
      return
    }
    val (centerX, centerY) = toImage(area, width, height, rotation)
    val half = minOf(width, height) / 8
    val left = (centerX - half).coerceIn(0, width - 1)
    val right = (centerX + half).coerceIn(left, width - 1)
    val top = (centerY - half).coerceIn(0, height - 1)
    val bottom = (centerY + half).coerceIn(top, height - 1)
    var total = 0
    var clipped = 0
    var sum = 0L
    for (y in top..bottom step 4) {
      for (x in left..right step 4) {
        val light = pixels[y * stride + x].toInt() and 0xff
        total++
        sum += light
        if (light >= BLOWN_OUT) {
          clipped++
        }
      }
    }
    if (clipped * 5 > total) {
      lastCorrection = now
      onOverexposed(-0.5f)
    } else if (sum < total * 60L) {
      lastCorrection = now
      onOverexposed(0.5f)
    }
  }

  private fun summary(stride: Int, width: Int, height: Int): FloatArray {
    val cells = FloatArray(64)
    for (index in cells.indices) {
      val left = index % 8 * width / 8
      val top = index / 8 * height / 8
      var sum = 0
      var count = 0
      for (y in top until top + height / 8 step 12) {
        for (x in left until left + width / 8 step 12) {
          sum += pixels[y * stride + x].toInt() and 0xff
          count++
        }
      }
      cells[index] = sum.toFloat() / count
    }
    return cells
  }

  /** Converts a point on the FILL_CENTER preview to a pixel of the unrotated camera image. */
  private fun toImage(area: Area, width: Int, height: Int, rotation: Int): Pair<Int, Int> {
    val turned = rotation % 180 != 0
    val imageRatio = if (turned) height.toFloat() / width else width.toFloat() / height
    val visibleX = minOf(1f, area.viewRatio / imageRatio)
    val visibleY = minOf(1f, imageRatio / area.viewRatio)
    val x = 0.5f + (area.x - 0.5f) * visibleX
    val y = 0.5f + (area.y - 0.5f) * visibleY
    val (imageX, imageY) = when (rotation) {
      90 -> y to 1 - x
      180 -> 1 - x to 1 - y
      270 -> 1 - y to x
      else -> x to y
    }
    return (imageX * width).toInt() to (imageY * height).toInt()
  }
}
