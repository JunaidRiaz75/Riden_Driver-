import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/models/matching_hint.dart';
import 'package:riden_driver_app/utils/authed_http.dart';

/// Where the driver's matching hints come from.
///
/// CONTRACT-FIRST: `GET /drivers/me/matching-hints` does not exist on the API
/// yet, so until it does every read answers "none" (a 404). [fetch] never
/// throws: it returns the hints, an empty list for "nothing to say" (a 404, an
/// odd body) and null when the read FAILED (so a poll keeps what is on screen).
abstract class MatchingHintsRepository {
  Future<List<MatchingHint>?> fetch();
}

typedef HintsGet = Future<http.Response> Function(Uri url);

Future<http.Response> _authedSend(Uri url) => authedGet(url);

const String kMatchingHintsPath = '/drivers/me/matching-hints';

class HttpMatchingHintsRepository implements MatchingHintsRepository {
  HttpMatchingHintsRepository({HintsGet? get}) : _get = get ?? _authedSend;

  final HintsGet _get;

  static Uri get endpoint => Uri.parse(
    '${ApiConstants.baseUrl.replaceAll('/auth', '')}$kMatchingHintsPath',
  );

  @override
  Future<List<MatchingHint>?> fetch() async {
    try {
      final res = await _get(endpoint);
      if (res.statusCode == 404) return const [];
      if (res.statusCode != 200) return null;
      return MatchingHint.parseResponse(jsonDecode(res.body));
    } catch (_) {
      return null;
    }
  }
}
