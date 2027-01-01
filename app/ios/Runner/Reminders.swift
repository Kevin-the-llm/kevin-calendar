import Foundation
import UserNotifications

/// Hands the reminders to iOS, which rings them on time with the app closed and home
/// out of reach. The list is kept, to tell what iOS has already. Plan off the main
/// thread, because that reads files.
final class Reminders: NSObject, UNUserNotificationCenterDelegate {
  private static let fileName = "reminders"
  private static let category = "reminder"
  private static let snoozeAction = "snooze"
  private static let snoozeSeconds: TimeInterval = 10 * 60
  /// Where a notification keeps its reminder, as JSON.
  private static let reminderField = "reminder"

  private let center = UNUserNotificationCenter.current()
  private let box: SealedBox

  /// Called when the person taps a reminder.
  var onOpen: ((Reminder) -> Void)?

  init(box: SealedBox) {
    self.box = box
    super.init()
    center.delegate = self
    center.setNotificationCategories([makeCategory()])
  }

  /// Takes a new list from Dart in place of the old one.
  func plan(_ reminders: [Reminder]) throws {
    let oldKeys = Set(try readPlanned().map { $0.key })
    let newKeys = Set(reminders.map { $0.key })
    let json = try JSONEncoder().encode(reminders)
    try box.write(Self.fileName, String(decoding: json, as: UTF8.self))
    center.removePendingNotificationRequests(withIdentifiers: Array(oldKeys.subtracting(newKeys)))
    let now = millisecondsNow()
    for reminder in reminders {
      // iOS has rung a due one if the old list had it.
      let isNewAndDue = reminder.overAt > now && !oldKeys.contains(reminder.key)
      if reminder.at > now || isNewAndDue { try handOver(reminder, now: now) }
    }
  }

  /// Hands over the kept list again, once the person allows notifications.
  func planAgain() throws {
    let now = millisecondsNow()
    for reminder in try readPlanned() {
      if reminder.at > now { try handOver(reminder, now: now) }
    }
  }

  /// Forgets everything, for a sign-out. The list goes with the rest of the box.
  func clear() {
    center.removeAllPendingNotificationRequests()
    center.removeAllDeliveredNotifications()
  }

  func countShown(_ whenCounted: @escaping (Int) -> Void) {
    center.getDeliveredNotifications { shown in
      DispatchQueue.main.async { whenCounted(shown.count) }
    }
  }

  private func readPlanned() throws -> [Reminder] {
    guard let text = try box.read(Self.fileName) else { return [] }
    return try JSONDecoder().decode([Reminder].self, from: Data(text.utf8))
  }

  /// One with the same key replaces what iOS had for it.
  private func handOver(_ reminder: Reminder, now: Int64) throws {
    let content = UNMutableNotificationContent()
    content.title = reminder.title
    content.body = reminder.text
    content.sound = .default
    content.categoryIdentifier = Self.category
    content.userInfo = [Self.reminderField: try JSONEncoder().encode(reminder)]
    // iOS takes no wait of zero.
    let wait = max(Double(reminder.at - now) / 1000, 0.1)
    ring(key: reminder.key, content: content, after: wait)
  }

  private func ring(key: String, content: UNNotificationContent, after wait: TimeInterval) {
    let trigger = UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)
    // iOS refuses it while notifications are not allowed. planAgain follows then.
    center.add(UNNotificationRequest(identifier: key, content: content, trigger: trigger))
  }

  private func makeCategory() -> UNNotificationCategory {
    let snooze = UNNotificationAction(identifier: Self.snoozeAction, title: "Snooze")
    // When the person hides previews, a locked iPhone shows only "Reminder".
    return UNNotificationCategory(
      identifier: Self.category, actions: [snooze], intentIdentifiers: [],
      hiddenPreviewsBodyPlaceholder: "Reminder")
  }

  private func millisecondsNow() -> Int64 {
    Int64(Date().timeIntervalSince1970 * 1000)
  }

  /// Without this iOS shows nothing while the app is open.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .list, .sound])
  }

  /// A tap on a reminder, or on its button.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let request = response.notification.request
    if response.actionIdentifier == Self.snoozeAction {
      // Its own key, because a new plan must not take it away.
      let key = request.identifier.hasPrefix("snoozed ") ? request.identifier : "snoozed \(request.identifier)"
      ring(key: key, content: request.content, after: Self.snoozeSeconds)
    } else if let json = request.content.userInfo[Self.reminderField] as? Data,
      let reminder = try? JSONDecoder().decode(Reminder.self, from: json)
    {
      onOpen?(reminder)
    }
    completionHandler()
  }
}
