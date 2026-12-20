/// Canadian GST/HST registration number: the 9-digit Business Number, "RT",
/// then the 4-digit program account — e.g. "123456789 RT 0001".
///
/// The check is format only (no checksum) so a real number is never refused;
/// the server runs the same check and stores the normalised form.
library;

/// Stored / sent form: "123456789RT0001".
final RegExp _gstPattern = RegExp(r'^\d{9}RT\d{4}$');

const String gstFormatMessage =
    'Enter your GST/HST number as 9 digits, then RT and 4 digits, '
    'e.g. 123456789 RT 0001.';

const String gstHelpText =
    'Rideshare drivers in Canada must register for GST/HST. '
    'Format: 123456789 RT 0001.';

const String gstRequiredMessage =
    'Add your GST/HST number to save your payout details.';

/// CRA's "Register for a GST/HST account" page.
final Uri gstRegisterUrl = Uri.parse(
  'https://www.canada.ca/en/revenue-agency/services/tax/businesses/topics/'
  'gst-hst-businesses/account-register.html',
);

/// Upper-cases and drops spaces and dashes: "123456789 rt-0001" →
/// "123456789RT0001".
String normalizeGstNumber(String raw) =>
    raw.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();

bool isValidGstNumber(String raw) =>
    _gstPattern.hasMatch(normalizeGstNumber(raw));

/// Display form "123456789 RT 0001"; anything that isn't a valid number is
/// shown as it came.
String formatGstNumber(String raw) {
  final n = normalizeGstNumber(raw);
  if (!_gstPattern.hasMatch(n)) return raw.trim();
  return '${n.substring(0, 9)} RT ${n.substring(11)}';
}

/// Form validator: empty is fine unless the server says the number is
/// required.
String? validateGstInput(String? raw, {required bool required}) {
  final t = (raw ?? '').trim();
  if (t.isEmpty) return required ? gstRequiredMessage : null;
  return isValidGstNumber(t) ? null : gstFormatMessage;
}
