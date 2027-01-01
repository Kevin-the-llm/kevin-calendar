import Flutter
import UIKit

/// The screen. It borrows the app's one Flutter engine (AppDelegate.swift).
class SceneDelegate: FlutterSceneDelegate {
  private var app: AppDelegate { UIApplication.shared.delegate as! AppDelegate }

  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    guard let windowScene = scene as? UIWindowScene else { return }
    let newWindow = UIWindow(windowScene: windowScene)
    newWindow.rootViewController = FlutterViewController(
      engine: app.engine, nibName: nil, bundle: nil)
    window = newWindow
    newWindow.makeKeyAndVisible()
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    openFile(in: connectionOptions.urlContexts)
  }

  override func sceneDidDisconnect(_ scene: UIScene) {
    super.sceneDidDisconnect(scene)
    // The engine goes on, and has one screen at a time.
    app.engine.viewController = nil
  }

  override func scene(_ scene: UIScene, openURLContexts urlContexts: Set<UIOpenURLContext>) {
    super.scene(scene, openURLContexts: urlContexts)
    openFile(in: urlContexts)
  }

  /// Opens the calendar file that another app shared, if there is one.
  private func openFile(in urlContexts: Set<UIOpenURLContext>) {
    guard let place = urlContexts.first?.url, place.isFileURL else { return }
    app.bridge.openFile(place)
  }
}
