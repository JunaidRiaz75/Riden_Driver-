import 'dart:convert';
import 'dart:typed_data';

import 'package:riden_driver_app/models/liveness_result.dart';

/// Everything the ARSB M-02 check-in socket (`/ws/checkin`) sends the driver
/// app, parsed once here so the rest of the app never touches raw JSON.
///
/// Wire shapes (server -> app), one JSON text frame each:
///   {type:"CHECK_IN_REQUEST", ride_id, text, audio_b64, challenge_word, respond_within_s}
///   {type:"NUDGE", text, audio_b64}
///   {type:"COACHING", text}
///   {type:"GEOFENCE_ALERT", zone_name, restriction, distance_m, severity?}
///   {type:"LIVENESS", liveness:"pass"|"retry"|"fail", liveness_reason:string|null}
///
/// The parser is deliberately forgiving about field *types* (numbers arrive as
/// strings, a field goes missing) and strict about *shape*: a frame that is not
/// a JSON object, or has no `type`, is dropped rather than half-parsed. A type
/// this build does not know about comes back as [ArsbUnknownMessage] so a newer
/// server never crashes an older app.
sealed class ArsbMessage {
  const ArsbMessage();

  /// Parses one websocket frame ([raw] is normally the frame's text, but an
  /// already-decoded map is accepted too). Returns null for anything that is
  /// not a usable message — never throws.
  static ArsbMessage? tryParse(Object? raw) {
    try {
      Object? decoded = raw;
      if (raw is String) {
        decoded = jsonDecode(raw);
      }
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);
      final type = _str(map['type']).toUpperCase();
      if (type.isEmpty) return null;
      switch (type) {
        case 'CHECK_IN_REQUEST':
          return ArsbCheckInRequest._fromMap(map);
        case 'NUDGE':
          return ArsbNudge._fromMap(map);
        case 'COACHING':
          return ArsbCoaching._fromMap(map);
        case 'GEOFENCE_ALERT':
          return ArsbGeofenceAlert._fromMap(map);
        case 'ERROR':
          return ArsbServerError._fromMap(map);
        case 'LIVENESS':
          return ArsbLiveness._fromMap(map);
        default:
          return ArsbUnknownMessage(type);
      }
    } catch (_) {
      return null;
    }
  }
}

/// How long the driver has to answer when the server does not say.
const int kArsbDefaultRespondWithinS = 30;
const int kArsbMinRespondWithinS = 5;
const int kArsbMaxRespondWithinS = 120;

/// The audio the server speaks is MP3 (plays natively on iOS and Android)
/// unless the message's `audio_mime` says otherwise.
const String kArsbDefaultAudioMime = 'audio/mpeg';

/// "Are you OK?" — the driver must say [challengeWord] aloud within
/// [respondWithinS] seconds (the word defeats a replayed recording).
class ArsbCheckInRequest extends ArsbMessage {
  const ArsbCheckInRequest({
    required this.rideId,
    required this.text,
    required this.audioB64,
    required this.challengeWord,
    required this.respondWithinS,
    this.audioMime = kArsbDefaultAudioMime,
  });

  final String rideId;

  /// What the prompt says. Always present so the app can speak it with the
  /// phone's own voice when [audioB64] is empty or cannot be played.
  final String text;

  /// Base64 of the server-synthesised prompt. May be empty.
  final String audioB64;
  final String audioMime;
  final String challengeWord;
  final int respondWithinS;

  Duration get respondWithin => Duration(seconds: respondWithinS);

  static ArsbCheckInRequest? _fromMap(Map<String, dynamic> m) {
    final text = _str(m['text']);
    final word = _str(m['challenge_word']);
    // Nothing to say and nothing to repeat back: there is no check-in to show.
    if (text.isEmpty && word.isEmpty) return null;
    return ArsbCheckInRequest(
      rideId: _str(m['ride_id']),
      text: text,
      audioB64: _str(m['audio_b64']),
      audioMime: _mime(m),
      challengeWord: word,
      respondWithinS: _respondWithin(m['respond_within_s']),
    );
  }
}

/// A short spoken/shown nudge from the server.
///
/// A NUDGE means *something needs attention*: the reply was not understood
/// ("Sorry, I didn't catch that", [retry]), a word was missing ('Please also
/// say the word "maple"'), a replay of the prompt ([replay]), or a contextual
/// check-in. A clear, correct reply gets **no** NUDGE at all — the one
/// exception is the answer to an in-app CONFIRM tap, which the server
/// acknowledges with a NUDGE.
class ArsbNudge extends ArsbMessage {
  const ArsbNudge({
    required this.text,
    required this.audioB64,
    this.audioMime = kArsbDefaultAudioMime,
    this.retry = false,
    this.replay = false,
  });

  final String text;
  final String audioB64;
  final String audioMime;

  /// The driver should try again.
  final bool retry;

  /// The server is replaying the prompt ("repeat that").
  final bool replay;

  bool get isEmpty => text.isEmpty && audioB64.isEmpty;

  static ArsbNudge _fromMap(Map<String, dynamic> m) => ArsbNudge(
        text: _str(m['text']),
        audioB64: _str(m['audio_b64']),
        audioMime: _mime(m),
        retry: _bool(m['retry']),
        replay: _bool(m['replay']),
      );
}

/// The server could not do what the app asked: `{type:"ERROR", code, …}`.
/// Known codes are in [ArsbErrorCode].
class ArsbServerError extends ArsbMessage {
  const ArsbServerError({required this.code, this.message = ''});

  /// Lower-case code: `bad_audio`, `rate_limited`, `voice_consent_required`,
  /// `no_open_checkin`, or anything newer.
  final String code;
  final String message;

