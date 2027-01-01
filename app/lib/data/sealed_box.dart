/// Files that only this app on this phone can open. SealedBox.kt and
/// SealedBox.swift seal them, with a key that stays on the phone.
abstract class SealedBox {
  Future<String?> read(String name);

  /// Null deletes it.
  Future<void> write(String name, String? text);

  /// Deletes everything, and the key.
  Future<void> clear();
}

/// For the tests.
class MemorySealedBox implements SealedBox {
  final files = <String, String>{};

  @override
  Future<String?> read(String name) async => files[name];

  @override
  Future<void> write(String name, String? text) async {
    if (text == null) {
      files.remove(name);
    } else {
      files[name] = text;
    }
  }

  @override
  Future<void> clear() async => files.clear();
}
