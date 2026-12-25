import 'package:kevincalendar/data/calendar_api.dart';
import 'package:kevincalendar/data/fake_calendar_api.dart';
import 'package:kevincalendar/data/home_http.dart';
import 'package:kevincalendar/data/models.dart';

/// A Friday at noon.
DateTime christmasNoon() => DateTime(2026, 12, 25, 12);

/// Remembers what it was sent, and can refuse the next change.
class RecordingApi extends FakeCalendarApi {
  RecordingApi() : super(now: christmasNoon);

  final sent = <String>[];
  final keys = <String>[];
  final baseRevisions = <int>[];

  /// Thrown once in place of the next change.
  Exception? nextFailure;

  /// True when the next change arrives, but its answer gets lost.
  bool losesNextAnswer = false;

  void _receive(String call, String key) {
    if (isAway) throw const NotHome();
    sent.add(call);
    keys.add(key);
    final failure = nextFailure;
    nextFailure = null;
    if (failure != null) throw failure;
    if (losesNextAnswer) {
      losesNextAnswer = false;
      throw const NotHome();
    }
  }

  @override
  Future<Event> createEvent(Event event, {required String key}) async {
    _receive('create ${event.title}', key);
    return super.createEvent(event, key: key);
  }

  @override
  Future<Event> changeEvent(
    String eventId,
    int baseRevision,
    Map<String, Object?> changes, {
    EventScope? scope,
    required String key,
  }) async {
    baseRevisions.add(baseRevision);
    _receive('change ${changes.keys.join(' ')}', key);
    return super.changeEvent(eventId, baseRevision, changes, scope: scope, key: key);
  }

  @override
  Future<void> deleteEvent(String eventId, {EventScope? scope, required String key}) async {
    _receive('delete', key);
    return super.deleteEvent(eventId, scope: scope, key: key);
  }

  @override
  Future<Event> restoreEvent(String eventId, {String? recurrenceId, required String key}) async {
    _receive('restore', key);
    return super.restoreEvent(eventId, recurrenceId: recurrenceId, key: key);
  }
}
