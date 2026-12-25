// Android's SecretStore. Vault.kt seals the values with a key made in the
// Android Keystore.
import '../data/secret_store.dart';
import 'channel.dart';

class VaultSecretStore implements SecretStore {
  const VaultSecretStore();

  @override
  Future<String?> read(String name) =>
      platformChannel.invokeMethod<String>('readSecret', {'name': name});

  @override
  Future<void> write(String name, String? value) =>
      platformChannel.invokeMethod<void>('writeSecret', {'name': name, 'value': value});
}
