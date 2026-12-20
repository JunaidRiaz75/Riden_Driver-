import 'package:get/get.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:flutter/material.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/services/waybill_repository.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/glass_container.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';

/// The trip a waybill (or its insurance details) is for. Way Bill is
/// reached from the general Home Options menu, not a specific ride, so
/// unless [explicit] names one it is the active ride, otherwise the latest
/// entry in ride history (fetched once if the history hasn't loaded yet).
/// Always the ride's Mongo id: the int `id` is 0 for those, and
/// `/driver-rides/0/waybill` never loaded.
Future<String?> resolveWaybillRideId(String? explicit) async {
  final booking = Get.find<BookingController>();
  if ((explicit ?? '').isEmpty &&
      booking.currentBooking == null &&
      booking.bookingHistory.isEmpty) {
    await booking.fetchBookingHistory();
  }
  return WaybillRepository.resolveRideId(
    explicit: explicit,
    current: booking.currentBooking,
    history: booking.bookingHistory,
  );
}

class WayBillSheet extends StatefulWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  final VoidCallback onActionPressed;
  final String currentActionText;
  final VoidCallback onInsurancePressed;
  final VoidCallback onRecordCheckPressed;

  /// The trip to show (its Mongo id). Null: the ride in progress, else the
  /// most recent one.
  final String? rideId;

  const WayBillSheet({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.onActionPressed,
    required this.currentActionText,
    required this.onInsurancePressed,
    required this.onRecordCheckPressed,
    this.rideId,
  });

  @override
  State<WayBillSheet> createState() => _WayBillSheetState();
}

