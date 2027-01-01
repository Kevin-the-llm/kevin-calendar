// The phone's SecretStore and SealedBox. Vault.kt and SealedBox.kt seal the values
// with keys made in the Android Keystore, and SealedBox.swift with keys in the
// iPhone's keychain.
import '../data/sealed_box.dart';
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

class PhoneSealedBox implements SealedBox {
  const PhoneSealedBox();

  @override
  Future<String?> read(String name) =>
      platformChannel.invokeMethod<String>('readSealed', {'name': name});

  @override
  Future<void> write(String name, String? text) =>
      platformChannel.invokeMethod<void>('writeSealed', {'name': name, 'text': text});

  @override
  Future<void> clear() => platformChannel.invokeMethod<void>('clearSealed');
}
