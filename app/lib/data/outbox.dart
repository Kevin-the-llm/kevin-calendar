// The changes that home doesn't have yet, in the order they were made. They are
// drawn over what home last said, so taking one away is all that an undo needs.
import 'calendar_api.dart';
import 'calendar_cache.dart';
import 'event_draft.dart';
import 'models.dart';
import 'pending_change.dart';

class Outbox {
  Outbox(this.api, this.cache);

  final CalendarApi api;

  /// Null where nothing is kept. Then a change waits only for an answer to a
  /// conflict.
  final CalendarCache? cache;

  List<PendingChange> _changes = [];

  bool get isEmpty => _changes.isEmpty;

  /// The changes that home still has to get.
  Iterable<PendingChange> get waiting => _changes.where((change) => !change.isDone);

  /// True when [change] can still be taken back without home.
  bool canTakeBack(PendingChange change) => _changes.contains(change) && !change.wasSent;

  /// The change that the person has to choose about.
  PendingChange? get conflict {
    for (final change in waiting) {
      if (change.conflict != null) return change;
    }
    return null;
  }

  Future<void> read() async => _changes = await cache?.readOutbox() ?? [];

  Future<void> _write() async => cache?.writeOutbox(_changes);

  /// The changes to draw, also those that home has but the app hasn't seen yet.
  Iterable<PendingChange> get changes => _changes;

  /// The new event with this id, if home hasn't said yet that it has it.
  PendingChange? findUnsentNew(String eventId) {
    for (final change in _changes) {
      final isNew = change.kind == PendingKind.create && change.eventId == eventId;
      if (isNew && !change.isDone) return change;
    }
    return null;
  }

  /// Adds a change, or puts it into one that is still here. Returns the one that
  /// it is in, or null when there is nothing to send any more.
  Future<PendingChange?> add(PendingChange change) async {
    final earlier = _findUnsent(change);
    var carrier = earlier;
    if (earlier == null) {
      _changes.add(change);
      carrier = change;
    } else if (change.kind == PendingKind.change) {
      earlier.fields = {...earlier.fields, ...change.fields};
      earlier.shown = change.shown;
      earlier.shift += change.shift;
    } else {
      // Home never hears of an event that was made and deleted.
      _changes.remove(earlier);
      carrier = null;
    }
    await _write();
    return carrier;
  }

  PendingChange? _findUnsent(PendingChange change) {
    for (final earlier in _changes.reversed) {
      if (!earlier.hasSameTarget(change) || earlier.wasSent) continue;
      final isUndone = earlier.kind == PendingKind.create && change.kind == PendingKind.delete;
      final isMore = earlier.kind != PendingKind.delete && change.kind == PendingKind.change;
      return isUndone || isMore ? earlier : null;
    }
    return null;
  }

  Future<void> remove(PendingChange change) async {
    _changes.remove(change);
    await _write();
  }

  /// Sends what is waiting. Returns the changes that home will never take. Throws
  /// NotHome when the rest has to wait.
  Future<List<PendingChange>> send() async {
    final refused = <PendingChange>[];
    final blockedIds = <String>{};
    for (final change in waiting.toList()) {
      if (change.conflict != null || blockedIds.contains(change.eventId)) {
        blockedIds.add(change.eventId);
        continue;
      }
      change.wasSent = true;
      await _write();
      try {
        final event = await sendOne(change);
        change.isDone = true;
        change.savedId = event?.id;
        if (event != null) _bringUpToDate(change, event);
      } on EventConflict catch (conflict) {
        change.conflict = conflict;
        blockedIds.add(change.eventId);
      } on CalendarRefused catch (refusal) {
        if (refusal.isTemporary) rethrow;
        _changes.remove(change);
        change.refusal = refusal.message;
        refused.add(change);
      }
      await _write();
    }
    return refused;
  }

  /// Sends one change. Returns the event that it is in now, or null after a
  /// delete.
  Future<Event?> sendOne(PendingChange change) async {
    final eventId = change.eventId, scope = change.scope, key = change.key;
    switch (change.kind) {
      case PendingKind.create:
        return api.createEvent(Event.fromJson(change.fields), key: key);
      case PendingKind.delete:
        await api.deleteEvent(eventId, scope: scope, key: key);
        return null;
      case PendingKind.change:
        var baseRevision = change.baseRevision;
        if (change.restoresFirst) {
          final recurrenceId = scope?.covers == RepeatScope.one ? scope!.recurrenceId : null;
          final restored = await api.restoreEvent(
            eventId,
            recurrenceId: recurrenceId,
            key: '$key-restore',
          );
          baseRevision = restored.revision;
        }
        return api.changeEvent(eventId, baseRevision, change.fields, scope: scope, key: key);
    }
  }

  /// Lets later changes to the same event start from [saved], so that a person
  /// never gets a conflict with themselves.
  void _bringUpToDate(PendingChange sent, Event saved) {
    final isNewestOfPerson = saved.revision == sent.baseRevision + 1;
    final isEventOfItsOwn = sent.scope?.covers == RepeatScope.one;
    for (final later in waiting) {
      if (!later.hasSameTarget(sent)) continue;
      if (isEventOfItsOwn) {
        later.eventId = saved.id;
        later.scope = null;
        later.baseRevision = saved.revision;
      } else if (isNewestOfPerson) {
        later.baseRevision = saved.revision;
      }
    }
  }

  /// Takes away what home has, once the app has seen it come back.
  Future<void> forgetDone() async {
    if (!_changes.any((change) => change.isDone)) return;
    _changes.removeWhere((change) => change.isDone);
    await _write();
  }

  /// Sends a change over the one that someone else made.
  Future<void> keepMine(PendingChange change) async {
    final conflict = change.conflict!;
    change
      ..conflict = null
      ..key = newEventId()
      ..restoresFirst = conflict.isDeleted
      ..baseRevision = conflict.event.revision;
    final isOccurrenceOfItsOwn =
        change.scope?.covers == RepeatScope.one && conflict.event.id != change.eventId;
    if (isOccurrenceOfItsOwn) {
      change
        ..eventId = conflict.event.id
        ..scope = null;
    }
    await _write();
  }
}
