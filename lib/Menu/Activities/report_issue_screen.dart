import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/controllers/location_controller.dart';
import 'package:riden_driver_app/models/driver_sos.dart';
import 'package:riden_driver_app/models/trip_issue.dart';
import 'package:riden_driver_app/services/driver_sos.dart';
import 'package:riden_driver_app/services/trip_issue_push.dart';
import 'package:riden_driver_app/services/trip_issue_repository.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/widgets/riden_primary_button.dart';
import 'package:riden_driver_app/widgets/sos/sos_button.dart';

/// "Report an issue" on one trip: a category, an optional note, "this is
/// urgent". Sends `POST /driver-rides/{id}/issues`. While the ride is live the
/// driver's position goes with it. The rider is never told.
///
/// A high-severity or urgent report on a live ride comes back with
/// `show_sos_prompt`: the driver then sees "If you're in danger, use SOS"
/// with the SOS button (nothing is ever escalated to SOS by itself).
class ReportIssueSheet extends StatefulWidget {
  const ReportIssueSheet({
    super.key,
    required this.rideId,
    required this.rideLive,
    this.repository,
    this.position,
    this.onSos,
    this.onReported,
  });

  final String rideId;

  /// The ride is DRIVER_ASSIGNED…STARTED: attach the position.
  final bool rideLive;

  /// Tests swap the calls / the position / the SOS opener.
  final TripIssueRepository? repository;
  final ({double lat, double lng})? Function()? position;
  final VoidCallback? onSos;
  final Future<void> Function(BuildContext context, bool promptSos)? onReported;

  /// Opens the sheet over [context]. Returns the report when one was sent.
  static Future<TripIssue?> show(
    BuildContext context, {
    required String rideId,
    required bool rideLive,
    TripIssueRepository? repository,
    Future<void> Function(BuildContext context, bool promptSos)? onReported,
  }) {
    return showModalBottomSheet<TripIssue>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => TabletSheetWidth(
        child: ReportIssueSheet(
          rideId: rideId,
          rideLive: rideLive,
          repository: repository,
          onReported: onReported,
        ),
      ),
    );
  }

  /// The "Report sent" notice. Tests swap it.
  @visibleForTesting
  static void Function(String title, String message) notice = _snackbar;

  static void _snackbar(String title, String message) =>
      RidenSnackbar.success(title: title, message: message);

  @override
  State<ReportIssueSheet> createState() => _ReportIssueSheetState();
}

class _ReportIssueSheetState extends State<ReportIssueSheet> {
  late final TripIssueRepository _repo =
      widget.repository ?? TripIssueRepository();
  final TextEditingController _note = TextEditingController();

  List<TripIssueCategory>? _categories;
  TripIssueCategory? _selected;
  bool _urgent = false;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo.categories().then((list) {
      if (mounted) setState(() => _categories = list);
    });
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  ({double lat, double lng})? _where() {
    if (!widget.rideLive) return null;
    final custom = widget.position;
    if (custom != null) return custom();
    try {
      if (!Get.isRegistered<LocationController>()) return null;
      final p = Get.find<LocationController>().currentPosition;
      return p == null ? null : (lat: p.latitude, lng: p.longitude);
    } catch (_) {
      return null;
    }
  }

