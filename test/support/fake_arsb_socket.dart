import 'dart:async';

import 'package:riden_driver_app/services/arsb_ws_service.dart';

/// A websocket the test drives by hand.
class FakeArsbSocket implements ArsbSocket {
  final StreamController<dynamic> _frames = StreamController<dynamic>();
  final List<String> sent = [];
  int? _closeCode;
  bool closed = false;
  int? closedWithCode;

  /// Make [send] fail, as a dead socket would.
  bool failSend = false;

  @override
  Stream<dynamic> get frames => _frames.stream;

  @override
  int? get closeCode => _closeCode;

  /// What `readyState == OPEN` reports (a test can make a socket look dead).
  bool open = true;

  @override
  bool get isOpen => open && !closed;

  @override
  bool send(String data) {
    if (failSend) return false;
    sent.add(data);
    return true;
  }

  @override
  Future<void> close([int? code, String? reason]) async {
    closed = true;
    closedWithCode = code;
    if (!_frames.isClosed) await _frames.close();
  }

  /// The server sends a frame.
  void push(dynamic frame) => _frames.add(frame);

  /// The server closes the connection (with [code], if any).
  Future<void> serverClose([int? code]) async {
    _closeCode = code;
    if (!_frames.isClosed) await _frames.close();
  }
}

/// Hands out scripted outcomes for each connection attempt: a socket to
/// succeed with, or an exception to fail with.
class FakeConnector {
  FakeConnector([List<Object>? script]) : script = script ?? [];

  final List<Object> script;
  final List<Uri> uris = [];
  final List<Map<String, String>> headers = [];

  /// When set, the next attempt waits for this before resolving.
  Completer<void>? gate;

  int get attempts => uris.length;

  Future<ArsbSocket> call(Uri uri, Map<String, String> requestHeaders) async {
    uris.add(uri);
    headers.add(requestHeaders);
    final g = gate;
    if (g != null) {
      gate = null;
      await g.future;
    }
    if (script.isEmpty) throw StateError('FakeConnector: no scripted outcome left');
    final next = script.removeAt(0);
    if (next is ArsbSocket) return next;
    throw next;
  }
}
