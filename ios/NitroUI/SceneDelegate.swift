import NitroUIRuntime
import UIKit

final class SceneDelegate: NitroUISceneDelegate {
  #if DEBUG
  private var pendingLink: URL?

  override func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
                      options connectionOptions: UIScene.ConnectionOptions) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    pendingLink = connectionOptions.urlContexts.first?.url
  }

  override func sceneDidBecomeActive(_ scene: UIScene) {
    super.sceneDidBecomeActive(scene)
    presentLink()
  }

  // No super call: the link is for the launcher, not for the project on screen.
  override func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
    pendingLink = contexts.first?.url
    if scene.activationState == .foregroundActive {
      presentLink()
    }
  }

  private func presentLink() {
    guard let link = pendingLink else { return }
    pendingLink = nil
    PocketLoader.shared.confirm(link)
  }
  #endif
}
