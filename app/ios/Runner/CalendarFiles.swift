import Flutter
import UIKit
import UniformTypeIdentifiers

/// The file can't be used, because it is larger than home takes.
struct FileTooLarge: Error {}

/// Calendar files that the person chooses, saves, or shares from another app. iOS's
/// own file window gives the app a copy of the one file only.
final class CalendarFiles: NSObject, UIDocumentPickerDelegate {
  private static let mostBytes = 10 * 1024 * 1024

  /// Waits for the file window. Gets the place, or nil when they went back.
  private var whenPicked: ((URL?) -> Void)?

  /// Lets the person choose a file.
  func choose(on screen: UIViewController, whenPicked: @escaping (URL?) -> Void) {
    // Many apps don't know the type of an .ics file, so every file can be chosen.
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
    show(picker, on: screen, whenPicked: whenPicked)
  }

  /// Lets the person say where a file goes. Gives whether it was saved.
  func save(
    _ bytes: Data, name: String, on screen: UIViewController, whenDone: @escaping (Bool) -> Void
  ) throws {
    // Only the last part, so that a name with slashes stays in the folder.
    let fileName = (name as NSString).lastPathComponent
    let copy = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
    try bytes.write(to: copy)
    let picker = UIDocumentPickerViewController(forExporting: [copy], asCopy: true)
    show(picker, on: screen) { place in
      try? FileManager.default.removeItem(at: copy)
      whenDone(place != nil)
    }
  }

  private func show(
    _ picker: UIDocumentPickerViewController, on screen: UIViewController,
    whenPicked: @escaping (URL?) -> Void
  ) {
    finish(nil)
    self.whenPicked = whenPicked
    picker.delegate = self
    screen.present(picker, animated: true)
  }

  private func finish(_ place: URL?) {
    let waiting = whenPicked
    whenPicked = nil
    waiting?(place)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    finish(urls.first)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finish(nil)
  }

  /// Returns the name and bytes of a file, for Dart. Throws when it can't be read.
  static func read(_ place: URL) throws -> [String: Any] {
    let isOutside = place.startAccessingSecurityScopedResource()
    defer { if isOutside { place.stopAccessingSecurityScopedResource() } }
    let size = try place.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
    if size > mostBytes { throw FileTooLarge() }
    let bytes = try Data(contentsOf: place)
    return ["name": place.lastPathComponent, "bytes": FlutterStandardTypedData(bytes: bytes)]
  }

  /// iOS puts its copies in a folder whose name ends in "Inbox", and leaves them there.
  static func deleteIfCopy(_ place: URL) {
    let folderName = place.deletingLastPathComponent().lastPathComponent
    if folderName.hasSuffix("Inbox") { try? FileManager.default.removeItem(at: place) }
  }
}
