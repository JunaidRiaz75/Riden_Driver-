import 'package:riden_driver_app/Config/arsb_ui_config.dart';
import 'package:riden_driver_app/models/driver_document_status.dart';

/// Which expiring documents get a banner right now: pure logic, no clock of its
/// own.
///
/// Only documents inside the warning window count (further away: nothing). The
/// most urgent come first (fewest days left; an expired one leads), at most
/// [max] are shown, and a dismissed amber banner stays hidden until
/// [isDismissed] says otherwise. A red (critical) banner can never be hidden:
/// [isDismissed] is not even asked about it.
List<DriverDocumentStatus> planDocumentBanners({
  required Iterable<DriverDocumentStatus> statuses,
  required DateTime now,
  required bool Function(DriverDocumentStatus status) isDismissed,
  int max = ArsbUiConfig.documentBannerMax,
}) {
  final due =
      statuses
          .map((s) => s.withDaysFrom(now))
          .where((s) => s.urgency != DocumentUrgency.none)
          .where((s) => s.isCritical || !isDismissed(s))
          .toList()
        ..sort((a, b) {
          final byDays = a.daysRemaining.compareTo(b.daysRemaining);
          return byDays != 0 ? byDays : a.displayLabel.compareTo(b.displayLabel);
        });
  return due.take(max).toList(growable: false);
}
