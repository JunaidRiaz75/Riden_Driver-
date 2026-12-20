import 'dart:async';
import 'dart:convert';
import 'dart:ui' show PlatformDispatcher;

import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/utils/authed_http.dart';
import 'package:riden_driver_app/utils/single_flight.dart';

/// The driver's answer to "may Riden check in on you by voice?" (PIPEDA).
///
/// `GET/POST /drivers/me/voice-consent` -> `{given, locale, decided_at,
/// withdrawn_at, consent_text_version, current_text_version, needs_reconsent}`.
class VoiceConsent {
  const VoiceConsent({
    required this.given,
    required this.locale,
    this.decidedAt,
    this.withdrawnAt,
    this.consentTextVersion,
    this.currentTextVersion,
    this.needsReconsent = false,
  });

  final bool given;

  /// `en-CA` or `fr-CA`: the language the check-in is spoken and heard in.
  final String locale;

  /// When the driver answered (`decided_at`; `recorded_at` on older servers).
  final DateTime? decidedAt;
  final DateTime? withdrawnAt;

  /// The wording of the consent the driver agreed to, and the wording in force
  /// now. When they differ the server sets [needsReconsent].
  final String? consentTextVersion;
  final String? currentTextVersion;

  /// The consent wording changed since the driver agreed: ask again.
  final bool needsReconsent;

  /// The driver has answered (yes or no). A `given: true` is an answer even if
  /// the server sent no timestamp.
  bool get isDecided => given || decidedAt != null || withdrawnAt != null;

  /// The consent sheet should be offered: never asked, or the wording changed.
  bool get needsPrompt => !isDecided || needsReconsent;

  /// Nothing recorded yet.
  static const VoiceConsent none = VoiceConsent(given: false, locale: 'en-CA');

  factory VoiceConsent.fromJson(Map<String, dynamic> j) {
    final locale = j['locale']?.toString().trim() ?? '';
    DateTime? when(String key) => DateTime.tryParse(j[key]?.toString() ?? '');
    String? text(String key) {
      final v = j[key]?.toString().trim() ?? '';
      return v.isEmpty ? null : v;
    }

    return VoiceConsent(
      // Only a literal `true` opts the driver in; anything else is "no".
      given: j['given'] == true,
      locale: locale.isEmpty ? 'en-CA' : locale,
      decidedAt: when('decided_at') ?? when('recorded_at'),
      withdrawnAt: when('withdrawn_at'),
      consentTextVersion: text('consent_text_version'),
      currentTextVersion: text('current_text_version'),
      needsReconsent: j['needs_reconsent'] == true,
    );
  }

  @override
  String toString() => 'VoiceConsent(given: $given, locale: $locale, decidedAt: $decidedAt, '
      'needsReconsent: $needsReconsent)';
}

/// `fr-CA` for a French device, `en-CA` for everything else — the two voices
/// the check-in speaks and understands.
String voiceLocaleFor(String? languageCode) =>
    (languageCode ?? '').toLowerCase() == 'fr' ? 'fr-CA' : 'en-CA';

class VoiceConsentException implements Exception {
  VoiceConsentException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// One HTTP round trip, injectable so the rules can be tested without a server.
typedef VoiceConsentTransport = Future<http.Response> Function(
  String method,
  Uri url, {
  String? body,
});

Future<http.Response> _authedTransport(String method, Uri url, {String? body}) =>
    method == 'POST' ? authedPost(url, body: body) : authedGet(url);

/// Owns the driver's voice-check-in opt-in.
///
/// The server's record is the only source of truth: nothing is cached across
/// app launches, an unreadable answer counts as "no", and the check-in socket
/// ([ArsbWsService]) never opens until [isOptedIn] says yes.
class ArsbVoiceConsentService {
  ArsbVoiceConsentService.custom({
    required VoiceConsentTransport transport,
    String Function()? languageCode,
  })  : _transport = transport,
        _languageCode =
            languageCode ?? (() => PlatformDispatcher.instance.locale.languageCode);

  ArsbVoiceConsentService._() : this.custom(transport: _authedTransport);

  static final ArsbVoiceConsentService I = ArsbVoiceConsentService._();

  final VoiceConsentTransport _transport;
  final String Function() _languageCode;

  /// The last answer read from or written to the server; null until the first
  /// successful read. The Settings toggle and the consent sheet bind to this.
  final Rxn<VoiceConsent> current = Rxn<VoiceConsent>();

  final StreamController<bool> _changes = StreamController<bool>.broadcast();

  /// Emits the new `given` value whenever the opt-in flips.
  Stream<bool> get changes => _changes.stream;

  final SingleFlight<VoiceConsent?> _refreshFlight = SingleFlight<VoiceConsent?>();

  /// Bumped by [clear], so a read or write that was already in flight for the
  /// previous driver cannot land in the next one's state.
  int _generation = 0;

  /// The consent sheet is offered at most once per app session, however many
  /// times Home is rebuilt.
  bool _promptedThisSession = false;
  bool get promptedThisSession => _promptedThisSession;
  void markPrompted() => _promptedThisSession = true;

