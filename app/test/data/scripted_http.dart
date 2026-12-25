import 'dart:collection';

import 'package:kevincalendar/data/home_http.dart';

class SentRequest {
  const SentRequest(this.method, this.url, this.headers, this.body);

  final String method;
  final Uri url;
  final Map<String, String> headers;
  final String? body;
}

/// A connection that gives the next answer in line and keeps what was sent.
class ScriptedHttp implements HomeHttp {
  final sent = <SentRequest>[];

  /// Each one is a [HomeResponse] to return or an [Exception] to throw.
  final _answers = Queue<Object>();

  void answer(int status, String body, {Map<String, String> cookies = const {}}) {
    _answers.add(HomeResponse(status, body, cookies: cookies));
  }

  void fail(Exception error) => _answers.add(error);

  List<String> get sentPaths => [for (final request in sent) request.url.path];

  @override
  bool get platformCookies => false;

  @override
  Future<HomeResponse> send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    String? body,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    sent.add(SentRequest(method, url, headers, body));
    final answer = _answers.removeFirst();
    if (answer is Exception) throw answer;
    return answer as HomeResponse;
  }
}