class _WayBillSheetState extends State<WayBillSheet> {
  bool _loading = true;
  Map<String, dynamic>? _ride;
  Map<String, dynamic>? _driver;
  Map<String, dynamic>? _insurance;
  // The driver copy's `earnings` block: net, estimate, tip, total earned.
  WaybillEarnings? _earnings;
  List<RideStopModel> _stops = const [];
  // Server refuses waybills while the driver is offline (403
  // WAYBILL_OFFLINE) — an on-duty document, unlike the record check
  // certificate which is always available.
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    final result =
        await WaybillRepository().fetch(await resolveWaybillRideId(widget.rideId));
    if (!mounted) return;
    setState(() {
      _ride = result.section('ride');
      _driver = result.section('driver');
      _insurance = result.section('insurance');
      _earnings = WaybillEarnings.fromSection(result.section('earnings'));
      _stops = result.stops;
      _offline = result.offline;
      _loading = false;
    });
  }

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
                    // Drag Handle
                    RidenDragHandle(onDismiss: widget.onHomePressed),

                    // Scrollable Content
                    Flexible(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 20.h),
                        child: Column(
                          children: [
                            Center(
                              child: Text(
                                "Way Bill",
                                style: AppTypography.h1(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black),
                              ),
                            ),
                            SizedBox(height: 30.h),

                            if (_loading)
                              const Padding(
                                padding: EdgeInsets.all(40),
                                child: Center(child: CircularProgressIndicator()),
                              )
                            else if (_offline)
                              Padding(
                                padding: EdgeInsets.all(20.r),
                                child: Text(
                                  "Way bills are available while you're online.\nGo online to view them.",
                                  textAlign: TextAlign.center,
                                  style: AppTypography.bodyMedium(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white70 : Colors.black87).copyWith(height: 1.5),
                                ),
                              )
                            else if (_ride == null)
                              Padding(
                                padding: EdgeInsets.all(20.r),
                                child: Text(
                                  "No ride to show a way bill for yet.",
                                  style: AppTypography.bodyMedium(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white70 : Colors.black87),
                                ),
                              )
                            else ...[
                              // Ride Section
                              _buildSectionTitle("Ride"),
                              _buildInfoCard([
                                _buildInfoRow("Ride Number", _ride?['ride_number']?.toString() ?? '—'),
                                _buildDivider(),
                                _buildInfoRow("Time", _ride?['time']?.toString() ?? '—'),
                                _buildDivider(),
                                _buildInfoRow("Passenger Name", _ride?['passenger_name']?.toString() ?? '—'),
                                _buildDivider(),
                                _buildInfoRow("Via", _ride?['via']?.toString() ?? '—'),
                                _buildDivider(),
                                _buildInfoRow("From", _ride?['from_address']?.toString() ?? '—'),
                                _buildDivider(),
                                for (var i = 0; i < _stops.length; i++) ...[
                                  _buildInfoRow(
                                    "Stop ${i + 1}",
                                    '${_stops[i].address.isEmpty ? '—' : _stops[i].address} · ${_stops[i].statusLabel}',
                                  ),
                                  _buildDivider(),
                                ],
                                _buildInfoRow("To", _ride?['to_address']?.toString() ?? '—'),
                              ]),

                              SizedBox(height: 24.h),

                              // Driver Section
                              _buildSectionTitle("Driver"),
                              _buildInfoCard([
                                _buildInfoRow("Name", _driver?['name']?.toString() ?? '—'),
                                _buildDivider(),
                                _buildInfoRow(
                                    "License Plate",
                                    _driver?['license_plate']?.toString() ??
                                        _driver?['plate_number']?.toString() ??
                                        '—'),
                                _buildDivider(),
                                _buildInfoRow(
                                    "Passenger Capacity",
                                    _driver?['passenger_capacity']?.toString() ??
                                        _driver?['capacity']?.toString() ??
                                        '—'),
                              ]),

                              SizedBox(height: 24.h),

                              // Earnings Section: the driver's own money
                              // (driver copy), never the passenger's fare.
                              if (_earnings != null) ...[
                                _buildSectionTitle("Your earnings"),
                                _buildInfoCard([
                                  for (final (i, row) in _earnings!.rows.indexed) ...[
                                    if (i > 0) _buildDivider(),
                                    _buildInfoRow(row.$1, row.$2),
                                  ],
                                ]),
                                SizedBox(height: 24.h),
                              ],

                              // Insurance Section
                              // Real policy from the waybill payload
                              // (insurance resolver: vehicle → driver → market
                              // policy). This card used to hardcode ICBC, a
                              // fake NAIC number and made-up issuance/expiry
                              // dates on a legal document.
                              _buildSectionTitle("Insurance",
                                  subtitle: (_insurance?['provider'] ?? '').toString().isEmpty
                                      ? 'No policy on file'
                                      : _insurance!['provider'].toString()),
                              _buildInfoCard([
                                _buildInfoRow("Insurer", (_insurance?['provider'] ?? '—').toString()),
                                _buildDivider(),
                                _buildInfoRow("Policy #", (_insurance?['policy_number'] ?? '—').toString()),
                                _buildDivider(),
                                _buildInfoRow("Valid until", (_insurance?['valid_until'] ?? '—').toString().split('T').first),
                                _buildDivider(),
                                _buildInfoRow("Operator", "Riden"),
                                SizedBox(height: 12.h),
                                GestureDetector(
                                  onTap: widget.onInsurancePressed,
                                  child: _buildLinkText("Insurance Details"),
                                ),
                              ]),
                            ],

                            SizedBox(height: 24.h),

                            // Documents Section
                            _buildSectionTitle("Documents"),
                            _buildInfoCard([
                              GestureDetector(
                                onTap: widget.onRecordCheckPressed,
                                child: _buildLinkText("Record Check Certificate"),
                              ),
                            ]),
                          ],
                        ),
                      ),
                    ),

                    // Fixed Bottom Section
                   /*  PersistentBottomSection(
                      onHomePressed: onHomePressed,
                      onMenuPressed: onMenuPressed,
                      onActionPressed: onActionPressed,
                      actionText: currentActionText,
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

  Widget _buildSectionTitle(String title, {String? subtitle}) {
    return Padding(
      padding: EdgeInsets.only(left: 8.w, bottom: 12.h),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: AppTypography.h3(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black),
          ),
          if (subtitle != null)
            Flexible(
              child: Text(
                subtitle,
                textAlign: TextAlign.right,
                style: AppTypography.caption(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white70 : Colors.black87),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildInfoCard(List<Widget> children) {
    return GlassContainer(
      radius: 20,
      backgroundColor: Colors.white.withValues(alpha: 0.05),
      child: Padding(
        padding: EdgeInsets.all(20.r),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 8.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: AppTypography.bodyLarge(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black),
            ),
          ),
          SizedBox(width: 8.w),
          Expanded(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: AppTypography.bodyMedium(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white70 : Colors.black87),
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

  Widget _buildLinkText(String text) {
    return Text(
      text,
      style: AppTypography.button(RidenColors.primaryBlue),
    );
  }
}



