import Flutter
import UIKit

/// A call from Dart without something that it needs.
struct MissingArgument: Error {}

/// Answers the calls from Dart (lib/platform/), and calls Dart. Android's side is
/// Bridge.kt. What only Android has is not implemented here.
final class Bridge {
  private let engine: FlutterEngine
  private let channel: FlutterMethodChannel
  private let diskQueue = DispatchQueue(label: "calendar.disk")
  private let secrets = SealedBox(folderName: "secrets")
  private let calendarCopy = SealedBox(folderName: "calendar")
  private let reminders: Reminders
  private let notices = Notices()
  private let files = CalendarFiles()

  init(engine: FlutterEngine) {
    self.engine = engine
    channel = FlutterMethodChannel(
      name: "io.github.kevin_the_llm.kevincalendar/platform",
      binaryMessenger: engine.binaryMessenger)
    reminders = Reminders(box: calendarCopy)
    reminders.onOpen = { [weak self] reminder in self?.openEvent(of: reminder) }
    channel.setMethodCallHandler { [weak self] call, result in self?.answer(call, result) }
  }

  /// Asks Dart to get what is new at home. Calls [whenDone] whatever comes of it.
  func sync(whenDone: @escaping () -> Void) {
    channel.invokeMethod("sync", arguments: nil) { _ in whenDone() }
  }

  /// Opens the import for a file that another app shared. Dart gets nil for one that
  /// can't be read.
  func openFile(_ place: URL) {
    diskQueue.async {
      let file = try? CalendarFiles.read(place)
      CalendarFiles.deleteIfCopy(place)
      DispatchQueue.main.async { self.channel.invokeMethod("openFile", arguments: file) }
    }
  }

  /// Opens the event of a reminder that was tapped. Dart ignores unknown ones.
  private func openEvent(of reminder: Reminder) {
    channel.invokeMethod(
      "openEvent", arguments: ["event_id": reminder.eventId, "start": reminder.start])
  }

  private func answer(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "readSecret":
      answerFromDisk(result) { try self.secrets.read(nameIn(arguments)) }
    case "writeSecret":
      answerFromDisk(result) {
        try self.secrets.write(nameIn(arguments), arguments["value"] as? String)
        return nil
      }
    case "readSealed":
      answerFromDisk(result) { try self.calendarCopy.read(nameIn(arguments)) }
    case "writeSealed":
      answerFromDisk(result) {
        try self.calendarCopy.write(nameIn(arguments), arguments["text"] as? String)
        return nil
      }
    case "clearSealed":
      answerFromDisk(result) {
        BackgroundSync.stop()
        self.reminders.clear()
        try self.calendarCopy.clear()
        return nil
      }
    case "planReminders":
      answerFromDisk(result) {
        try self.reminders.plan(Reminder.readList(arguments["reminders"]))
        BackgroundSync.planNext()
        return nil
      }
    case "noticeState":
      notices.readState { result($0) }
    case "askForNotices":
      askForNotices(result)
    case "deviceFacts":
      result(describeDevice())
    case "chooseFile":
      chooseFile(result)
    case "saveFile":
      saveFile(arguments, result)
    case "openKevinTasks":
      openWebsite(arguments["website"] as? String, result)
    #if DEBUG
      // Only the QA test asks these two.
      case "countShownReminders":
        reminders.countShown { result($0) }
      case "allowQuietNotices":
        notices.allowQuietly { result(nil) }
    #endif
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func askForNotices(_ result: @escaping FlutterResult) {
    notices.ask {
      // iOS refuses reminders until the person has said yes.
      self.answerFromDisk(result) {
        try self.reminders.planAgain()
        return nil
      }
    }
  }

  private func chooseFile(_ result: @escaping FlutterResult) {
    guard let screen = engine.viewController else { return result(nil) }
    files.choose(on: screen) { place in
      guard let place else { return result(nil) }
      self.answerFromDisk(result) {
        defer { CalendarFiles.deleteIfCopy(place) }
        return try CalendarFiles.read(place)
      }
    }
  }

  /// Answers whether the file is saved.
  private func saveFile(_ arguments: [String: Any], _ result: @escaping FlutterResult) {
    guard let screen = engine.viewController else { return result(false) }
    do {
      guard let bytes = arguments["bytes"] as? FlutterStandardTypedData else {
        throw MissingArgument()
      }
      try files.save(bytes.data, name: nameIn(arguments), on: screen) { result($0) }
    } catch {
      answerFailure(result, error)
    }
  }

  /// Opens the website of Kevin Tasks, which has no iPhone app. Answers whether it opened.
  private func openWebsite(_ address: String?, _ result: @escaping FlutterResult) {
    guard let address, let website = URL(string: address), website.scheme == "https" else {
      return result(false)
    }
    UIApplication.shared.open(website) { result($0) }
  }

  private func describeDevice() -> [String: String] {
    let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
    return [
      "app_version": version ?? "unknown",
      "platform": "ios \(UIDevice.current.systemVersion) \(UIDevice.current.model)",
    ]
  }

  /// Runs [work] off the main thread, because it reads or writes files.
  private func answerFromDisk(_ result: @escaping FlutterResult, _ work: @escaping () throws -> Any?) {
    diskQueue.async {
      do {
        let answer = try work()
        DispatchQueue.main.async { result(answer) }
      } catch {
        DispatchQueue.main.async { self.answerFailure(result, error) }
      }
    }
  }

  /// Tells Dart that a call failed. Only the kind of the error: its words could hold
  /// private data.
  private func answerFailure(_ result: FlutterResult, _ error: Error) {
    let errorName = String(describing: type(of: error))
    NSLog("A call from Dart failed: %@", errorName)
    result(FlutterError(code: "platform", message: errorName, details: nil))
  }
}

private func nameIn(_ arguments: [String: Any]) throws -> String {
  guard let name = arguments["name"] as? String else { throw MissingArgument() }
  return name
}
