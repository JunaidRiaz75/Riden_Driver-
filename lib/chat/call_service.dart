import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/utils/debug_log.dart';

/// REST client for the call lifecycle endpoints:
///   POST /calls/start  {ride_id, call_type}            → CallResponse (id = call_id, …)
///   POST /calls/accept {ride_id, call_type, call_id}
///   POST /calls/reject {ride_id, call_type, call_id}
///   POST /calls/end    {ride_id, call_type, call_id}
///
/// call_type is required by the API — omitting it was why starting a call
/// failed from the app while the same endpoint succeeded from Postman.
class CallService {
  final AuthController _auth = Get.find<AuthController>();

  String get _token => _auth.token.value;

  String get myId => _claim('sub');
  String get myRole => _claim('role');

  String _claim(String key) {
    try {
      final parts = _token.split('.');
      if (parts.length != 3) return '';
      var p = parts[1].replaceAll('-', '+').replaceAll('_', '/');
      while (p.length % 4 != 0) {
        p += '=';
      }
      final m = json.decode(utf8.decode(base64.decode(p))) as Map<String, dynamic>;
      return m[key]?.toString() ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Polls for a ringing call addressed to this user. Returns the call map or null.
  Future<Map<String, dynamic>?> incomingCall() async {
    try {
      final res = await http.get(
        Uri.parse(ApiConstants.callIncomingEndpoint),
        headers: _headers,
      );
      if (res.statusCode == 200) {
        final d = json.decode(res.body);
        if (d is Map<String, dynamic> && d['id'] != null) return d;
      }
    } catch (_) {}
    return null;
  }

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        if (_token.isNotEmpty) 'Authorization': 'Bearer $_token',
      };

  /// Starts a call for [rideId]. Returns the new call id, or null on failure.
  ///
  /// A failed start used to return null silently, leaving the driver looking at
  /// a dead call sheet with no idea why. The server's own reason is surfaced
  /// instead — e.g. 409 "Passenger is currently on another call".
  Future<String?> startCall(String rideId, {String callType = 'audio'}) async {
    if (rideId.isEmpty) {
      // ignore: avoid_print
      debugLog('startCall aborted: empty rideId');
      RidenSnackbar.error(
          title: 'Cannot Call', message: 'This ride is missing its ID.');
      return null;
    }
    try {
      final res = await http.post(
        Uri.parse(ApiConstants.callStartEndpoint),
        headers: _headers,
        body: json.encode({'ride_id': rideId, 'call_type': callType}),
      );
      if (res.statusCode == 200 || res.statusCode == 201) {
        final d = json.decode(res.body) as Map<String, dynamic>;
        return d['id']?.toString();
      }
      // ignore: avoid_print
      debugLog('startCall failed ${res.statusCode}: ${res.body} '
          '(sent ride_id=$rideId call_type=$callType role=$myRole id=$myId)');
      String reason = 'Could not start the call.';
      try {
        final d = json.decode(res.body);
        if (d is Map && d['detail'] != null) reason = d['detail'].toString();
      } catch (_) {
        // Non-JSON body (a bare "Internal Server Error") — keep the generic text.
      }
      RidenSnackbar.error(title: 'Call Failed', message: reason);
    } catch (e) {
      // ignore: avoid_print
      debugLog('startCall error: $e');
      RidenSnackbar.error(
          title: 'Call Failed', message: 'Could not reach the call service.');
    }
    return null;
  }

  Future<void> acceptCall(String callId, {String rideId = '', String callType = 'audio'}) =>
      _post(ApiConstants.callAcceptEndpoint, callId, rideId, callType);
  Future<void> rejectCall(String callId, {String rideId = '', String callType = 'audio'}) =>
      _post(ApiConstants.callRejectEndpoint, callId, rideId, callType);
  Future<void> endCall(String callId, {String rideId = '', String callType = 'audio'}) =>
      _post(ApiConstants.callEndEndpoint, callId, rideId, callType);

  Future<void> _post(String url, String callId, String rideId, String callType) async {
    if (callId.isEmpty) return;
    try {
      final res = await http.post(
        Uri.parse(url),
        headers: _headers,
        body: json.encode({
          'call_id': callId,
          'call_type': callType,
          if (rideId.isNotEmpty) 'ride_id': rideId,
        }),
      );
      // These used to fail silently, so a rejected accept looked like the call
      // had simply dropped.
      if (res.statusCode != 200 && res.statusCode != 201) {
        // ignore: avoid_print
        debugLog('call POST ${Uri.parse(url).path} failed ${res.statusCode}: ${res.body}');
      }
    } catch (e) {
      // ignore: avoid_print
      debugLog('call POST ${Uri.parse(url).path} error: $e');
    }
  }
}
