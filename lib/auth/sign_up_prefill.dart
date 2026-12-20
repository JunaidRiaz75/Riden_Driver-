import 'package:riden_driver_app/services/country_service.dart';

/// What sign-in hands to sign-up when the email or phone the driver typed has
/// no account (POST /auth/login → 404, or /otp/send says the phone is
/// unknown): instead of an error, sign-up opens with that value filled in.
///
/// It travels as SignupScreen's constructor argument (`Get.to(() =>
/// SignupScreen(prefill: prefill))`), not in a GetX controller: each screen
/// owns its fields and the value must arrive before the first frame; it lives
/// exactly as long as the sign-up screen does. The password is never carried
/// over.
class SignUpPrefill {
  const SignUpPrefill({this.email, this.phoneNational, this.country, this.typed});

  /// The typed email, trimmed.
  final String? email;

  /// The typed phone number as national digits (no country code, no trunk 0),
  /// ready for sign-up's phone field.
  final String? phoneNational;

  /// The country whose dial code the typed number carried ("+92…"). Null when
  /// the number had no code: sign-up then keeps the country it detects.
  final Country? country;

  /// Exactly what the driver typed, for the "no account yet" line.
  final String? typed;

  bool get hasValue => email != null || phoneNational != null;

  /// Reads the route argument; anything else (or nothing) is no prefill.
  static SignUpPrefill? fromArguments(Object? arguments) =>
      arguments is SignUpPrefill && arguments.hasValue ? arguments : null;

  /// Splits what was typed into the sign-in "Email or Phone Number" field.
  /// [preferredIso] picks between countries sharing a dial code (+1 is
  /// Canada, the US and Jamaica): the detected country wins when it matches.
  factory SignUpPrefill.fromIdentifier(String raw, {String? preferredIso}) {
    final typed = raw.trim();
    if (typed.isEmpty) return const SignUpPrefill();
    if (typed.contains('@')) return SignUpPrefill(email: typed, typed: typed);

    final digits = typed.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length < 7) return SignUpPrefill(typed: typed);

    if (typed.startsWith('+') || typed.startsWith('00')) {
      final international = typed.startsWith('00') ? digits.substring(2) : digits;
      final match = _countryFor(international, preferredIso);
      if (match != null) {
        final national = international
            .substring(match.dialCode.length - 1)
            .replaceFirst(RegExp(r'^0+'), '');
        return SignUpPrefill(phoneNational: national, country: match, typed: typed);
      }
      return SignUpPrefill(phoneNational: international, typed: typed);
    }

    // North American 11 digits typed as "1 204 …" without the plus.
    if (digits.length == 11 && digits.startsWith('1')) {
      return SignUpPrefill(
        phoneNational: digits.substring(1),
        country: _countryFor(digits, preferredIso),
        typed: typed,
      );
    }
    return SignUpPrefill(
        phoneNational: digits.replaceFirst(RegExp(r'^0+'), ''), typed: typed);
  }

  /// The country with the longest dial code that [digits] starts with.
  static Country? _countryFor(String digits, String? preferredIso) {
    Country? best;
    for (final c in CountryService.countries) {
      final code = c.dialCode.replaceAll('+', '');
      if (!digits.startsWith(code)) continue;
      final longer = best == null || code.length > best.dialCode.length - 1;
      final sameButPreferred = best != null &&
          code.length == best.dialCode.length - 1 &&
          c.iso == preferredIso;
      if (longer || sameButPreferred) best = c;
    }
    return best;
  }
}
