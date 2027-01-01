import BackgroundTasks

/// Now and then asks home what changed and plans the reminders again. That is how an
/// iPhone whose app is closed hears of an event that someone else made. iOS decides
/// when, and runs it more often for an app that is used a lot.
enum BackgroundSync {
  /// Info.plist lists it too.
  private static let identifier = "io.github.kevin-the-llm.kevincalendar.sync"
  private static let oneHour: TimeInterval = 60 * 60

  /// Says what to do when iOS gives the app time. iOS wants this before the app has
  /// started. [sync] has to call what it gets when it is done.
  static func register(_ sync: @escaping (@escaping () -> Void) -> Void) {
    BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
      planNext()
      var isOver = false
      func finish(success: Bool) {
        if isOver { return }
        isOver = true
        task.setTaskCompleted(success: success)
      }
      // iOS ends the app if it isn't told in time that the task is over.
      task.expirationHandler = { finish(success: false) }
      sync { finish(success: true) }
    }
  }

  /// Asks for the next time, in place of one that was asked for before.
  static func planNext() {
    let request = BGAppRefreshTaskRequest(identifier: identifier)
    request.earliestBeginDate = Date(timeIntervalSinceNow: oneHour)
    do {
      try BGTaskScheduler.shared.submit(request)
    } catch {
      // In the simulator, or when the person turned background refresh off.
      NSLog("No background sync: %@", String(describing: error))
    }
  }

  static func stop() {
    BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
  }
}
