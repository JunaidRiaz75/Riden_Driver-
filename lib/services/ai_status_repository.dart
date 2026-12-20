import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/models/ai_supervision_status.dart';
import 'package:riden_driver_app/utils/authed_http.dart';

/// Where the driver's AI-supervision status is read from.
///
/// [fetch] never throws: anything but a readable 200 (a 403, a 404, a timeout,
/// garbage) is "unknown" (null), and unknown shows nothing. That is the
/// brief's "fail silently". The endpoint is the rider/driver-readable
/// `GET /status/ai` (`{"ai_enabled": bool, "message": str|null}`); the admin
/// console's `/ops/ai-status` answers a driver with 403 and is not used.
abstract class AiStatusRepository {
  Future<AiSupervisionStatus?> fetch();
}

/// One authenticated GET; tests pass a fake.
typedef AiStatusSend = Future<http.Response> Function(Uri url);

Future<http.Response> _authedSend(Uri url) => authedGet(url);

/// The status path, relative to the API root: the rider/driver-readable
/// endpoint, not the admin-only `/ops/ai-status` (see [AiStatusRepository]).
const String kAiStatusPath = '/status/ai';

class HttpAiStatusRepository implements AiStatusRepository {
  HttpAiStatusRepository({AiStatusSend? send, Uri? endpoint})
    : _send = send ?? _authedSend,
      _endpoint = endpoint;

  final AiStatusSend _send;
  final Uri? _endpoint;

  Uri get endpoint =>
      _endpoint ??
      Uri.parse('${ApiConstants.baseUrl.replaceAll('/auth', '')}$kAiStatusPath');

  @override
  Future<AiSupervisionStatus?> fetch() async {
    try {
      final res = await _send(endpoint);
      if (res.statusCode != 200) return null;
      return AiSupervisionStatus.tryParse(jsonDecode(res.body));
    } catch (_) {
      return null;
    }
  }
}
