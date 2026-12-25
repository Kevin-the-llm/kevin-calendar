// The seam between the screens and the data. HttpCalendarApi talks to the
// calendar service. FakeCalendarApi powers the demo and the tests.
import 'models.dart';

/// The login expired. Show the sign-in screen.
class SignInAgain implements Exception {
  const SignInAgain();
}

/// The service said no. [message] is written for the person.
class CalendarRefused implements Exception {
  const CalendarRefused(this.message);
  final String message;
}

/// One method per call in shared/api/openapi.yaml. Each can throw
/// [SignInAgain], [CalendarRefused] or NotHome.
abstract class CalendarApi {
  /// Who is signed in, and the household.
  Future<Me> me();

  /// How the app reaches home.
  Future<Connection> connection();

  Future<Settings> settings();

  /// Changes the settings named in [changes], by their API names. Returns all
  /// of the settings.
  Future<Settings> changeSettings(Map<String, Object?> changes);
}
