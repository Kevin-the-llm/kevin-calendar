import Flutter
import UIKit

/// Starts the app's one Flutter engine. The screen and the background sync both use
/// it, so there is one login and one copy of the calendar. It runs Dart's main(),
/// also when iOS starts the app without a screen.
@main
@objc class AppDelegate: FlutterAppDelegate {
  let engine = FlutterEngine(name: "calendar")

  /// The line to Dart. It needs an engine that runs.
  private(set) var bridge: Bridge!

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    engine.run()
    GeneratedPluginRegistrant.register(with: engine)
    bridge = Bridge(engine: engine)
    BackgroundSync.register { [bridge] whenDone in bridge!.sync(whenDone: whenDone) }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