  static ArsbServerError _fromMap(Map<String, dynamic> m) {
    var code = _str(m['code']);
    if (code.isEmpty) code = _str(m['error']);
    if (code.isEmpty) code = _str(m['reason']);
    final message = _str(m['message']).isNotEmpty ? _str(m['message']) : _str(m['detail']);
    return ArsbServerError(code: code.toLowerCase(), message: message);
  }
}

/// ERROR codes the app reacts to.
abstract class ArsbErrorCode {
  /// The recording could not be used (too short / unreadable).
  static const String badAudio = 'bad_audio';

  /// Too many attempts too fast.
  static const String rateLimited = 'rate_limited';

  /// The driver has not (or no longer) opted in server-side.
  static const String voiceConsentRequired = 'voice_consent_required';

  /// There is no check-in waiting for an answer (it already ended).
  static const String noOpenCheckin = 'no_open_checkin';
}

/// Post-event coaching tip ("Smooth braking there — nice.").
class ArsbCoaching extends ArsbMessage {
  const ArsbCoaching({required this.text});

  final String text;

  static ArsbCoaching? _fromMap(Map<String, dynamic> m) {
    final text = _str(m['text']);
    if (text.isEmpty) return null; // an empty banner helps nobody
    return ArsbCoaching(text: text);
  }
}

/// The driver is near or inside a restricted zone.
class ArsbGeofenceAlert extends ArsbMessage {
  const ArsbGeofenceAlert({
    required this.zoneName,
    required this.restriction,
    this.distanceM,
    this.severity,
  });

  final String zoneName;

  /// The zone's restriction as the server names it (`no_stopping`, `school`…).
  final String restriction;

  /// Metres to the zone boundary; null when the server did not say. Zero (or
  /// near it) means the driver is already inside.
  final double? distanceM;

  /// `info` | `warning` | `critical` when the server grades the alert.
  final String? severity;

  static ArsbGeofenceAlert? _fromMap(Map<String, dynamic> m) {
    final zone = _str(m['zone_name']);
    final restriction = _str(m['restriction']);
    if (zone.isEmpty && restriction.isEmpty) return null;
    final distance = _num(m['distance_m']);
    final severity = _str(m['severity']).toLowerCase();
    return ArsbGeofenceAlert(
      zoneName: zone,
      restriction: restriction,
      distanceM: distance != null && distance >= 0 ? distance.toDouble() : null,
      severity: severity.isEmpty ? null : severity,
    );
  }
}

/// M-02's voice-liveness verdict for the reply the driver just sent:
/// `{type:"LIVENESS", liveness:"pass"|"retry"|"fail", liveness_reason:string|null}`.
///
/// Only sent while the server enforces liveness. `pass`: the recording was live
/// speech. `retry`: it was not good enough (the reply is NOT accepted and the
/// check-in stays open); [LivenessResult.reason] says why. `fail`: the third
/// non-pass in a row (no reason; the server escalates). A frame whose verdict
/// is missing or unrecognised is dropped like any other unreadable frame.
class ArsbLiveness extends ArsbMessage {
  const ArsbLiveness(this.result);

  final LivenessResult result;

  static ArsbLiveness? _fromMap(Map<String, dynamic> m) {
    final result = LivenessResult.tryParse(m);
    return result == null ? null : ArsbLiveness(result);
  }
}

/// A message type this build does not recognise.
class ArsbUnknownMessage extends ArsbMessage {
  const ArsbUnknownMessage(this.type);
  final String type;
}

/// The one frame the app sends up the check-in socket: the driver's spoken
/// reply as a base64 WAV (16 kHz, mono, PCM).
String encodeArsbAudioFrame(Uint8List wavBytes) => jsonEncode({
      'type': 'AUDIO',
      'audio_b64': base64Encode(wavBytes),
      'mime': 'audio/wav',
    });

/// The in-app "I'm OK" tap: exactly `{"type":"CONFIRM"}`. Only meaningful on a
/// verified socket during an open check-in; the server answers with a NUDGE.
String encodeArsbConfirmFrame() => jsonEncode({'type': 'CONFIRM'});

/// Decodes a message's `audio_b64`, or null when it is empty or not valid
/// base64 (the caller then falls back to speaking the text).
Uint8List? decodeArsbAudio(String audioB64) {
  final cleaned = audioB64.trim();
  if (cleaned.isEmpty) return null;
  try {
    final bytes = base64Decode(cleaned);
    return bytes.isEmpty ? null : bytes;
  } catch (_) {
    return null;
  }
}

// ── field coercion ──────────────────────────────────────────────────────────

String _str(Object? v) => v == null ? '' : v.toString().trim();

bool _bool(Object? v) => v == true || (v is String && v.trim().toLowerCase() == 'true');

num? _num(Object? v) {
  if (v is num) return v.isFinite ? v : null;
  if (v is String) {
    final n = num.tryParse(v.trim());
    return (n != null && n.isFinite) ? n : null;
  }
  return null;
}

int _respondWithin(Object? v) {
  final n = _num(v);
  if (n == null || n <= 0) return kArsbDefaultRespondWithinS;
  return n.round().clamp(kArsbMinRespondWithinS, kArsbMaxRespondWithinS);
}

/// The prompt audio's MIME type: the message's `audio_mime` (or `mime`) when it
/// names one, else MP3. A format this phone cannot play falls back to speaking
/// the text.
String _mime(Map<String, dynamic> m) {
  final explicit = _str(m['audio_mime']);
  if (explicit.isNotEmpty) return explicit;
  final generic = _str(m['mime']);
  return generic.isEmpty ? kArsbDefaultAudioMime : generic;
}
