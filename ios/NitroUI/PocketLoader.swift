#if DEBUG
// NitroUIDev builds in Swift 5 mode; its immutable DevBundleLoad lacks Sendable.
@preconcurrency import NitroUIDev
import NitroUIRuntime
import UIKit

@MainActor
final class PocketLoader: DevLoader {
  static let shared = PocketLoader()
  private weak var scene: UIWindowScene?
  private var prompt: UIWindow?
  private var runtime: JSRuntime?
  private var mount: (() -> Void)?
  private var download: Task<Void, Never>?

  func bind(to scene: UIWindowScene) {
    self.scene = scene
    DevLauncher.bind(to: scene)
  }

  func unbind(from scene: UIWindowScene) {
    download?.cancel()
    dismissPrompt()
    DevLauncher.unbind(from: scene)
    self.scene = nil
  }

  func handleMemoryPressure() {
    runtime?.handleMemoryPressure()
  }

  func showLauncher(onAppLoaded: @escaping () -> Void) {
    mount = onAppLoaded
    download?.cancel()
    // The SDK also routes reloads and selections from the dev menu here.
    DevLauncher.show { [weak self] address, cached in
      guard let server = URL(string: address) else { return }
      self?.load(server, cached: cached)
    }
  }

  func confirm(_ url: URL) {
    guard let link = PocketLink(url) else {
      alert("QR incompatível", "Use o QR do Pocket Go em uma rede local.")
      return
    }
    let note = link.version == "0.4.0" ? "Compatibilidade experimental com 0.4.0.\n" : ""
    alert("Abrir projeto?", "\(link.server.absoluteString)\n\(note)Só execute código de um computador de confiança.") {
      self.load(link.server, cached: false)
    }
  }

  private func alert(_ title: String, _ message: String, accept: (() -> Void)? = nil) {
    guard let scene, prompt == nil else { return }
    let window = UIWindow(windowScene: scene)
    window.windowLevel = .alert + 1
    let presenter = UIViewController()
    window.rootViewController = presenter
    prompt = window
    window.makeKeyAndVisible()
    let dialog = UIAlertController(title: title, message: message, preferredStyle: .alert)
    dialog.addAction(UIAlertAction(title: accept == nil ? "OK" : "Cancelar", style: .cancel) { _ in
      self.dismissPrompt()
    })
    if let accept {
      dialog.addAction(UIAlertAction(title: "Abrir", style: .default) { _ in
        self.dismissPrompt()
        accept()
      })
    }
    presenter.present(dialog, animated: true)
  }

  private func dismissPrompt() {
    prompt?.isHidden = true
    prompt = nil
  }

  private func load(_ server: URL, cached: Bool) {
    download?.cancel()
    DevLauncher.hide()
    DevLauncher.showLoading()
    download = Task {
      do {
        let bundle = try await DevBundleLoader.load(from: server.absoluteString, useSavedBundle: cached)
        defer { DevBundleLoader.discard(bundle) }
        try Task.checkCancellation()
        let next = JSRuntime()
        let client: URL
        let saved: Bool
        switch bundle {
        case .ready(let file, _, let fromCache):
          client = file
          saved = fromCache
        case .buildError(let file, _, _):
          client = file
          saved = false
        }
        guard cached || !saved else { throw URLError(.notConnectedToInternet) }
        let delegate = scene?.delegate as? NitroUISceneDelegate
        delegate?.window?.isHidden = true
        delegate?.window = nil
        runtime = next
        DevLauncher.prepareSession(serverURL: server.absoluteString, fromCache: saved)
        _ = try next.runJavaScript(fromFileURL: client, sourceURL: server.appendingPathComponent("client.js"))
        switch bundle {
        case .ready(_, let app, _):
          _ = try next.runJavaScript(fromFileURL: app, sourceURL: server.appendingPathComponent("app.js"))
          DevLauncher.markAppLoaded()
          mount?()
        case .buildError(_, let title, let message):
          DevLauncher.showBuildError(message, title: title)
        }
        DevLauncher.hideLoading()
      } catch {
        guard !Task.isCancelled else { return }
        DevLauncher.hideLoading()
        showLauncher(onAppLoaded: mount ?? {})
        alert("Falha ao abrir \(server.absoluteString)", error.localizedDescription)
      }
    }
  }
}
#endif
