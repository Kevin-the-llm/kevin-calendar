// What the app's connection to home trusts: the CA certificates installed on
// the phone, once the person turns that on, or else the public CAs.
import 'dart:convert';

class ServerCas {
  const ServerCas({this.usesPhoneCas = false, this.pems = const [], this.names = const []});

  /// Reads the answer of the Android side (ServerCa.kt).
  factory ServerCas.fromAndroid(Map<String, Object?> answer) => ServerCas(
    usesPhoneCas: answer['usesPhoneCas'] as bool,
    pems: (answer['pems'] as List).cast<String>(),
    names: (answer['names'] as List).cast<String>(),
  );

  /// True when "Trust certificates installed on this phone" is on.
  final bool usesPhoneCas;

  /// The phone's installed CA certificates. Empty while the switch is off.
  final List<String> pems;

  /// Each installed CA's subject, like CN=homeserver-internal-ca.
  final List<String> names;

  /// The only CAs to trust, or null for the public CAs.
  List<int>? trustedPem() => pems.isEmpty ? null : utf8.encode(pems.join());
}

/// A CA certificate installed on the phone can't be used by the app's TLS.
class PhoneCasRefused implements Exception {
  const PhoneCasRefused();
}
