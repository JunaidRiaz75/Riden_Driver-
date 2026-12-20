import 'dart:convert';
import 'dart:typed_data';

import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../utils/image_type.dart' as image_type;

import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/models/photo_verification_status.dart';
import 'package:riden_driver_app/utils/authed_http.dart';

/// What GET /drivers/me/photo-verification gave.
class PhotoVerificationFetch {
  const PhotoVerificationFetch._(this.status, this.unsupported);

  /// The server's answer (200).
  const PhotoVerificationFetch.ok(PhotoVerificationStatus s) : this._(s, false);

  /// 404: a server that predates photo verification. Everything hides.
  const PhotoVerificationFetch.unsupported() : this._(null, true);

  /// Offline, 5xx, junk: nothing is known, try again.
  const PhotoVerificationFetch.failed() : this._(null, false);

  final PhotoVerificationStatus? status;
  final bool unsupported;

  bool get ok => status != null;

  /// Nothing to show: an older server or the market's flag is off.
  bool get hidden => unsupported || (status != null && !status!.enabled);
}

enum SelfieUploadOutcome {
  /// 200: sent, now waiting for review.
  sent,

  /// 404 PHOTO_VERIFICATION_DISABLED (flag turned off) or an older server.
  disabled,

  /// 404 PHOTO_VERIFICATION_NOT_FOUND.
  notFound,

  /// 409 PHOTO_VERIFICATION_EXPIRED: too late, going online is now locked.
  expired,

  /// 409 PHOTO_VERIFICATION_NOT_OPEN: already sent or decided.
  notOpen,

  /// 400: not an image the server accepts (or empty).
  badImage,

  /// Offline / 5xx / anything else: the same photo can be sent again.
  failed,
}

class SelfieUploadResult {
  const SelfieUploadResult(this.outcome, {this.status, this.message});
  final SelfieUploadOutcome outcome;

  /// The GET body the 200 carries.
  final PhotoVerificationStatus? status;

  /// The server's own words, when it sent any.
  final String? message;
}

typedef PhotoGet = Future<http.Response> Function(Uri url);

/// Sends one multipart request (built fresh per attempt so a 401 can be
/// retried).
typedef PhotoMultipartSend =
    Future<http.Response> Function(http.MultipartRequest Function() build);

Future<http.Response> _defaultSend(
  http.MultipartRequest Function() build,
) async {
  final auth = Get.find<AuthController>();
  Future<http.Response> once() async {
    final req = build()
      ..headers['Authorization'] = 'Bearer ${auth.token.value}'
      ..headers['Accept'] = 'application/json';
    final streamed = await req.send().timeout(const Duration(seconds: 30));
    return http.Response.fromStream(streamed);
  }

  var res = await once();
  if (res.statusCode == 401 && await auth.refreshToken()) res = await once();
  return res;
}

/// GET /drivers/me/photo-verification and
/// POST /drivers/me/photo-verification/{id}/selfie (multipart `file`).
class PhotoVerificationRepository {
  PhotoVerificationRepository({PhotoGet? get, PhotoMultipartSend? send})
    : _get = get ?? ((u) => authedGet(u)),
      _send = send ?? _defaultSend;

  final PhotoGet _get;
  final PhotoMultipartSend _send;

  static String get _root =>
      '${ApiConstants.baseUrl.replaceAll('/auth', '')}/drivers/me/photo-verification';

  static Uri get statusUri => Uri.parse(_root);

  static Uri selfieUri(String id) =>
      Uri.parse('$_root/${Uri.encodeComponent(id)}/selfie');

  Future<PhotoVerificationFetch> fetch() async {
    try {
      final res = await _get(statusUri);
      if (res.statusCode == 200) {
        return PhotoVerificationFetch.ok(
          PhotoVerificationStatus.parse(jsonDecode(res.body)),
        );
      }
      if (res.statusCode == 404) {
        return const PhotoVerificationFetch.unsupported();
      }
    } catch (_) {}
    return const PhotoVerificationFetch.failed();
  }

  /// JPEG or PNG by magic bytes (see lib/utils/image_type.dart).
  static MediaType? imageTypeOf(Uint8List bytes) => image_type.imageTypeOf(bytes);

  Future<SelfieUploadResult> uploadSelfie(String id, Uint8List bytes) async {
    final type = imageTypeOf(bytes);
    if (bytes.isEmpty || type == null) {
      return const SelfieUploadResult(SelfieUploadOutcome.badImage);
    }
    final ext = type.subtype == 'png' ? 'png' : 'jpg';
    http.Response res;
    try {
      res = await _send(
        () => http.MultipartRequest('POST', selfieUri(id))
          ..files.add(
            http.MultipartFile.fromBytes(
              'file',
              bytes,
              filename: 'selfie.$ext',
              contentType: type,
            ),
          ),
      );
    } catch (_) {
      return const SelfieUploadResult(SelfieUploadOutcome.failed);
    }
    Map? detail;
    Object? body;
    try {
      body = jsonDecode(res.body);
      final d = body is Map ? body['detail'] : null;
      if (d is Map) detail = d;
    } catch (_) {}
    final code = detail?['code']?.toString();
    final message = detail?['message']?.toString();
    switch (res.statusCode) {
      case 200:
        return SelfieUploadResult(
          SelfieUploadOutcome.sent,
          status: PhotoVerificationStatus.parse(body),
        );
      case 404:
        return SelfieUploadResult(
          code == 'PHOTO_VERIFICATION_NOT_FOUND'
              ? SelfieUploadOutcome.notFound
              : SelfieUploadOutcome.disabled,
          message: message,
        );
      case 409:
        return SelfieUploadResult(
          code == 'PHOTO_VERIFICATION_EXPIRED'
              ? SelfieUploadOutcome.expired
              : code == 'PHOTO_VERIFICATION_NOT_OPEN'
              ? SelfieUploadOutcome.notOpen
              : SelfieUploadOutcome.failed,
          message: message,
        );
      case 400:
      case 413:
      case 422:
        return SelfieUploadResult(
          SelfieUploadOutcome.badImage,
          message: message,
        );
      default:
        return const SelfieUploadResult(SelfieUploadOutcome.failed);
    }
  }
}
