import UIKit
import UserNotifications

/// Whether the app may show notifications. iOS asks the person once.
final class Notices {
  private let center = UNUserNotificationCenter.current()

  /// Gives one of the names of NoticeState in lib/platform/notices.dart.
  func readState(_ whenRead: @escaping (String) -> Void) {
    center.getNotificationSettings { settings in
      let state: String
      switch settings.authorizationStatus {
      case .notDetermined: state = "canAsk"
      case .denied: state = "blocked"
      default: state = "on"
      }
      DispatchQueue.main.async { whenRead(state) }
    }
  }

  /// Shows iOS's question the first time, and after that the app's settings in iOS.
  func ask(whenDone: @escaping () -> Void) {
    readState { state in
      if state == "canAsk" {
        self.center.requestAuthorization(options: [.alert, .sound]) { _, _ in
          DispatchQueue.main.async { whenDone() }
        }
        return
      }
      UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
      whenDone()
    }
  }

  #if DEBUG
    /// Allows notifications without a question, which the QA test can't answer.
    func allowQuietly(whenDone: @escaping () -> Void) {
      center.requestAuthorization(options: [.alert, .provisional]) { _, _ in
        DispatchQueue.main.async { whenDone() }
      }
    }
  #endif
}
