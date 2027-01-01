import CryptoKit
import Foundation

/// A name that could leave the folder. Some hold an id from the server.
struct NotAFileName: Error {}

/// A folder with one sealed file for each name. Use it on one thread at a time.
final class SealedBox {
  private let folder: URL
  private let sealer: Sealer

  init(folderName: String) {
    let appFolder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    folder = appFolder.appendingPathComponent(folderName, isDirectory: true)
    sealer = Sealer(keyName: "kevincalendar-\(folderName)")
  }

  /// Nil when there is no such file, or when it can't be opened any more.
  func read(_ name: String) throws -> String? {
    let file = try fileFor(name)
    if !FileManager.default.fileExists(atPath: file.path) { return nil }
    let sealed = try Data(contentsOf: file)
    do {
      return String(data: try sealer.open(sealed), encoding: .utf8)
    } catch is CryptoKitError {
      return nil
    }
  }

  /// Saves [text], or deletes the file when it is nil.
  func write(_ name: String, _ text: String?) throws {
    let file = try fileFor(name)
    guard let text else {
      if FileManager.default.fileExists(atPath: file.path) {
        try FileManager.default.removeItem(at: file)
      }
      return
    }
    try makeFolder()
    let sealed = try sealer.seal(Data(text.utf8))
    try sealed.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
  }

  /// Deletes every file, and the key.
  func clear() throws {
    if FileManager.default.fileExists(atPath: folder.path) {
      try FileManager.default.removeItem(at: folder)
    }
    try sealer.deleteKey()
  }

  /// What the app stores stays on the iPhone, so its backups leave the folder out.
  private func makeFolder() throws {
    if FileManager.default.fileExists(atPath: folder.path) { return }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var noBackup = URLResourceValues()
    noBackup.isExcludedFromBackup = true
    var folderToMark = folder
    try folderToMark.setResourceValues(noBackup)
  }

  private func fileFor(_ name: String) throws -> URL {
    let safeName = "^[A-Za-z0-9_-][A-Za-z0-9._-]{0,99}\\z"
    if name.range(of: safeName, options: .regularExpression) == nil { throw NotAFileName() }
    return folder.appendingPathComponent(name)
  }
}
