// The app's only way to the home server. Two builds:
//
//  * Android (dart:io): Dart's own TLS, which offers a post-quantum key
//    exchange from Flutter 3.50 on. What it trusts is in server_cas.dart.
//  * Web: the browser's fetch. The browser does TLS and keeps the cookies.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'home_http_io.dart' if (dart.library.js_interop) 'home_http_web.dart' as platform_build;

/// The home server can't be reached: no VPN, the server is down, or its
/// certificate is not trusted.
class NotHome implements Exception {
  const NotHome();
}

/// The server's certificate is not trusted, like one signed by the home's own
/// CA before the app trusts it.
class UntrustedServer extends NotHome {
  const UntrustedServer();
}

/// The request went out but no answer came, so the server may have acted on it.
class NoAnswer extends NotHome {
  const NoAnswer();
}

class HomeResponse {
  HomeResponse(this.status, this.bytes, {this.cookies = const {}});

  final int status;
  final Uint8List bytes;

  /// [bytes] as text.
  late final String body = utf8.decode(bytes, allowMalformed: true);

  /// Set-Cookie values by name. Empty on the web, where the app never sees them.
  final Map<String, String> cookies;
}

/// An answer that stays open, for the live connection.
class HomeStream {
  const HomeStream(this.status, this.lines, this.close);
  final int status;
  final Stream<String> lines;

  /// Ends the connection, and with it [lines].
  final void Function() close;
}

/// Makes a [HomeStream] that can be closed while a reader waits for a line.
HomeStream makeHomeStream(int status, Stream<List<int>> bytes, {required void Function() onClose}) {
  final lines = StreamController<String>();
  final subscription = bytes
      .transform(const Utf8Decoder(allowMalformed: true))
      .transform(const LineSplitter())
      .listen(
        lines.add,
        onError: (Object _) => lines.addError(const NotHome()),
        onDone: lines.close,
        cancelOnError: true,
      );
  return HomeStream(status, lines.stream, () {
    onClose();
    unawaited(subscription.cancel());
    unawaited(lines.close());
  });
}

abstract class HomeHttp {
  /// Makes one request. [body] is sent as JSON when it is not null.
  Future<HomeResponse> send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    String? body,
    Duration timeout = const Duration(seconds: 30),
  });

  /// Opens an answer that comes in lines, over time.
  Future<HomeStream> stream(Uri url, {Map<String, String> headers = const {}});

  /// True when the browser keeps the cookies, so the app must not.
  bool get platformCookies;

  /// The connection for this build. With [trustedCaPem] it trusts those CAs
  /// and nothing else. Without it, it trusts the public CAs.
  static HomeHttp create({List<int>? trustedCaPem}) => platform_build.createHomeHttp(trustedCaPem);
}
