import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:riden_driver_app/Home_options/way_bill_sheet.dart';
import 'package:riden_driver_app/services/waybill_repository.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/glass_container.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';

/// The insurance policy on file for the driver's trip, as the waybill
/// carries it (the backend resolves vehicle → driver → market policy).
///
/// There is no driver-facing endpoint for the certificate document itself
/// (ops issue one with POST /admin/certificates/insurance/{policy_id}), so
/// this shows the policy details only. It used to render a missing image
/// whose fallback was a mock "ICBC Driver Factor Report" for a made-up
/// driver — a fake legal document a driver could have shown an inspector.
class InsuranceCertificateSheet extends StatefulWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  final VoidCallback onActionPressed;
  final String currentActionText;

  const InsuranceCertificateSheet({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.onActionPressed,
    required this.currentActionText,
    this.rideId,
  });

  /// The trip whose waybill the policy is read from. Null: the ride in
  /// progress, else the most recent one.
  final String? rideId;

  @override
  State<InsuranceCertificateSheet> createState() =>
      _InsuranceCertificateSheetState();
}

class _InsuranceCertificateSheetState extends State<InsuranceCertificateSheet> {
  bool _loading = true;
  WaybillInsurance? _insurance;
  WaybillResult _result = const WaybillResult();

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    // The driver's own record first (GET /drivers/insurance-certificate —
    // works offline and with no trip); the waybill's insurance section is the
    // fallback for servers without that route or with nothing on file there.
    final own = await fetchDriverInsurance();
    if (own != null) {
      if (!mounted) return;
      setState(() {
        _result = WaybillResult(data: {'insurance': own});
        _insurance = WaybillInsurance.fromSection(own);
        _loading = false;
      });
      return;
    }
    final result =
        await WaybillRepository().fetch(await resolveWaybillRideId(widget.rideId));
    if (!mounted) return;
    setState(() {
      _result = result;
      _insurance = WaybillInsurance.fromSection(result.section('insurance'));
      _loading = false;
    });
  }

  String get _emptyMessage => insuranceEmptyMessage(_result);

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Map Top Bar
        Positioned(
          top: 30.h,
          left: 0,
          right: 0,
          child: SafeArea(
            child: RidenTopBar(
              onBack: widget.onBackPressed,
            ),
          ),
        ),

        // Bottom Sheet
        Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.8,
              // Tablets: the same phone-width column as the rest of the app.
              maxWidth: TabletLayout.sheetMaxWidth(context),
            ),
            child: MediaQuery.removePadding(context: context, removeLeft: true, removeRight: true, child: Container(
              decoration: BoxDecoration(
                color: context.sheetBackground,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(30.r),
                  topRight: Radius.circular(30.r),
                ),
              ),
              child: CustomPaint(
                painter: ConicBorderPainter(radius: 30, onlyTop: true, lightMode: Theme.of(context).brightness != Brightness.dark),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Drag Handle (Visual only)
                    RidenDragHandle(onDismiss: widget.onHomePressed),

                    // Scrollable Content
                    Flexible(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 20.h),
                        child: Column(
                          children: [
                            Center(
                              child: Text(
                                "Insurance",
                                style: AppTypography.h1(
                                  Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black,
                                ),
                              ),
                            ),
                            SizedBox(height: 30.h),

                            if (_loading)
                              const Padding(
                                padding: EdgeInsets.all(40),
                                child: Center(child: CircularProgressIndicator()),
                              )
                            else if (_insurance == null)
                              Padding(
                                padding: EdgeInsets.all(20.r),
                                child: Text(
                                  _emptyMessage,
                                  textAlign: TextAlign.center,
                                  style: AppTypography.bodyMedium(
                                    Theme.of(context).brightness == Brightness.dark ? Colors.white70 : Colors.black87,
                                  ).copyWith(height: 1.5),
                                ),
                              )
                            else
                              GlassContainer(
                                radius: 20,
                                backgroundColor: RidenColors.containerGray.withValues(alpha: 0.4),
                                child: Padding(
                                  padding: EdgeInsets.all(20.r),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      _buildInfoRow(context, "Insurer", _insurance!.provider ?? '—'),
                                      _buildDivider(),
                                      _buildInfoRow(context, "Policy #", _insurance!.policyNumber ?? '—'),
                                      _buildDivider(),
                                      _buildInfoRow(context, "Valid until", _insurance!.validUntilLabel ?? '—'),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),

                    // Fixed Bottom Section
                    /* PersistentBottomSection(
                      onHomePressed: widget.onHomePressed,
                      onMenuPressed: widget.onMenuPressed,
                      onActionPressed: widget.onActionPressed,
                      actionText: widget.currentActionText,
                      isHomeActive: true,
                    ), */
                  ],
                ),
              ),
            )),
          ),
        ),
      ],
    );
  }

  Widget _buildInfoRow(BuildContext context, String label, String value) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 8.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: AppTypography.bodyLarge(isDark ? Colors.white : Colors.black),
            ),
          ),
          SizedBox(width: 8.w),
          Expanded(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: AppTypography.bodyMedium(isDark ? Colors.white70 : Colors.black87),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDivider() {
    return Divider(
      height: 1,
      thickness: 1,
      color: Colors.white.withValues(alpha: 0.08),
    );
  }
}

/// What the Insurance screen says when there is no policy to show.
String insuranceEmptyMessage(WaybillResult result) {
  if (result.offline) {
    return "Your insurance details are available while you're online.\nGo online to view them.";
  }
  if (result.noRide) {
    return "Your insurance details will appear here once you've taken your first trip.";
  }
  if (result.data == null) {
    return "Couldn't load your insurance details. Check your connection and try again.";
  }
  return "Your insurance details will appear here once Riden has a policy on file for your vehicle.";
}
