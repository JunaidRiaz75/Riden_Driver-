import 'dart:convert';

/// The trip check handshake with the API.
///
/// The app says it can show a question with `X-Trip-Check: 1`. When the
/// driver's and rider's locations don't line up, the server answers 409
/// [tripCheckConfirmCode] with the words to show. Repeating the request with
/// `X-Trip-Check: confirmed` always goes through. A request without the
/// header (a car screen, a saved offline tap) is never asked.
const String tripCheckHeader = 'X-Trip-Check';
const String tripCheckCanAsk = '1';
const String tripCheckConfirmed = 'confirmed';
const String tripCheckConfirmCode = 'TRIP_CHECK_CONFIRM';

/// What the server wants the driver to double check, in its own words.
class TripCheckQuestion {
  const TripCheckQuestion({
    required this.title,
    required this.message,
    required this.backLabel,
    required this.confirmLabel,
  });

  final String title;
  final String message;
  final String backLabel;
  final String confirmLabel;

  /// The question in a 409 body, or null when the body isn't one.
  static TripCheckQuestion? fromBody(String body) {
    try {
      final data = json.decode(body);
      final detail = data is Map ? data['detail'] : null;
      if (detail is! Map || detail['code'] != tripCheckConfirmCode) return null;
      String text(String key, String fallback) {
        final value = detail[key];
        return value is String && value.trim().isNotEmpty ? value : fallback;
      }

      return TripCheckQuestion(
        title: text('title', 'Please double check'),
        message: text('message', "The locations don't line up for this step."),
        backLabel: text('back_label', 'Go back'),
        confirmLabel: text('confirm_label', 'Continue'),
      );
    } catch (_) {
      return null;
    }
  }
}
