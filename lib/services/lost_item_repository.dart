import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/models/lost_item.dart';
import 'package:riden_driver_app/utils/authed_http.dart';

/// One authenticated request. [body] is already JSON-encoded. The default
/// goes through authed_http (session refresh + one retry on 401); tests pass a
/// fake that returns canned responses.
typedef LostItemSend =
    Future<http.Response> Function(String method, Uri url, {String? body});

Future<http.Response> _authedSend(String method, Uri url, {String? body}) =>
    method == 'GET' ? authedGet(url) : authedPost(url, body: body);

/// REST client for the lost-item chat:
///   GET  /rides/{id}/lost-item           (the thread + history)
///   POST /rides/{id}/lost-item/message   {text}
///   POST /rides/{id}/lost-item/resolve
///   POST /lost-item/firebase-token       (custom token for the RTDB listener)
///
/// Every failure surfaces as a [LostItemFailure] whose message is fit to show.
class LostItemRepository {
  LostItemRepository({LostItemSend? send}) : _send = send ?? _authedSend;

  static final LostItemRepository I = LostItemRepository();

  final LostItemSend _send;

  /// The thread for a ride. Throws [LostItemFailure] — `notFound` when the
  /// ride has no lost-item case, `forbidden` when it isn't this driver's.
  Future<LostItemCase> fetch(String rideId) async {
    final json = await _json(
      'GET',
      Uri.parse(ApiConstants.lostItemEndpoint(rideId)),
    );
    return LostItemCase.fromJson(json);
  }

  /// The thread, or null when this ride has none (404), isn't the driver's
  /// (403), or can't be reached. For the quiet history entry, which must
  /// never show an error for something the driver didn't ask for.
  Future<LostItemCase?> fetchIfExists(String rideId) async {
    try {
      return await fetch(rideId);
    } on LostItemFailure {
      return null;
    }
  }

  /// Sends a message; returns its id. The text appears for both parties
  /// through the Realtime Database / next poll, not in this response.
  Future<String> sendMessage(String rideId, String text) async {
    final json = await _json(
      'POST',
      Uri.parse(ApiConstants.lostItemMessageEndpoint(rideId)),
      body: {'text': text},
    );
    return json['id']?.toString() ?? '';
  }

  /// Marks the case resolved (closes the chat for both sides).
  Future<void> resolve(String rideId) async {
    await _json(
      'POST',
      Uri.parse(ApiConstants.lostItemResolveEndpoint(rideId)),
    );
  }

  /// A Firebase custom token for this user. 503 when the backend has no
  /// Firebase configured ([LostItemFailureKind.unavailable]).
  Future<LostItemFirebaseToken> firebaseToken() async {
    final json = await _json(
      'POST',
      Uri.parse(ApiConstants.lostItemFirebaseTokenEndpoint),
    );
    final t = LostItemFirebaseToken.fromJson(json);
    if (t.token.isEmpty) {
      throw const LostItemFailure(
        LostItemFailureKind.server,
        'Chat is temporarily unavailable.',
      );
    }
    return t;
  }

  Future<Map<String, dynamic>> _json(
    String method,
    Uri url, {
    Map<String, dynamic>? body,
  }) async {
    final http.Response res;
    try {
      res = await _send(
        method,
        url,
        body: body == null ? null : json.encode(body),
      );
    } on TimeoutException {
      throw _network;
    } on SocketException {
      throw _network;
    } on http.ClientException {
      throw _network;
    } on HandshakeException {
      throw _network;
    }
    if (res.statusCode < 200 || res.statusCode >= 300) throw failureFor(res);
    try {
      final d = json.decode(res.body);
      if (d is Map<String, dynamic>) return d;
    } catch (_) {}
    throw LostItemFailure(
      LostItemFailureKind.server,
      'Something went wrong (${res.statusCode}). Please try again.',
      statusCode: res.statusCode,
    );
  }

  static const LostItemFailure _network = LostItemFailure(
    LostItemFailureKind.network,
    'Check your connection and try again.',
  );

  /// Maps an error response to a failure. The server's `detail` is used only
  /// where it is written for the driver (closed / rate limit / rejected body);
  /// for the rest the app's own wording is clearer than an API phrase.
  static LostItemFailure failureFor(http.Response res) {
    final code = res.statusCode;
    final detail = _detail(res.body);
    LostItemFailure f(
      LostItemFailureKind kind,
      String fallback, {
      bool useDetail = false,
    }) => LostItemFailure(
      kind,
      useDetail && detail != null ? detail : fallback,
      statusCode: code,
    );

    switch (code) {
      case 401:
        return f(
          LostItemFailureKind.unauthorized,
          'Your session expired. Please sign in again.',
        );
      case 403:
        return f(
          LostItemFailureKind.forbidden,
          'This chat belongs to a different trip.',
        );
      case 404:
        return f(
          LostItemFailureKind.notFound,
          'There is no lost-item chat for this trip.',
        );
      case 409:
        return f(
          LostItemFailureKind.closed,
          'This chat is closed.',
          useDetail: true,
        );
      case 422:
        return f(
          LostItemFailureKind.invalid,
          'That message can\'t be sent. Keep it between 1 and 500 characters.',
        );
      case 429:
        return f(
          LostItemFailureKind.rateLimited,
          'You\'re sending messages too quickly. Wait a moment and try again.',
          useDetail: true,
        );
      case 503:
        return f(
          LostItemFailureKind.unavailable,
          'Chat is temporarily unavailable. Please try again soon.',
        );
      default:
        if (code >= 500) {
          return f(
            LostItemFailureKind.server,
            'Chat is having trouble right now. Please try again.',
          );
        }
        return f(
          LostItemFailureKind.other,
          'Something went wrong ($code). Please try again.',
          useDetail: true,
        );
    }
  }

  static String? _detail(String body) {
    try {
      final d = json.decode(body);
      if (d is Map && d['detail'] is String) {
        final s = (d['detail'] as String).trim();
        if (s.isNotEmpty) return s;
      }
    } catch (_) {}
    return null;
  }
}
