import 'dart:collection';
import 'dart:convert';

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
    _answers.add(HomeResponse(status, utf8.encode(body), cookies: cookies));
  }

  void answerStream(HomeStream stream) => _answers.add(stream);

  void fail(Exception error) => _answers.add(error);

  List<String> get sentPaths => [for (final request in sent) request.url.path];

  @override
  bool get platformCookies => false;

  @override
  Future<HomeStream> stream(Uri url, {Map<String, String> headers = const {}}) async {
    sent.add(SentRequest('GET', url, headers, null));
    final answer = _answers.removeFirst();
    if (answer is Exception) throw answer;
    return answer as HomeStream;
  }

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
