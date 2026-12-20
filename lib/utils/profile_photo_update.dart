/// The answer of `PUT /drivers/profile {profile_picture}` for a new photo.
///
/// A driver who has no photo yet (signed up without one) gets it applied at
/// once: `applied_fields` contains `profile_picture` and
/// `profile.profile_picture` is the stored URL. A driver who already has a
/// photo gets the admin-review flow (`profile_picture` in `pending_fields`).
/// An older server sends neither list: treated as review, as before.
class ProfilePhotoUpdate {
  const ProfilePhotoUpdate({required this.applied, this.url});

  /// The photo is live now (no admin review).
  final bool applied;

  /// The stored photo URL when [applied].
  final String? url;

  static ProfilePhotoUpdate parse(Object? body, {String? uploadedUrl}) {
    if (body is! Map) return const ProfilePhotoUpdate(applied: false);
    final applied = body['applied_fields'];
    final pending = body['pending_fields'];
    final isApplied =
        applied is List &&
        applied.map((e) => e.toString()).contains('profile_picture') &&
        !(pending is List &&
            pending.map((e) => e.toString()).contains('profile_picture'));
    if (!isApplied) return const ProfilePhotoUpdate(applied: false);
    final profile = body['profile'];
    final raw = profile is Map ? profile['profile_picture']?.toString() : null;
    final url = (raw == null || raw.isEmpty) ? uploadedUrl : raw;
    return ProfilePhotoUpdate(applied: true, url: url);
  }
}

/// `license_number` from a profile body (top level, or its `profile` /
/// `driver_profile`), or null when there is none yet.
String? licenceNumberOf(Object? body) {
  if (body is! Map) return null;
  for (final source in [body, body['profile'], body['driver_profile']]) {
    if (source is! Map) continue;
    final v = source['license_number']?.toString().trim();
    if (v != null && v.isNotEmpty && v != 'null') return v;
  }
  return null;
}
