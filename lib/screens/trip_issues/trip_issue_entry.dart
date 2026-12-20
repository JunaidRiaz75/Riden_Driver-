import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/Menu/Activities/report_issue_screen.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/trip_issue.dart';
import 'package:riden_driver_app/services/trip_issue_repository.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';

/// The quiet "Report an issue" link on the pickup / arrived / in-trip sheets
/// and on a finished trip's summary. It hides itself unless the server has
/// trip reports (`trip_issues_enabled`) and the ride is still reportable
/// (live, or ended less than 24 h ago).
class TripIssueEntry extends StatefulWidget {
  const TripIssueEntry({
    super.key,
    required this.booking,
    this.repository,
    this.onReported,
  });

  final BookingModel booking;
  final TripIssueRepository? repository;
  final Future<void> Function()? onReported;

  @override
  State<TripIssueEntry> createState() => _TripIssueEntryState();
}

class _TripIssueEntryState extends State<TripIssueEntry> {
  bool _enabled = TripIssueFlag.I.cached;

  @override
  void initState() {
    super.initState();
    TripIssueFlag.I.changes.addListener(_refresh);
    _refresh();
  }

  @override
  void dispose() {
    TripIssueFlag.I.changes.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _refresh() async {
    final on = await TripIssueFlag.I.enabled();
    if (mounted && on != _enabled) setState(() => _enabled = on);
  }

  @override
  Widget build(BuildContext context) {
    final rideId = widget.booking.stringId ?? '';
    if (!_enabled ||
        rideId.isEmpty ||
        !TripIssueWindow.isOpen(widget.booking)) {
      return const SizedBox.shrink();
    }
    final soft = Theme.of(context).brightness == Brightness.dark
        ? RidenColors.textSecondary
        : AppColors.textLight;
    final onReported = widget.onReported;
    return Center(
      child: TextButton.icon(
        key: const Key('trip-issue-entry'),
        onPressed: () => ReportIssueSheet.show(
          context,
          rideId: rideId,
          rideLive: TripIssueWindow.isLive(widget.booking),
          repository: widget.repository,
          onReported: onReported == null
              ? null
              : (context, promptSos) async {
                  if (promptSos) {
                    await TripIssueSosPrompt.show(context);
                  }
                  await onReported();
                },
        ),
        icon: Icon(Icons.outlined_flag_rounded, size: 18, color: soft),
        label: Text(
          'Report an issue',
          style: GoogleFonts.poppins(
            color: soft,
            fontSize: 13.sp,
            fontWeight: FontWeight.w500,
            decoration: TextDecoration.underline,
            decorationColor: soft,
          ),
        ),
      ),
    );
  }
}

/// Shows [child] only while the server has trip reports
/// (`trip_issues_enabled`); nothing otherwise.
class TripIssueFlagGate extends StatefulWidget {
  const TripIssueFlagGate({super.key, required this.child});

  final Widget child;

  @override
  State<TripIssueFlagGate> createState() => _TripIssueFlagGateState();
}

class _TripIssueFlagGateState extends State<TripIssueFlagGate> {
  bool _enabled = TripIssueFlag.I.cached;

  @override
  void initState() {
    super.initState();
    TripIssueFlag.I.changes.addListener(_refresh);
    _refresh();
  }

  @override
  void dispose() {
    TripIssueFlag.I.changes.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _refresh() async {
    final on = await TripIssueFlag.I.enabled();
    if (mounted && on != _enabled) setState(() => _enabled = on);
  }

  @override
  Widget build(BuildContext context) =>
      _enabled ? widget.child : const SizedBox.shrink();
}
