// Small secrets: Kevin's renewal key and the server's addresses. On a phone
// they are sealed with a key that stays there (Vault.kt, SealedBox.swift). On the
// web and in tests they live in memory only.

abstract class SecretStore {
  Future<String?> read(String name);

  /// Null removes it.
  Future<void> write(String name, String? value);
}

class MemorySecretStore implements SecretStore {
  final _values = <String, String>{};

  @override
  Future<String?> read(String name) async => _values[name];

  @override
  Future<void> write(String name, String? value) async {
    if (value == null) {
      _values.remove(name);
    } else {
      _values[name] = value;
    }
  }
}
