// The connection on the web: the browser's fetch.
//
// The page comes from the calendar's host, so the service and Kevin's login
// (at /kevin/api/auth/) are the same origin. The login stays an httpOnly
// cookie that no script can read.
import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'home_http.dart';

HomeHttp createHomeHttp(List<int>? trustedCaPem) => WebHomeHttp();

class WebHomeHttp implements HomeHttp {
  @override
  bool get platformCookies => true;

  @override
  Future<HomeResponse> send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    String? body,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final abort = web.AbortController();
    var timedOut = false;
    final timer = Timer(timeout, () {
      timedOut = true;
      abort.abort();
    });
    final options = web.RequestInit(
      method: method,
      headers: _makeHeaders(headers, hasBody: body != null),
      body: body?.toJS,
      // Cookies go to the calendar's own host and nowhere else.
      credentials: 'same-origin',
      redirect: 'error',
      signal: abort.signal,
    );
    try {
      final response = await web.window.fetch(url.toString().toJS, options).toDart;
      final responseBytes = await response.arrayBuffer().toDart;
      return HomeResponse(response.status, responseBytes.toDart.asUint8List());
    } catch (_) {
      if (timedOut) throw const NoAnswer();
      throw const NotHome();
    } finally {
      timer.cancel();
    }
  }

  @override
  Future<HomeStream> stream(Uri url, {Map<String, String> headers = const {}}) async {
    final abort = web.AbortController();
    // Only until the headers are there. After that LiveConnection watches.
    final timer = Timer(const Duration(seconds: 30), () => abort.abort());
    final options = web.RequestInit(
      headers: _makeHeaders(headers, hasBody: false),
      credentials: 'same-origin',
      redirect: 'error',
      signal: abort.signal,
    );
    try {
      final response = await web.window.fetch(url.toString().toJS, options).toDart;
      return makeHomeStream(response.status, _readBytes(response), onClose: () => abort.abort());
    } catch (_) {
      throw const NotHome();
    } finally {
      timer.cancel();
    }
  }

  Stream<List<int>> _readBytes(web.Response response) async* {
    final reader = response.body!.getReader() as web.ReadableStreamDefaultReader;
    while (true) {
      final chunk = await reader.read().toDart;
      if (chunk.done) return;
      yield (chunk.value! as JSUint8Array).toDart;
    }
  }

  web.Headers _makeHeaders(Map<String, String> headers, {required bool hasBody}) {
    final webHeaders = web.Headers();
    headers.forEach((name, value) => webHeaders.set(name, value));
    if (hasBody) webHeaders.set('Content-Type', 'application/json');
    return webHeaders;
  }
}
