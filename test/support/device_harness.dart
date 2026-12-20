// Scaffolding for the device-fingerprint tests: an in-memory stand-in for
// flutter_secure_storage's platform channel and a scripted HTTP server (via
// package:http's zone-scoped client, so the app's top-level http.get/post
// calls hit it instead of the network).

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _secureStorageChannel =
    MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

/// What the fake keychain holds. Clear it between tests.
final Map<String, String> fakeKeychain = <String, String>{};

/// Call once in `main()` before any test touches secure storage.
void installFakeSecureStorage() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_secureStorageChannel, (call) async {
    final args = (call.arguments as Map?) ?? const {};
    final key = args['key'] as String?;
    switch (call.method) {
      case 'read':
        return fakeKeychain[key];
      case 'write':
        fakeKeychain[key!] = args['value'] as String;
        return null;
      case 'delete':
        fakeKeychain.remove(key);
        return null;
      case 'deleteAll':
        fakeKeychain.clear();
        return null;
      case 'readAll':
        return Map<String, String>.from(fakeKeychain);
      case 'containsKey':
        return fakeKeychain.containsKey(key);
    }
    return null;
  });
}

/// Empty keychain + empty SharedPreferences (optionally pre-seeded).
void resetDeviceState([Map<String, Object> prefs = const {}]) {
  fakeKeychain.clear();
  SharedPreferences.setMockInitialValues(Map<String, Object>.from(prefs));
}

typedef Responder = FutureOr<http.Response> Function(http.Request request);

/// Every request the code under test made, in order.
class Wire {
  final List<http.Request> requests = [];

  /// Errors that escaped as unhandled async errors while the body ran (for
  /// example a snackbar failing because the test has no Overlay).
  final List<Object> stray = [];

  /// Requests whose "METHOD /path" equals [line], e.g. "POST /auth/login".
  List<http.Request> to(String line) => requests
      .where((r) => '${r.method} ${r.url.path}' == line)
      .toList(growable: false);

  Map<String, dynamic> bodyOf(http.Request r) =>
      jsonDecode(r.body) as Map<String, dynamic>;
}

http.Response json(Object? body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

/// Runs [body] with every package:http top-level call answered by [respond].
Future<T> withServer<T>(
  Wire wire,
  Responder respond,
  Future<T> Function() body,
) {
  final done = Completer<T>();
  runZonedGuarded(() {
    http
        .runWithClient(
          body,
          () => MockClient((req) async {
            wire.requests.add(req);
            final r = await respond(req);
            return http.Response.bytes(r.bodyBytes, r.statusCode,
                request: req, headers: r.headers, reasonPhrase: r.reasonPhrase);
          }),
        )
        .then(done.complete, onError: done.completeError);
  }, (error, stack) => wire.stray.add(error));
  return done.future;
}
