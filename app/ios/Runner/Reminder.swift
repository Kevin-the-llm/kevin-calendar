import Foundation

/// A reminder as Dart planned it (lib/platform/reminder_watch.dart).
struct Reminder: Codable {
  let key: String
  /// When to ring, in milliseconds since 1970, like the other times.
  let at: Int64
  let eventId: String
  /// What Dart finds the event with. For an all-day event it is no moment.
  let start: Int64
  /// From when it is too late to ring.
  let overAt: Int64
  let title: String
  let text: String

  enum CodingKeys: String, CodingKey {
    case key, at, start, title, text
    case eventId = "event_id"
    case overAt = "over_at"
  }

  /// Reads the list that Dart sends.
  static func readList(_ list: Any?) throws -> [Reminder] {
    guard let list = list as? [[String: Any]] else { throw MissingArgument() }
    let json = try JSONSerialization.data(withJSONObject: list)
    return try JSONDecoder().decode([Reminder].self, from: json)
  }
}
