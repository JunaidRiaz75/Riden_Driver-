import 'dart:convert';

/// A backend account id: a 24-character hex Mongo ObjectId.
bool isBackendId(String? id) =>
    id != null && RegExp(r'^[0-9a-fA-F]{24}$').hasMatch(id.trim());

/// The `sub` claim of a JWT (the backend user id), read without verifying
/// the signature — the server does that. '' when the token isn't a JWT.
String jwtSubject(String token) {
  try {
    final parts = token.split('.');
    if (parts.length != 3) return '';
    final payload = utf8.decode(base64Url.decode(base64Url.normalize(parts[1])));
    final map = json.decode(payload);
    return map is Map ? (map['sub']?.toString() ?? '') : '';
  } catch (_) {
    return '';
  }
}

/// The driver's backend id for server calls and the driver socket. Sign-in
/// can leave the stored user id as the email (password sign-in) or the
/// Firebase uid (Google / phone sign-in) until the profile loads; the access
/// token's `sub` is the real id from the first moment of the session.
String backendDriverId({required String storedId, required String token}) {
  if (isBackendId(storedId)) return storedId.trim();
  final sub = jwtSubject(token);
  return isBackendId(sub) ? sub : storedId;
}
