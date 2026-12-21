package com.example.pocketgo

import android.app.AlertDialog
import android.content.Intent
import android.os.Bundle
import com.margelo.nitro.dev.HybridDevBundles
import com.margelo.nitro.renderer.HybridApplication
import com.margelo.nitroui.runtime.NitroActivity

class MainActivity : NitroActivity() {
  private var prompt: AlertDialog? = null

  override fun onCreate(savedInstanceState: Bundle?) {
    // The SDK accepts an unconfirmed server via this extra. Never forward external extras.
    val link = intent.dataString
    setIntent(Intent(this, MainActivity::class.java))
    super.onCreate(savedInstanceState)
    if (link != null) {
      window.decorView.post { confirm(link) }
    }
  }

  override fun onNewIntent(intent: Intent) {
    super.onNewIntent(Intent(this, MainActivity::class.java))
    intent.dataString?.let { confirm(it) }
  }

  private fun confirm(link: String) {
    prompt?.dismiss()
    val server = serverFromLink(link)
    val dialog = AlertDialog.Builder(this)
    if (server == null) {
      dialog.setTitle("QR incompatível").setMessage("Use o QR do Pocket Go na rede local.")
        .setPositiveButton("OK", null)
    } else {
      val warning = if (link.endsWith("/0.4.0")) "Compatibilidade experimental com 0.4.0.\n" else ""
      dialog.setTitle("Abrir projeto?")
        .setMessage("$server\n${warning}Só execute código de um computador de confiança.")
        .setNegativeButton("Cancelar", null)
        .setPositiveButton("Abrir") { _, _ ->
          HybridDevBundles.hideLauncher()
          HybridDevBundles.openAfterRestart(server, false)
          HybridApplication.reloadRuntime()
        }
    }
    prompt = dialog.show()
  }

  override fun onDestroy() {
    prompt?.dismiss()
    super.onDestroy()
  }
}

internal fun serverFromLink(link: String): String? {
  val match = Regex("""pocketgo://open/([0-9.]{7,15})/([1-9][0-9]{3,4})/(0\.6\.1|0\.4\.0)""")
    .matchEntire(link) ?: return null
  val (host, port) = match.destructured
  val ip = host.split('.').map { it.toIntOrNull() ?: return null }
  if (port.toInt() !in 1024..65535 || ip.size != 4 || ip.any { it !in 0..255 } ||
      ip.joinToString(".") != host) {
    return null
  }
  val local = ip[0] == 10 || (ip[0] == 172 && ip[1] in 16..31) ||
    (ip[0] == 192 && ip[1] == 168) || host == "127.0.0.1"
  return if (local) "http://$host:$port" else null
}
