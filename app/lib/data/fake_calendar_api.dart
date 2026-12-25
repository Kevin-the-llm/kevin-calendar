// A made-up household in memory, for the demo and the tests. Nothing is sent
// or kept.
import 'calendar_api.dart';
import 'models.dart';

class FakeCalendarApi implements CalendarApi {
  Settings _settings = const Settings(timeZone: 'Europe/Paris');

  @override
  Future<Me> me() async => const Me(
    user: Person(id: 'u_alex@example.com', name: 'Alex'),
    household: [Person(id: 'u_sam@example.com', name: 'Sam')],
  );

  @override
  Future<Connection> connection() async =>
      const Connection(tlsGroup: 'X25519MLKEM768', postQuantum: true, viaVpn: false);

  @override
  Future<Settings> settings() async => _settings;

  @override
  Future<Settings> changeSettings(Map<String, Object?> changes) async {
    _settings = Settings.fromJson({..._settings.toJson(), ...changes});
    return _settings;
  }
}