  Future<void> _submit() async {
    final category = _selected;
    if (category == null) {
      setState(() => _error = 'Pick what happened.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final at = _where();
    final result = await _repo.submit(
      widget.rideId,
      category: category.value,
      description: _note.text,
      urgent: _urgent,
      latitude: at?.lat,
      longitude: at?.lng,
    );
    if (!mounted) return;
    switch (result.status) {
      case TripIssueSubmitStatus.sent:
        TripIssuePush.changes.value++;
        final navigator = Navigator.of(context);
        final promptSos =
            result.issue?.showSosPrompt ??
            (widget.rideLive && (category.high || _urgent));
        navigator.pop(result.issue);
        final onReported = widget.onReported;
        if (onReported != null) {
          if (!promptSos) {
            _notify('Report sent', 'Thanks. Riden will look into it.');
          }
          await onReported(navigator.context, promptSos);
        } else if (promptSos) {
          TripIssueSosPrompt.show(navigator.context, onSos: widget.onSos);
        } else {
          _notify('Report sent', 'Thanks. Riden will look into it.');
        }
        return;
      case TripIssueSubmitStatus.unavailable:
        Navigator.of(context).pop();
        _notify('Reports unavailable', 'Please contact support instead.');
        return;
      case TripIssueSubmitStatus.windowClosed:
        _fail('This trip is too old to report here. Please contact support.');
      case TripIssueSubmitStatus.tooMany:
        _fail("You've already sent several reports for this trip.");
      case TripIssueSubmitStatus.rejected:
        _fail(result.message ?? 'Please check your report and try again.');
      case TripIssueSubmitStatus.failed:
        _fail("Couldn't send it. Check your connection and try again.");
    }
  }

  void _fail(String message) => setState(() {
    _sending = false;
    _error = message;
  });

  static void _notify(String title, String message) {
    try {
      ReportIssueSheet.notice(title, message);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? Colors.white : AppColors.textDark;
    final soft = dark ? RidenColors.textSecondary : AppColors.textLight;
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return GestureDetector(
      // Swipe left/right also dismisses — a deliberate full swipe only
      // (distance + velocity gated), so a drag while editing the note
      // field or tapping a category can't accidentally close the sheet.
      onHorizontalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0;
        if (v.abs() > 500) Navigator.maybePop(context);
      },
      child: Padding(
        padding: EdgeInsets.only(bottom: bottom),
        // A Material (not a decorated box) so the list's ink and the urgent
        // tile paint on the sheet.
        child: Material(
          color: context.sheetBackground,
          borderRadius: BorderRadius.vertical(top: Radius.circular(30.r)),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.88,
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // A real drag handle (same one every other sheet in this
                  // app uses): previously this was just a decorative bar
                  // inside the scroll view below, so a downward swipe could
                  // get captured by the scrollable content instead of
                  // dismissing the sheet. Pulled out here so swipe-down is
                  // always reliable regardless of scroll position.
                  RidenDragHandle(
                    key: const Key('trip-issue-drag-handle'),
                    onDismiss: () => Navigator.maybePop(context),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(20.w, 0, 20.w, 16.h),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(height: 4.h),
                          Text('Report an issue', style: AppTypography.h2(ink)),
                          SizedBox(height: 4.h),
                          Text(
                            "Tell Riden what happened. The rider isn't told.",
                            style: AppTypography.bodySmall(soft),
                          ),
                          SizedBox(height: 16.h),
                          if (_categories == null)
                            Padding(
                              padding: EdgeInsets.symmetric(vertical: 24.h),
                              child: const Center(
                                child: CircularProgressIndicator(),
                              ),
                            )
                          else
                            _categoryList(ink, dark),
                          SizedBox(height: 14.h),
                          TextField(
                            key: const Key('trip-issue-note'),
                            controller: _note,
                            maxLength: TripIssueRepository.maxDescription,
                            minLines: 2,
                            maxLines: 4,
                            style: AppTypography.bodyMedium(ink),
                            decoration: InputDecoration(
                              hintText: 'Add details (optional)',
                              hintStyle: AppTypography.bodyMedium(soft),
                              counterStyle: AppTypography.caption(soft),
                              filled: true,
                              fillColor: dark
                                  ? RidenColors.containerGray.withValues(
                                      alpha: 0.4,
                                    )
                                  : const Color(0xFFF3F5F9),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14.r),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                          CheckboxListTile(
                            key: const Key('trip-issue-urgent'),
                            value: _urgent,
                            onChanged: _sending
                                ? null
                                : (v) => setState(() => _urgent = v ?? false),
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            activeColor: RidenColors.primaryBlue,
                            title: Text(
                              'This is urgent',
                              style: AppTypography.label(ink),
                            ),
                            subtitle: Text(
                              'Riden safety sees it first.',
                              style: AppTypography.caption(soft),
                            ),
                          ),
                          if (_error != null) ...[
                            SizedBox(height: 4.h),
                            Text(
                              _error!,
                              key: const Key('trip-issue-error'),
                              style: AppTypography.bodySmall(
                                RidenColors.brandRed,
                              ),
                            ),
                          ],
                          SizedBox(height: 12.h),
                          RidenPrimaryButton(
                            key: const Key('trip-issue-submit'),
                            text: 'Send report',
                            isLoading: _sending,
                            onTap: _submit,
                          ),
                          SizedBox(height: 4.h),
                          Center(
                            child: TextButton(
                              onPressed: () {
                                Navigator.of(context).pop();
                                TripIssuePush.openMyReports?.call();
                              },
                              child: Text(
                                'My reports',
                                style: GoogleFonts.poppins(
                                  color: soft,
                                  fontSize: 13.sp,
                                  fontWeight: FontWeight.w500,
                                  decoration: TextDecoration.underline,
                                  decorationColor: soft,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _categoryList(Color ink, bool dark) {
    final list = _categories!;
    return Material(
      color: dark
          ? RidenColors.containerGray.withValues(alpha: 0.4)
          : const Color(0xFFF3F5F9),
      borderRadius: BorderRadius.circular(16.r),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < list.length; i++) ...[
            InkWell(
              key: Key('trip-issue-cat-${list[i].value}'),
              onTap: _sending
                  ? null
                  : () => setState(() {
                      _selected = list[i];
                      _error = null;
                    }),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 12.h),
                child: Row(
                  children: [
                    _radio(_selected == list[i]),
                    SizedBox(width: 14.w),
                    Expanded(
                      child: Text(
                        list[i].label,
                        style: AppTypography.label(ink).copyWith(
                          fontWeight: _selected == list[i]
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (i < list.length - 1)
              Divider(
                color: ink.withValues(alpha: 0.08),
                height: 1,
                indent: 16,
                endIndent: 16,
              ),
          ],
        ],
      ),
    );
  }

  Widget _radio(bool selected) => Container(
    width: 22,
    height: 22,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(
        color: RidenColors.primaryBlue.withValues(alpha: selected ? 1 : 0.55),
        width: 2,
      ),
      color: selected
          ? RidenColors.accentCyan.withValues(alpha: 0.15)
          : Colors.transparent,
    ),
    child: selected
        ? const Center(
            child: CircleAvatar(
              radius: 5,
              backgroundColor: RidenColors.accentCyan,
            ),
          )
        : null,
  );
}

/// "If you're in danger, use SOS": shown after a high-severity or urgent
/// report on a live ride. The SOS button opens the driver SOS flow (its 3 s
/// countdown); "I'm OK" just closes this.
class TripIssueSosPrompt extends StatelessWidget {
  const TripIssueSosPrompt({super.key, this.onSos});

  /// Defaults to starting the driver SOS countdown.
  final VoidCallback? onSos;

  static Future<void> show(BuildContext context, {VoidCallback? onSos}) {
    return showDialog<void>(
      context: context,
      builder: (_) => TripIssueSosPrompt(onSos: onSos),
    );
  }

  @override
  Widget build(BuildContext context) {
    void sos() {
      Navigator.of(context).pop();
      final cb = onSos;
      if (cb != null) {
        cb();
      } else {
        DriverSos.I.begin(source: SosSource.appButton);
      }
    }

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.symmetric(horizontal: 24.w),
      child: Container(
        padding: EdgeInsets.fromLTRB(22.w, 24.h, 22.w, 14.h),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1642),
          borderRadius: BorderRadius.circular(28.r),
          border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              "If you're in danger, use SOS",
              textAlign: TextAlign.center,
              style: AppTypography.h3(Colors.white),
            ),
            SizedBox(height: 8.h),
            Text(
              'Your report is with Riden. SOS alerts the safety team right '
              'away and can call emergency services.',
              textAlign: TextAlign.center,
              style: AppTypography.bodySmall(RidenColors.textSecondary),
            ),
            SizedBox(height: 18.h),
            SosButton(
              key: const Key('trip-issue-sos'),
              onPressed: sos,
              size: 64,
            ),
            SizedBox(height: 6.h),
            SizedBox(height: 8.h),
            TextButton(
              key: const Key('trip-issue-sos-dismiss'),
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                "I'm OK",
                style: AppTypography.bodyMedium(RidenColors.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
