// The time zone that the device's own clock is in, and the one that the person
// doesn't want the calendar in.
import 'channel.dart';
import 'device_zone_none.dart' if (dart.library.js_interop) 'device_zone_web.dart' as browser;
import 'vault.dart';

class DeviceZone {
  const DeviceZone(this.name, this.offset);

  /// Like "Europe/Paris".
  final String name;

  /// How far its clocks are ahead of UTC now.
  final Duration offset;
}

abstract class DeviceZones {
  /// Null when the device doesn't say where it is.
  Future<DeviceZone?> read();

  /// The zone that the person said no to on this device.
  Future<String?> readDeclined();

  /// Null forgets it.
  Future<void> writeDeclined(String? name);
}

/// This build's way. Tests put another one here.
DeviceZones deviceZones = onAndroid ? const _AndroidZones() : const _BrowserZones();

class _AndroidZones implements DeviceZones {
  const _AndroidZones();

  static const _declinedKey = 'declined.time_zone';

  @override
  Future<DeviceZone?> read() async {
    final zone = await platformChannel.invokeMapMethod<String, Object>('timeZone');
    if (zone == null) return null;
    final offset = Duration(milliseconds: zone['offset_milliseconds']! as int);
    return DeviceZone(zone['name']! as String, offset);
  }

  @override
  Future<String?> readDeclined() => const VaultSecretStore().read(_declinedKey);

  @override
  Future<void> writeDeclined(String? name) => const VaultSecretStore().write(_declinedKey, name);
}

class _BrowserZones implements DeviceZones {
  const _BrowserZones();

  @override
  Future<DeviceZone?> read() async {
    final name = browser.readZoneName();
    return name == null ? null : DeviceZone(name, DateTime.now().timeZoneOffset);
  }

  @override
  Future<String?> readDeclined() async => browser.readDeclinedZone();

  @override
  Future<void> writeDeclined(String? name) async => browser.writeDeclinedZone(name);
}
