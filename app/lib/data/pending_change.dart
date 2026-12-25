import 'calendar_api.dart';
import 'days.dart';
import 'event_draft.dart';
import 'models.dart';

enum PendingKind { create, change, delete }

/// Something that a person did to an event and that home doesn't have yet.
class PendingChange {
  PendingChange({
    required this.kind,
    required this.eventId,
    this.baseRevision = 1,
    this.fields = const {},
    this.scope,
    this.shown,
    this.shift = Duration.zero,
    String? key,
    this.wasSent = false,
    this.isDone = false,
    this.restoresFirst = false,
    this.conflict,
  }) : key = key ?? newEventId();

  factory PendingChange.fromJson(Map<String, Object?> json) {
    final covers = json['scope'] as String?;
    final shown = json['shown'] as Map<String, Object?>?;
    return PendingChange(
      kind: PendingKind.values.byName(json['kind'] as String),
      key: json['key'] as String,
      eventId: json['event_id'] as String,
      baseRevision: json['base_revision'] as int,
      fields: json['fields'] as Map<String, Object?>,
      scope: covers == null
          ? null
          : EventScope(RepeatScope.values.byName(covers), json['recurrence_id'] as String),
      shown: shown == null ? null : Instance.fromJson(shown).waiting(),
      shift: Duration(minutes: json['shift_minutes'] as int),
      wasSent: json['was_sent'] as bool,
      restoresFirst: json['restores_first'] as bool,
    );
  }

  final PendingKind kind;

  /// Home does each key once, however often it is sent.
  String key;

  /// The event to change. For a scope it is the series.
  String eventId;
  int baseRevision;

  /// The changed fields, or for a new event all of them, by their API names.
  Map<String, Object?> fields;
  EventScope? scope;

  /// The occurrence that the person had in front of them, as it is now. Null
  /// for a delete.
  Instance? shown;

  /// How far the other occurrences of [scope] move.
  Duration shift;

  /// True once it went out. Home may have it although no answer came.
  bool wasSent;

  /// True when home has it, and the app only waits to see it come back.
  bool isDone;

  /// True when the event was deleted elsewhere and the person wants it back.
  bool restoresFirst;

  /// True while a screen waits for the answer.
  bool isWatched = false;

  /// The event that the change is in at home. That can be a new one, for a part
  /// of a series.
  String? savedId;

  /// The words of home when it won't take this.
  String? refusal;

  /// Set when someone else changed the same thing. The person has to choose.
  EventConflict? conflict;

  /// True when [other] is about the same event, or the same part of a series.
  bool hasSameTarget(PendingChange other) =>
      eventId == other.eventId &&
      scope?.covers == other.scope?.covers &&
      scope?.recurrenceId == other.scope?.recurrenceId;

  /// True when it changes what [instance] shows.
  bool isAbout(Instance instance) {
    final scope = this.scope;
    if (scope == null) return instance.eventId == eventId;
    final recurrenceId = instance.recurrenceId;
    if (instance.seriesId != eventId || recurrenceId == null) return false;
    return switch (scope.covers) {
      RepeatScope.one => recurrenceId == scope.recurrenceId,
      RepeatScope.following => recurrenceId.compareTo(scope.recurrenceId) >= 0,
      RepeatScope.all => true,
    };
  }

  /// The [instances] as they will be once home has this.
  List<Instance> applyTo(List<Instance> instances) {
    final shown = this.shown;
    final changed = <Instance>[];
    for (final instance in instances) {
      if (!isAbout(instance)) {
        changed.add(instance);
      } else if (kind == PendingKind.change && !_isShown(instance)) {
        changed.add(_changeAlong(instance));
      }
    }
    return [...changed, ?shown];
  }

  bool _isShown(Instance instance) {
    final scope = this.scope;
    return scope == null || instance.recurrenceId == scope.recurrenceId;
  }

  /// Another occurrence, which changes the same way as [shown].
  Instance _changeAlong(Instance instance) {
    // An occurrence that was changed by itself keeps what is its own.
    final isChangedByItself = instance.eventId != instance.seriesId;
    final json = instance.toJson();
    if (!isChangedByItself) {
      for (final name in const [
        'title',
        'location',
        'colour',
        'busy',
        'calendar_id',
        'reminders',
      ]) {
        if (fields.containsKey(name)) json[name] = fields[name];
      }
    }
    final changed = Instance.fromJson(json);
    final canMove = !isChangedByItself && !fields.containsKey('all_day');
    return changed.waiting(
      start: canMove ? instance.start.add(shift) : null,
      end: canMove ? instance.end.add(shift) : null,
    );
  }

  /// The [event] as it will be once home has this. [recurrenceId] says which
  /// occurrence it is.
  Event applyToEvent(Event event, String? recurrenceId) {
    if (kind == PendingKind.delete) return event;
    final isOther = scope != null && scope!.recurrenceId != recurrenceId;
    final changes = {...fields};
    if (isOther) {
      changes['start'] = _move(event.start, event);
      changes['end'] = _move(event.end, event);
    }
    return Event.fromJson({...event.toJson(), ...changes});
  }

  String _move(String time, Event event) {
    final moved = readDayOrClockTime(time).add(shift);
    return event.allDay ? writeDay(moved) : writeClockTime(moved);
  }

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'key': key,
    'event_id': eventId,
    'base_revision': baseRevision,
    'fields': fields,
    'scope': scope?.covers.name,
    'recurrence_id': scope?.recurrenceId,
    'shown': shown?.toJson(),
    'shift_minutes': shift.inMinutes,
    'was_sent': wasSent,
    'restores_first': restoresFirst,
  };
}
