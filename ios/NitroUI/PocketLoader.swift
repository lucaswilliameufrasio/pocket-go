#if DEBUG
// NitroUIDev builds in Swift 5 mode; its immutable DevBundleLoad lacks Sendable.
@preconcurrency import NitroUIDev
import NitroUIRuntime
import UIKit

private final class ProjectMenuWindow: UIWindow {
  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    let hit = super.hitTest(point, with: event)
    return hit === rootViewController?.view ? nil : hit
  }
}

@MainActor
final class PocketLoader: DevLoader {
  static let shared = PocketLoader()
  private weak var scene: UIWindowScene?
  private var prompt: UIWindow?
  private var runtime: JSRuntime?
  private var modules: [RuntimeModule] = []
  private var mount: (() -> Void)?
  private var download: Task<Void, Never>?
  private var home: UIWindow?
  private var selected: URL?
  private var selectedName: String?
  private var controls: UIWindow?

  func bind(to scene: UIWindowScene) {
    self.scene = scene
    DevLauncher.bind(to: scene)
    if mount != nil && selected == nil && home == nil {
      showHome()
    }
  }

  func unbind(from scene: UIWindowScene) {
    download?.cancel()
    dismissPrompt()
    home = nil
    controls = nil
    selected = nil
    DevLauncher.unbind(from: scene)
    self.scene = nil
  }

  func handleMemoryPressure() {
    runtime?.handleMemoryPressure()
  }

  func showLauncher(modules: [RuntimeModule], onAppLoaded: @escaping () -> Void) {
    self.modules = modules
    mount = onAppLoaded
    download?.cancel()
    guard selected != nil else {
      showHome()
      return
    }
    // Respect explicit reloads from the SDK while a project is running.
    DevLauncher.show { [weak self] address in
      guard let server = URL(string: address) else { return }
      self?.load(server)
    }
  }

  private func showHome() {
    guard let scene else { return }
    download?.cancel()
    DevLauncher.hideLoading()
    DevLauncher.hide()
    selected = nil
    controls = nil
    let delegate = scene.delegate as? NitroUISceneDelegate
    delegate?.window?.isHidden = true
    delegate?.window = nil
    runtime = nil
    let window = UIWindow(windowScene: scene)
    window.rootViewController = PocketHome(open: { [weak self] link, name in self?.confirm(link, name: name) })
    home = window
    window.makeKeyAndVisible()
  }

  private func showControls() {
    guard let scene else { return }
    let window = ProjectMenuWindow(windowScene: scene)
    window.windowLevel = .normal + 1
    let controller = UIViewController()
    window.rootViewController = controller
    let button = UIButton(type: .system)
    button.translatesAutoresizingMaskIntoConstraints = false
    button.backgroundColor = .secondarySystemBackground
    button.layer.cornerRadius = 16
    button.setImage(UIImage(systemName: "ellipsis"), for: .normal)
    button.accessibilityLabel = "Menu do Pocket Go"
    button.showsMenuAsPrimaryAction = true
    button.menu = UIMenu(children: [
      UIAction(title: "Voltar ao Pocket Go") { [weak self] _ in self?.showHome() },
      UIAction(title: "Recarregar") { [weak self] _ in
        if let url = self?.selected, let link = PocketLink(url) {
          self?.load(link.server)
        }
      }
    ])
    controller.view.addSubview(button)
    let safe = controller.view.safeAreaLayoutGuide
    NSLayoutConstraint.activate([
      button.topAnchor.constraint(equalTo: safe.topAnchor),
      button.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -6),
      button.widthAnchor.constraint(equalToConstant: 48),
      button.heightAnchor.constraint(equalToConstant: 44)
    ])
    controls = window
    window.isHidden = false
  }

  func confirm(_ url: URL, name: String? = nil) {
    guard let link = PocketLink(url) else {
      alert("QR incompatível", "Use o QR do Pocket Go em uma rede local.")
      return
    }
    let note = link.version == "0.4.0" ? "Compatibilidade experimental com 0.4.0.\n" : ""
    alert("Abrir projeto?", "\(link.server.absoluteString)\n\(note)Só execute código de um computador de confiança.") {
      self.selected = url
      self.selectedName = name
      self.load(link.server)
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

  private func load(_ server: URL) {
    download?.cancel()
    home = nil
    controls = nil
    DevLauncher.hide()
    DevLauncher.showLoading()
    download = Task {
      do {
        let bundle = try await DevBundleLoader.load(from: server.absoluteString)
        try Task.checkCancellation()
        let client: URL
        var bundleID: String?
        switch bundle {
        case .ready(_, _, .offline):
          // Opening a project means running what is on the computer now, never an old copy.
          throw URLError(.notConnectedToInternet)
        case .ready(let file, _, let origin):
          client = file
          if case .stored(let stored) = origin {
            bundleID = stored.id
          }
        case .buildError(let file, _, _):
          client = file
        }
        let next = JSRuntime(modules: modules)
        if runtime != nil {
          NitroUIAppDelegate.detachRoots()
        }
        let delegate = scene?.delegate as? NitroUISceneDelegate
        delegate?.window?.isHidden = true
        delegate?.window = nil
        runtime = next
        DevLauncher.prepareSession(serverURL: server.absoluteString, bundleID: bundleID, isOffline: false)
        _ = try next.runJavaScript(fromFileURL: client, sourceURL: server.appendingPathComponent("client.js"))
        switch bundle {
        case .ready(_, let app, _):
          _ = try next.runJavaScript(fromFileURL: app, sourceURL: server.appendingPathComponent("app.js"))
          DevLauncher.markAppLoaded()
          mount?()
          if let selected {
            PocketHome.remember(selected, name: selectedName ?? "")
          }
          showControls()
          do {
            // Unchanged files are not downloaded again the next time.
            try await DevBundleLoader.save(bundle, from: server.absoluteString)
          } catch {
            print("Could not cache Debug bundle:", error)
          }
        case .buildError(_, let title, let message):
          DevLauncher.showBuildError(message, title: title)
          showControls()
        }
        DevLauncher.hideLoading()
      } catch {
        guard !Task.isCancelled else { return }
        DevLauncher.hideLoading()
        showHome()
        alert("Falha ao abrir \(server.absoluteString)", error.localizedDescription)
      }
    }
  }
}
#endif
