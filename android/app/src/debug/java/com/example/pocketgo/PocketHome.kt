package com.example.pocketgo

import android.content.Context
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.widget.*

class PocketHome(context: Context) : ScrollView(context) {
  private val dark = resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
  private val ink = Color.parseColor(if (dark) "#F6F8FF" else "#101B2D")
  private val muted = Color.parseColor(if (dark) "#9CAEC5" else "#55657A")
  private val blue = Color.parseColor("#175EE5")
  private val accent = if (dark) Color.parseColor("#83B6FF") else blue
  private val column = LinearLayout(context).apply { orientation = LinearLayout.VERTICAL }
  private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()
  private fun shape(color: Int, radius: Int) = GradientDrawable().apply {
    setColor(color)
    cornerRadius = dp(radius).toFloat()
  }

  init {
    setPadding(dp(20), dp(44), dp(20), dp(48))
    setBackgroundColor(if (dark) Color.parseColor("#0B1019") else Color.WHITE)
    setOnApplyWindowInsetsListener { _, insets ->
      setPadding(dp(20), insets.systemWindowInsetTop + dp(12), dp(20), insets.systemWindowInsetBottom + dp(24))
      insets
    }
    addView(column)
  }

  private fun label(value: String, size: Int, color: Int = ink, bold: Boolean = true) =
    TextView(context).apply {
      text = value
      textSize = size.toFloat()
      setTextColor(color)
      gravity = Gravity.CENTER_VERTICAL
      if (bold) {
        setTypeface(typeface, android.graphics.Typeface.BOLD)
      }
    }

  private fun row() = LinearLayout(context).apply {
    gravity = Gravity.CENTER_VERTICAL
    minimumHeight = dp(60)
    column.addView(this, -1, -2)
  }

  fun header(first: Boolean, menu: () -> Unit) {
    row().apply {
      addView(label("›", 24, Color.WHITE).apply {
        background = shape(blue, 10)
        gravity = Gravity.CENTER
      }, dp(34), dp(34))
      addView(label("  Pocket Go", 22), LinearLayout.LayoutParams(0, -2, 1f))
      addView(label("•••", 20).apply {
        gravity = Gravity.CENTER
        contentDescription = "Opções do Pocket Go"
        setOnClickListener { menu() }
      }, dp(48), dp(48))
    }
    val size = dp(if (first) 128 else 44)
    val icon = ImageView(context).apply {
      background = shape(if (dark) 0xff163466.toInt() else 0xffe4eeff.toInt(), 80)
      val pad = size / 5
      setPadding(pad, pad, pad, pad)
      setImageResource(R.drawable.pocket_scan)
      setColorFilter(accent)
    }
    if (first) {
      column.addView(icon, LinearLayout.LayoutParams(size, size).apply {
        gravity = Gravity.CENTER
        topMargin = dp(12)
      })
    }
    row().apply {
      if (!first) {
        addView(icon, size, size)
      }
      addView(label(if (first) "Abrir projeto" else "  Abrir projeto", 24).apply {
        if (first) {
          gravity = Gravity.CENTER
        }
      }, -1, -2)
    }
  }

  fun actions(scan: () -> Unit, manual: () -> Unit) {
    column.addView(label("Escanear QR", 17, Color.WHITE).apply {
      background = shape(blue, 15)
      gravity = Gravity.CENTER
      setOnClickListener { scan() }
    }, -1, dp(56))
    column.addView(label("Use a mesma rede Wi-Fi do computador.", 14, muted, false).apply {
      gravity = Gravity.CENTER
      setPadding(0, dp(12), 0, 0)
    })
    column.addView(label("Inserir endereço manual", 15, accent).apply {
      gravity = Gravity.CENTER
      setOnClickListener { manual() }
    }, -1, dp(56))
  }

  fun section(title: String, action: (() -> Unit)? = null) {
    column.addView(View(context).apply { setBackgroundColor(0x338899aa) }, -1, dp(1))
    column.addView(label(title, 19).apply {
      if (action != null) {
        setOnClickListener { action() }
      }
    }, -1, dp(60))
  }

  fun note(value: String) {
    column.addView(label(value, 14, muted, false).apply { setPadding(0, 0, 0, dp(20)) })
  }

  fun project(name: String, link: String, open: () -> Unit) {
    row().apply {
      setPadding(0, dp(6), 0, dp(16))
      addView(label("‹/›", 17, accent).apply {
        background = shape(0x22175ee5, 12)
        gravity = Gravity.CENTER
      }, dp(44), dp(44))
      addView(LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(dp(12), 0, 0, 0)
        addView(label(name, 16).apply { maxLines = 2 })
        addView(label(serverFromLink(link).orEmpty().removePrefix("http://"), 14, muted, false))
      }, LinearLayout.LayoutParams(0, -2, 1f))
      addView(label("›", 24, muted))
      setOnClickListener { open() }
    }
  }
}

internal class PocketNetwork(context: Context, val changed: () -> Unit) {
  private val manager = context.getSystemService(NsdManager::class.java)
  private val main = Handler(Looper.getMainLooper())
  val servers = mutableMapOf<String, String>()
  private var listener: Discovery? = null

  fun start() {
    listener = Discovery().also { manager.discoverServices("_nitroui._tcp", NsdManager.PROTOCOL_DNS_SD, it) }
  }

  fun stop() {
    listener?.let { runCatching { manager.stopServiceDiscovery(it) } }
    listener = null
    servers.clear()
  }

  private inner class Discovery : NsdManager.DiscoveryListener {
    private val pending = linkedMapOf<String, NsdServiceInfo>()
    private var resolving = false
    override fun onDiscoveryStarted(type: String) {}
    override fun onDiscoveryStopped(type: String) {}
    override fun onStartDiscoveryFailed(type: String, error: Int) {}
    override fun onStopDiscoveryFailed(type: String, error: Int) {}
    override fun onServiceFound(info: NsdServiceInfo) {
      main.post {
        pending[info.serviceName] = info
        next()
      }
    }
    override fun onServiceLost(info: NsdServiceInfo) {
      main.post {
        pending.remove(info.serviceName)
        if (listener === this && servers.remove(info.serviceName) != null) {
          changed()
        }
      }
    }
    @Suppress("DEPRECATION")
    private fun next() {
      if (listener === this && !resolving && pending.isNotEmpty()) {
        resolving = true
        manager.resolveService(pending.values.first(), object : NsdManager.ResolveListener {
          override fun onResolveFailed(info: NsdServiceInfo, error: Int) = done(info, null)
          override fun onServiceResolved(info: NsdServiceInfo) {
            val ip = if (android.os.Build.VERSION.SDK_INT >= 34) {
              info.hostAddresses.firstOrNull { it is java.net.Inet4Address }
            } else {
              info.host
            }
            done(info, addressLink("${ip?.hostAddress}:${info.port}"))
          }
        })
      }
    }
    private fun done(info: NsdServiceInfo, link: String?) {
      main.post {
        resolving = false
        if (listener === this && pending.remove(info.serviceName) != null && link != null && serverFromLink(link) != null) {
          servers[info.serviceName] = link
          changed()
        }
        next()
      }
    }
  }
}
