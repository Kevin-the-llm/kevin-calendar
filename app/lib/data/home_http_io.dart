// The connection on Android and in tests: dart:io.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'home_http.dart';

HomeHttp createHomeHttp(List<int>? trustedCaPem) => IoHomeHttp(_makeClient(trustedCaPem));

/// LibreChat refuses clients that don't look like a browser.
const _userAgent =
    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) '
    'Chrome/130.0.0.0 Mobile Safari/537.36';

HttpClient _makeClient(List<int>? trustedCaPem) {
  final context = SecurityContext(withTrustedRoots: trustedCaPem == null);
  if (trustedCaPem != null) context.setTrustedCertificatesBytes(trustedCaPem);
  return HttpClient(context: context)
    ..connectionTimeout = const Duration(seconds: 8)
    // Home is reached directly, never through a proxy from the environment.
    ..findProxy = (_) => 'DIRECT';
}

class IoHomeHttp implements HomeHttp {
  IoHomeHttp(this._client);
  final HttpClient _client;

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
    final request = await _connect(method, url, timeout);
    // From here on the request may have reached the server.
    try {
      headers.forEach(request.headers.set);
      if (body != null) _addJson(request, body);
      final response = await request.close().timeout(timeout);
      final responseBytes = await _readAll(response).timeout(timeout);
      return HomeResponse(response.statusCode, responseBytes, cookies: _cookiesOf(response));
    } on IOException {
      throw const NoAnswer();
    } on TimeoutException {
      throw const NoAnswer();
    }
  }

  @override
  Future<HomeStream> stream(Uri url, {Map<String, String> headers = const {}}) async {
    const timeout = Duration(seconds: 30);
    final request = await _connect('GET', url, timeout);
    try {
      headers.forEach(request.headers.set);
      final response = await request.close().timeout(timeout);
      return makeHomeStream(response.statusCode, response, onClose: () {});
    } on IOException {
      throw const NotHome();
    } on TimeoutException {
      throw const NotHome();
    }
  }

  /// Connects and checks the certificate. Nothing is sent yet.
  Future<HttpClientRequest> _connect(String method, Uri url, Duration timeout) async {
    if (url.scheme != 'https') throw const NotHome();
    try {
      final request = await _client.openUrl(method, url).timeout(timeout);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      return request;
    } on HandshakeException catch (error) {
      final reason = error.osError?.message ?? '';
      if (reason.contains('CERTIFICATE_VERIFY_FAILED')) throw const UntrustedServer();
      throw const NotHome();
    } on IOException {
      throw const NotHome();
    } on TimeoutException {
      throw const NotHome();
    }
  }

  Future<Uint8List> _readAll(HttpClientResponse response) async {
    final bytes = BytesBuilder(copy: false);
    await response.forEach(bytes.add);
    return bytes.takeBytes();
  }

  void _addJson(HttpClientRequest request, String body) {
    final bytes = utf8.encode(body);
    request.headers.contentType = ContentType.json;
    // Without a length Dart sends chunks, which the calendar service refuses.
    request.contentLength = bytes.length;
    request.add(bytes);
  }

  Map<String, String> _cookiesOf(HttpClientResponse response) {
    final cookies = <String, String>{};
    for (final cookie in response.cookies) {
      if (cookie.value.isNotEmpty) cookies[cookie.name] = cookie.value;
    }
    return cookies;
  }
}
