// The app's own log, for "Send debug logs". On Android it is kept in a sealed
// file too, so the lines from before a crash are there at the next start.
//
// No words of events, names or addresses go in: only what this app's code writes,
// like a status or the kind of an error. Each line is cleaned as well, in case one
// slipped into the text of an error.
import 'dart:async';
import 'dart:convert';

import 'sealed_box.dart';

/// Writes [event] in the log, like "call path=/v1/sync status=200".
void logEvent(String event, [Map<String, Object?> facts = const {}]) =>
    AppLog.instance.add(event, facts);

class AppLog {
  AppLog();

  static final instance = AppLog();

  static const mostLines = 1000;
  static const _longestLine = 300;
  static const _fileName = 'app-log';

  /// Lines come in bursts, so they are saved together after this.
  static const _saveDelay = Duration(seconds: 3);

  final _lines = <String>[];
  SealedBox? _box;
  Timer? _saveTimer;

  /// True when the app crashed and the person was not asked about it yet.
  bool hasNewCrash = false;

  List<String> get lines => List.unmodifiable(_lines);

  void add(String event, [Map<String, Object?> facts = const {}]) {
    final words = [event, for (final MapEntry(:key, :value) in facts.entries) '$key=$value'];
    _keep(words.join(' '));
  }

  /// Notes that the app stopped, so that the person is asked about it.
  Future<void> addCrash(String where, String kind, Iterable<String> stackLines) {
    hasNewCrash = true;
    return _addProblem('crash', where, kind, stackLines);
  }

  /// Notes an error that nothing caught. The app usually goes on after it.
  Future<void> addError(String where, String kind, Iterable<String> stackLines) =>
      _addProblem('error', where, kind, stackLines);

  /// Saves at once: the app may be about to close.
  Future<void> _addProblem(
    String event,
    String where,
    String kind,
    Iterable<String> stackLines,
  ) async {
    add(event, {'where': where, 'kind': kind});
    for (final line in stackLines) {
      _keep('  $line');
    }
    await save();
  }

  /// The person was asked about the crash, so they are not asked again.
  Future<void> forgetCrash() async {
    hasNewCrash = false;
    await save();
  }

  /// Keeps the log in [box] from now on, after what it holds from before.
  Future<void> keepIn(SealedBox box) async {
    final earlierLines = await _readEarlier(box);
    _lines.insertAll(0, earlierLines);
    _trim();
    _box = box;
  }

  Future<List<String>> _readEarlier(SealedBox box) async {
    try {
      final text = await box.read(_fileName);
      if (text == null) return const [];
      final saved = jsonDecode(text) as Map<String, Object?>;
      hasNewCrash = hasNewCrash || saved['has_new_crash'] == true;
      return (saved['lines'] as List).cast<String>();
    } catch (_) {
      // A log that can't be read is no reason to not start.
      return const [];
    }
  }

  Future<void> save() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    try {
      final saved = {'has_new_crash': hasNewCrash, 'lines': _lines};
      await _box?.write(_fileName, jsonEncode(saved));
    } catch (_) {
      // The log helps to find problems, and must never make one.
    }
  }

  void _keep(String line) {
    final time = DateTime.now().toUtc().toIso8601String();
    _lines.add('$time ${cleanLogLine(line)}');
    _trim();
    if (_box != null) _saveTimer ??= Timer(_saveDelay, save);
  }

  void _trim() {
    final tooMany = _lines.length - mostLines;
    if (tooMany > 0) _lines.removeRange(0, tooMany);
  }
}

final _bearer = RegExp(r'bearer\s+\S+', caseSensitive: false);
final _webToken = RegExp(r'\beyJ[\w-]*\.[\w-]*\.?[\w-]*');
final _webAddress = RegExp(r'\b(?:https?|wss?|content|file)://\S+', caseSensitive: false);
final _mailAddress = RegExp(r'[\w.+-]+@[\w-]+(?:\.[\w-]+)+');

/// Returns [line] on one line, without addresses and tokens, and not too long.
String cleanLogLine(String line) {
  final cleaned = line
      .replaceAll('\n', ' ')
      .replaceAll(_bearer, 'Bearer [token]')
      .replaceAll(_webToken, '[token]')
      .replaceAll(_webAddress, '[link]')
      .replaceAll(_mailAddress, '[email]');
  if (cleaned.length <= AppLog._longestLine) return cleaned;
  return '${cleaned.substring(0, AppLog._longestLine)}…';
}