  /// Reads the answer from the server. Returns null (leaving [current] as it
  /// was) when it cannot be read.
  Future<VoiceConsent?> refresh() => _refreshFlight.run(_read);

  Future<VoiceConsent?> _read() async {
    final gen = _generation;
    try {
      final res = await _transport(
        'GET',
        Uri.parse(ApiConstants.voiceConsentEndpoint),
      );
      // Signed out (or switched accounts) while the request was in flight: this
      // answer belongs to the previous driver.
      if (gen != _generation) return null;
      if (res.statusCode == 404) {
        // Never asked (or the API predates the feature): not opted in.
        _set(VoiceConsent.none);
        return VoiceConsent.none;
      }
      if (res.statusCode != 200) return null;
      final body = json.decode(res.body);
      if (body is! Map) return null;
      final consent = VoiceConsent.fromJson(Map<String, dynamic>.from(body));
      _set(consent);
      return consent;
    } catch (_) {
      return null;
    }
  }

  /// True only when the server holds `given: true` for this driver. Fails
  /// closed: if the answer cannot be read, the answer is "no" — except that
  /// with [fresh] an unreadable re-read falls back to what was last known
  /// (offline, nothing could connect anyway).
  ///
  /// [fresh] asks the server again instead of trusting what this process
  /// remembers; used when a ride starts, so a withdrawal made on another device
  /// (or by support) is honoured.
  Future<bool> isOptedIn({bool fresh = false}) async {
    final VoiceConsent? known;
    if (fresh) {
      known = await refresh() ?? current.value;
    } else {
      known = current.value ?? await refresh();
    }
    return known?.given == true;
  }

  /// Records the driver's answer. Throws [VoiceConsentException] when the
  /// server does not confirm it — the app never assumes consent it could not
  /// store.
  ///
  /// Agreeing sends the locale and, when the server told us which wording is in
  /// force, `consent_text_version` (so the record names what was agreed to).
  /// Withdrawing sends only `given: false`.
  Future<VoiceConsent> setConsent(bool given) async {
    final gen = _generation;
    final locale = voiceLocaleFor(_languageCode());
    final version = current.value?.currentTextVersion;
    final body = given
        ? <String, Object>{
            'given': true,
            'locale': locale,
            'consent_text_version': ?version,
          }
        : <String, Object>{'given': false};
    final http.Response res;
    try {
      res = await _transport(
        'POST',
        Uri.parse(ApiConstants.voiceConsentEndpoint),
        body: json.encode(body),
      );
    } catch (_) {
      throw VoiceConsentException(
        'Couldn\'t reach Riden. Check your connection and try again.',
      );
    }
    if (res.statusCode != 200 && res.statusCode != 201) {
      throw VoiceConsentException(_reason(res));
    }
    VoiceConsent fallback() => VoiceConsent(
          given: given,
          locale: locale,
          decidedAt: DateTime.now(),
          consentTextVersion: given ? version : null,
          currentTextVersion: version,
        );
    VoiceConsent saved;
    try {
      final decoded = json.decode(res.body);
      saved = decoded is Map ? VoiceConsent.fromJson(Map<String, dynamic>.from(decoded)) : fallback();
    } catch (_) {
      saved = fallback();
    }
    // The server accepted the POST; trust the answer we sent over a body that
    // contradicts it (e.g. a cached read).
    if (saved.given != given) {
      saved = VoiceConsent(
        given: given,
        locale: saved.locale,
        decidedAt: saved.decidedAt ?? DateTime.now(),
        withdrawnAt: saved.withdrawnAt,
        consentTextVersion: saved.consentTextVersion,
        currentTextVersion: saved.currentTextVersion,
      );
    }
    // Agreeing to the current wording settles any re-consent request.
    if (given && saved.needsReconsent) {
      saved = VoiceConsent(
        given: true,
        locale: saved.locale,
        decidedAt: saved.decidedAt,
        withdrawnAt: saved.withdrawnAt,
        consentTextVersion: saved.currentTextVersion ?? saved.consentTextVersion,
        currentTextVersion: saved.currentTextVersion,
      );
    }
    if (gen != _generation) return saved; // signed out meanwhile: do not store
    _set(saved);
    return saved;
  }

  void _set(VoiceConsent consent) {
    final before = current.value?.given ?? false;
    current.value = consent;
    if (consent.given != before) _changes.add(consent.given);
  }

  /// Forgets everything — the next account on this phone starts clean.
  void clear() {
    _generation++;
    final wasOn = current.value?.given ?? false;
    current.value = null;
    _promptedThisSession = false;
    if (wasOn) _changes.add(false);
  }

  static String _reason(http.Response res) {
    try {
      final d = json.decode(res.body);
      if (d is Map && d['detail'] is String) return d['detail'] as String;
    } catch (_) {}
    return 'Something went wrong (${res.statusCode}). Please try again.';
  }
}
