/// What the passenger asked for, as the API sends it on a ride:
///
///   `passenger_preferences`: {temperature, conversation, music}. Comfort
///       choices ("cool"/"warm", "chatty"/"quiet", "on"/"off", or
///       "no_preference"). Not sensitive; present on offers and on the
///       assigned ride.
///   `accessibility_needs`: [{key, label}, ...] or null. SENSITIVE: the
///       server sends it only to the driver the ride is assigned to, while
///       the trip is in progress. Show it only on the accepted-ride sheets,
///       never in a notification, a log or anywhere the offer is shown.
///
/// Parsing is defensive: an older server omits both keys, a newer one may add
/// values this build does not know, and neither may ever break the ride.
///
/// Nothing here prints a value (`toString` is value-free) so a preference can
/// not end up in a log line by accident.
library;

import 'dart:convert';

/// The keys that carry a passenger's preferences on a ride payload.
const List<String> kPreferenceJsonKeys = ['passenger_preferences', 'accessibility_needs'];

/// A copy of a response body that is safe to print: the preference keys are
/// replaced wherever they appear, and a body that is not JSON is not printed
/// at all (it could carry anything). Use this for every log of a ride payload.
String redactPreferencesForLog(String body) {
  try {
    return jsonEncode(_redact(jsonDecode(body)));
  } catch (_) {
    return '[body not printed]';
  }
}

dynamic _redact(dynamic v) {
  if (v is Map) {
    return {
      for (final e in v.entries)
        e.key: kPreferenceJsonKeys.contains(e.key) ? '[redacted]' : _redact(e.value),
    };
  }
  if (v is List) return [for (final e in v) _redact(e)];
  return v;
}

class AccessibilityNeedInfo {
  const AccessibilityNeedInfo(this.key, this.label);
  final String key;

  /// Plain-language text for the driver (from the server, or this build's own
  /// wording for a key it knows when the server sent none).
  final String label;

  @override
  bool operator ==(Object other) =>
      other is AccessibilityNeedInfo && key == other.key && label == other.label;

  @override
  int get hashCode => Object.hash(key, label);
}

/// One small chip: which preference, which choice, and its words.
class ComfortChip {
  const ComfortChip(this.kind, this.value, this.label);
  final String kind; // temperature | conversation | music
  final String value;
  final String label;

  @override
  bool operator ==(Object other) =>
      other is ComfortChip && kind == other.kind && value == other.value && label == other.label;

  @override
  int get hashCode => Object.hash(kind, value, label);
}

class PassengerRidePrefs {
  const PassengerRidePrefs({
    this.temperature = noPreference,
    this.conversation = noPreference,
    this.music = noPreference,
    this.accessibilityNeeds = const [],
  });

  static const String noPreference = 'no_preference';

  /// Nothing to show (also what an older server's ride parses to).
  static const PassengerRidePrefs none = PassengerRidePrefs();

  final String temperature;
  final String conversation;
  final String music;
  final List<AccessibilityNeedInfo> accessibilityNeeds;

  static const _temperature = {'cool': 'Prefers cool', 'warm': 'Prefers warm'};
  static const _conversation = {'chatty': 'Enjoys a chat', 'quiet': 'Prefers quiet'};
  static const _music = {'on': 'Music on', 'off': 'Music off'};

  /// Wording for the keys this build knows, used when the server sent no label.
  static const _needFallback = {
    'wheelchair': 'Wheelchair - needs space to load it',
    'hearing_loop': 'Deaf or hard of hearing',
    'visual_impairment': 'Blind or low vision',
    'service_animal': 'Travelling with a service animal',
    'extra_time': 'Needs extra time to get in and out',
    'other': 'Other accessibility need - ask the rider',
  };

  /// Reads the two keys off a ride payload (the accept response, `/live`'s
  /// `ride`, an activities item, an offer in the available list).
  factory PassengerRidePrefs.fromRideJson(dynamic ride) {
    if (ride is! Map) return none;
    final comfort = ride['passenger_preferences'];
    String pick(String key, Map<String, String> allowed) {
      final v = comfort is Map ? comfort[key] : null;
      return v is String && allowed.containsKey(v) ? v : noPreference;
    }

    return PassengerRidePrefs(
      temperature: pick('temperature', _temperature),
      conversation: pick('conversation', _conversation),
      music: pick('music', _music),
      accessibilityNeeds: _parseNeeds(ride['accessibility_needs']),
    );
  }

  static List<AccessibilityNeedInfo> _parseNeeds(dynamic raw) {
    if (raw is! List) return const [];
    final out = <AccessibilityNeedInfo>[];
    final seen = <String>{};
    for (final e in raw) {
      String? key;
      String? label;
      if (e is Map) {
        key = e['key']?.toString().trim();
        label = e['label']?.toString().trim();
      } else if (e is String) {
        key = e.trim();
      }
      if (key == null || key.isEmpty || !seen.add(key)) continue;
      final text = (label != null && label.isNotEmpty) ? label : (_needFallback[key] ?? _humanise(key));
      out.add(AccessibilityNeedInfo(key, text));
    }
    return List.unmodifiable(out);
  }

  static String _humanise(String key) {
    final s = key.replaceAll('_', ' ').trim();
    return s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
  }

  /// The comfort chips to show, in a fixed order, only for choices that were
  /// actually made ("no preference" says nothing, so it shows nothing).
  List<ComfortChip> get comfortChips => [
        if (_temperature.containsKey(temperature)) ComfortChip('temperature', temperature, _temperature[temperature]!),
        if (_conversation.containsKey(conversation))
          ComfortChip('conversation', conversation, _conversation[conversation]!),
        if (_music.containsKey(music)) ComfortChip('music', music, _music[music]!),
      ];

  bool get hasComfort => comfortChips.isNotEmpty;
  bool get hasAccessibility => accessibilityNeeds.isNotEmpty;

  /// Nothing at all to show: the sheets then draw nothing (no empty card).
  bool get isEmpty => !hasComfort && !hasAccessibility;
  bool get isNotEmpty => !isEmpty;

  @override
  bool operator ==(Object other) =>
      other is PassengerRidePrefs &&
      temperature == other.temperature &&
      conversation == other.conversation &&
      music == other.music &&
      _listEq(accessibilityNeeds, other.accessibilityNeeds);

  @override
  int get hashCode => Object.hash(temperature, conversation, music, Object.hashAll(accessibilityNeeds));

  // Deliberately no values: a preference never belongs in a log line.
  @override
  String toString() => 'PassengerRidePrefs(${isEmpty ? 'empty' : 'set'})';

  static bool _listEq(List a, List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
