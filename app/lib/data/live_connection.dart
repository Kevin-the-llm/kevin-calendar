// The connection to /v1/live that stays open, and says when something changed.
import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'calendar_api.dart';
import 'home_http.dart';

/// Two and a half of the comments that the service sends every 25 seconds. A
/// phone often keeps a dead connection open.
const _longestSilence = Duration(seconds: 70);

const _longestWait = Duration(minutes: 1);

/// Opens the stream. [lastId] is the last change that the app has seen.
typedef OpenLive = Future<HomeStream> Function(String? lastId);

class LiveConnection {
  LiveConnection({required this.open, required this.onOpen, required this.onChange});

  final OpenLive open;

  /// Home answers, maybe after a while away.
  final VoidCallback onOpen;

  /// Something changed. The id that comes with it is for the connection itself.
  final VoidCallback onChange;

  final _random = Random();

  /// Goes up with each start and stop, so that an old loop knows it is over.
  int _run = 0;
  bool _isRunning = false;
  HomeStream? _stream;
  Timer? _retry;

  void start(String? lastId) {
    if (_isRunning) return;
    _isRunning = true;
    unawaited(_listen(++_run, lastId, failures: 0));
  }

  void stop() {
    _isRunning = false;
    _run++;
    _retry?.cancel();
    _stream?.close();
    _stream = null;
  }

  Future<void> _listen(int run, String? lastId, {required int failures}) async {
    var newestId = lastId;
    var newFailures = failures + 1;
    try {
      final stream = await open(lastId);
      if (run != _run) {
        stream.close();
        return;
      }
      _stream = stream;
      onOpen();
      await for (final line in stream.lines.timeout(_longestSilence)) {
        // Only a stream that stays up counts, not one that ends at once.
        newFailures = 1;
        if (line.startsWith('id: ')) newestId = line.substring('id: '.length);
        if (line.startsWith('data:') && run == _run) onChange();
      }
    } on SignInAgain {
      // The next call tells the person.
      if (run == _run) stop();
      return;
    } on Exception {
      // Not home, or home went away. Tried again below.
    }
    if (run != _run) return;
    _stream?.close();
    _stream = null;
    _retry = Timer(
      _waitAfter(newFailures),
      () => unawaited(_listen(run, newestId, failures: newFailures)),
    );
  }

  /// One second after the first failure, and twice as long after each next one.
  /// A part is random, so that not every phone comes back at the same moment.
  Duration _waitAfter(int failures) {
    final milliseconds = 1000 * pow(2, min(failures - 1, 6)).toInt();
    final longest = min(milliseconds, _longestWait.inMilliseconds);
    return Duration(milliseconds: longest ~/ 2 + _random.nextInt(longest ~/ 2 + 1));
  }
}
