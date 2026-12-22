package com.example.pocketgo

import android.app.AlertDialog
import android.content.Intent
import android.os.Bundle
import com.margelo.nitro.dev.HybridDevBundles
import androidx.appcompat.app.AppCompatActivity
import com.journeyapps.barcodescanner.*
import android.widget.*
import android.view.*
import com.margelo.nitroui.runtime.NitroActivity

class ScannerActivity : CaptureActivity()

class ProjectActivity : NitroActivity() {
  override fun onCreate(savedInstanceState: Bundle?) {
    val link = intent.getStringExtra("project")
    val server = link?.let(::serverFromLink)
    if (server != null && savedInstanceState == null) {
      HybridDevBundles.openAfterRestart(server, false)
    }
    super.onCreate(savedInstanceState)
    val menu = Button(this).apply {
      text = "•••"
      contentDescription = "Menu do Pocket Go"
      setOnClickListener {
        PopupMenu(context, this).apply {
          menu.add("Voltar ao Pocket Go").setOnMenuItemClickListener {
            finish()
            true
          }
          menu.add("Recarregar").setOnMenuItemClickListener {
            com.margelo.nitro.renderer.HybridApplication.reloadRuntime()
            true
          }
          show()
        }
      }
    }
    val size = (48 * resources.displayMetrics.density).toInt()
    // NitroUI requires a single child inside android.R.id.content.
    (window.decorView as FrameLayout).addView(menu, FrameLayout.LayoutParams(size, size, Gravity.END or Gravity.TOP).apply {
      topMargin = size
    })
  }
}

class MainActivity : AppCompatActivity() {
  private var prompt: AlertDialog? = null
  private val recent by lazy { getSharedPreferences("projects", MODE_PRIVATE) }
  private val network by lazy { PocketNetwork(this) { render() } }
  private val scanner = registerForActivityResult(ScanContract()) { result ->
    result.contents?.let { confirm(it) }
    if (result.originalIntent?.getBooleanExtra("MISSING_CAMERA_PERMISSION", false) == true) {
      Toast.makeText(this, "Permita a câmera ou insira o endereço manualmente.", Toast.LENGTH_LONG).show()
    }
  }

  override fun onStart() {
    super.onStart()
    render()
    network.start()
  }

  override fun onStop() {
    network.stop()
    super.onStop()
  }

  private fun history() = recent.getString("links", "").orEmpty().lines().filter { serverFromLink(it) != null }

  private fun render() {
    val links = history()
    val home = PocketHome(this)
    home.header(links.isEmpty()) {
      AlertDialog.Builder(this).setTitle("Pocket Go · NitroUI 0.6.1")
        .setItems(arrayOf("Limpar cache de projetos", "Limpar recentes")) { _, index ->
          if (index == 0) {
            val cleared = cacheDir.resolve("NitroUIDev/Bundles").deleteRecursively()
            Toast.makeText(this, if (cleared) "Cache limpo" else "Erro ao limpar cache", Toast.LENGTH_SHORT).show()
          } else {
            recent.edit().clear().apply()
            render()
          }
        }.show()
    }
    home.actions({
      scanner.launch(ScanOptions().setCaptureActivity(ScannerActivity::class.java)
        .setDesiredBarcodeFormats(ScanOptions.QR_CODE).setOrientationLocked(false)
        .setBeepEnabled(false).setPrompt("Aponte para o QR do Pocket Go"))
    }, {
      val input = EditText(this).apply { hint = "192.168.1.20:8081"; isSingleLine = true }
      AlertDialog.Builder(this).setTitle("Endereço do projeto").setView(input)
        .setNegativeButton("Cancelar", null).setPositiveButton("Continuar") { _, _ ->
          val raw = input.text.toString().trim()
          confirm(if (raw.startsWith("pocketgo:")) raw else addressLink(raw))
        }.show()
    })
    home.section("Na rede")
    if (network.servers.isEmpty()) {
      home.note("Nenhum servidor encontrado. Use o QR do terminal.")
    }
    for ((name, link) in network.servers) {
      home.project(name, link) { confirm(link) }
    }
    val expanded = recent.getBoolean("expanded", true)
    home.section(if (expanded) "Recentes  ▴" else "Recentes  ▾") {
      recent.edit().putBoolean("expanded", !expanded).apply()
      render()
    }
    if (expanded) {
      if (links.isEmpty()) {
        home.note("Os projetos que você abrir aparecerão aqui.")
      }
      for (link in links) {
        home.project(recent.getString(link, null) ?: "NitroUI ${link.substringAfterLast('/')}", link) { confirm(link) }
      }
    }
    setContentView(home)
    home.requestApplyInsets()
  }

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
          val name = network.servers.entries.firstOrNull { it.value == link }?.key
          val update = recent.edit()
          if (name != null) {
            update.putString(link, name)
          }
          update.putString("links", (listOf(link) + history()).distinct().take(10).joinToString("\n")).apply()
          startActivity(Intent(this, ProjectActivity::class.java).putExtra("project", link))
        }
    }
    prompt = dialog.show()
  }

  override fun onDestroy() {
    prompt?.dismiss()
    super.onDestroy()
  }
}

internal fun addressLink(raw: String): String {
  val address = raw.removePrefix("http://").removeSuffix("/")
  if (address.count { it == ':' } != 1 || '/' in address) {
    return ""
  }
  return "pocketgo://open/${address.replace(':', '/')}/0.6.1"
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
