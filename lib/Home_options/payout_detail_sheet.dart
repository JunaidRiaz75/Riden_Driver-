import 'dart:convert';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:get/get.dart';
import 'package:flutter/material.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/models/payout.dart';
import 'package:riden_driver_app/utils/authed_http.dart';
import 'package:riden_driver_app/utils/money_format.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/glass_container.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/theme/app_typography.dart';

class PayoutDetailSheet extends StatefulWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  final VoidCallback onActionPressed;
  final String currentActionText;
  final String payoutId;
  // Fallback values shown until the live fetch completes (already known from
  // whichever list item was tapped, so there's no blank flash while loading).
  final String amount;
  final String period;
  final Color statusColor;

  /// A held payout's "Fix Issue" button: the API's `action.type`
  /// (open_bank_details / open_verification / open_support).
  final void Function(String actionType)? onPayoutAction;

  const PayoutDetailSheet({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.onActionPressed,
    required this.currentActionText,
    required this.payoutId,
    required this.amount,
    required this.period,
    required this.statusColor,
    this.onPayoutAction,
  });

  @override
  State<PayoutDetailSheet> createState() => _PayoutDetailSheetState();
}

class _PayoutDetailSheetState extends State<PayoutDetailSheet> {
  bool _loading = true;
  Map<String, dynamic>? _detail;
  List<dynamic> _rides = const [];
  int _ridesTotal = 0;

  /// The payout on screen: starts as the tapped one, then follows the < >
  /// arrows (previous_payout_id / next_payout_id).
  late String _payoutId = widget.payoutId;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    final id = _payoutId;
    if (id.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final res = await authedGet(
        Uri.parse(ApiConstants.driverPayoutDetailEndpoint(id)),
        timeout: const Duration(seconds: 10),
      );
      if (id != _payoutId) return; // the driver has already moved on
      if (res.statusCode == 200) {
        if (mounted) {
          setState(() {
            _detail = json.decode(res.body) as Map<String, dynamic>;
            _loading = false;
          });
        }
        _fetchRides();
        return;
      }
    } catch (_) {}
    if (mounted && id == _payoutId) setState(() => _loading = false);
  }

  /// Steps to the neighbouring payout; null [id] means there is none.
  void _goTo(String? id) {
    if (id == null || id.isEmpty || _loading) return;
    setState(() {
      _payoutId = id;
      _detail = null;
      _rides = const [];
      _ridesTotal = 0;
      _loading = true;
    });
    _fetch();
  }

  bool get _onTappedPayout => _payoutId == widget.payoutId;

  String? get _currency => _detail?['currency']?.toString();

  String _money(dynamic value) => payoutMoney(value, _currency);

  String get _amount => _detail?['amount'] != null
      ? _money(_detail!['amount'])
      : (_onTappedPayout ? widget.amount : '—');
  String get _period => _detail?['period_label']?.toString() ??
      (_onTappedPayout ? widget.period : '');

  /// The server's colour for this payout's status, else the tapped card's.
  Color get _statusColor {
    final argb = payoutAccentArgb(_detail?['accent']?.toString());
    return argb != null ? Color(argb) : widget.statusColor;
  }

  String? get _previousId => _detail?['previous_payout_id']?.toString();
  String? get _nextId => _detail?['next_payout_id']?.toString();
  PayoutChartData? get _chart => PayoutChartData.fromJson(_detail?['chart']);
  PayoutAction? get _action => PayoutAction.fromJson(_detail?['action']);
  String get _holdTitle => _detail?['hold_title']?.toString() ?? '';
  String get _bankNote =>
      _detail?['note']?.toString() ?? _detail?['bank_note']?.toString() ?? '';

  /// The rides behind this payout, each with the driver's own earnings
  /// (earning, tip, total) — server-computed, displayed verbatim. Never the
  /// rider's fare, a commission or a percentage (owner decision 2026-10-26).
  ///
  /// The endpoint pages (page/limit, default 20, max 100, with `total`);
  /// every page is fetched so a big weekly payout is never cut short. If a
  /// later page fails, the rides so far stay and the list says how many of
  /// the total it shows.
  Future<void> _fetchRides() async {
    final id = _payoutId;
    final rides = <dynamic>[];
    int? total;
    for (var page = 1; page <= _maxRidePages; page++) {
      List? items;
      try {
        final res = await authedGet(
          Uri.parse('${ApiConstants.driverPayoutDetailEndpoint(id)}/rides')
              .replace(queryParameters: {
            'page': '$page',
            'limit': '$_ridesPageSize',
          }),
          timeout: const Duration(seconds: 10),
        );
        if (res.statusCode != 200) break;
        final body = json.decode(res.body) as Map<String, dynamic>;
        items = body['items'] as List?;
        final t = body['total'];
        if (t is num) total = t.toInt();
      } catch (_) {
        break;
      }
      if (!mounted || id != _payoutId) return;
      if (items == null || items.isEmpty) break;
      rides.addAll(items);
      setState(() {
        _rides = List.unmodifiable(rides);
        _ridesTotal = total ?? rides.length;
      });
      if (total == null || rides.length >= total || items.length < _ridesPageSize) break;
    }
  }

  static const _ridesPageSize = 100;
  static const _maxRidePages = 50;

  Widget _buildRidesSection() {
    if (_rides.isEmpty) return const SizedBox.shrink();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final sub = dark ? Colors.white54 : Colors.black54;
    final main = dark ? Colors.white : Colors.black87;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(bottom: 8.h),
          child: Text(
              _ridesTotal > _rides.length
                  ? 'Rides in this payout (showing ${_rides.length} of $_ridesTotal)'
                  : 'Rides in this payout',
              style: TextStyle(
                  fontSize: 13.sp, fontWeight: FontWeight.w600, color: sub)),
        ),
        ..._rides.map((r) {
          final m = r as Map<String, dynamic>;
          final cur = m['currency']?.toString();
          // The driver's own money only (Amendment 3): net earning, tip
          // and total earned. The rider's fare and the share percentage
          // are never shown, even if an older server still sends them.
          final earned = (m['driver_earning'] as num?)?.toDouble() ?? 0;
          final tip = (m['tip'] as num?)?.toDouble() ?? 0;
          final total =
              (m['total_earned'] as num?)?.toDouble() ?? earned + tip;
          final when = payoutRideDay(m['completed_at']);
          final route = [m['pickup_address'], m['dropoff_address']]
              .whereType<String>()
              .map((a) => a.split(',').first)
              .join(' → ');
          return Container(
            margin: EdgeInsets.only(bottom: 8.h),
            padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 10.h),
            decoration: BoxDecoration(
              color: dark
                  ? Colors.white.withValues(alpha: 0.05)
                  : Colors.white.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(12.r),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(route.isEmpty ? 'Ride' : route,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5.sp, color: main)),
                      SizedBox(height: 2.h),
                      Text(
                          '${when.isEmpty ? '' : '$when · '}'
                          'earned ${formatMoney(earned, cur)}'
                          '${tip > 0 ? ' · tip ${formatMoney(tip, cur)}' : ''}',
                          style: TextStyle(fontSize: 10.5.sp, color: sub)),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(formatMoney(total, cur),
                        style: TextStyle(
                            fontSize: 13.sp,
                            fontWeight: FontWeight.w700,
                            color: main)),
                    Text('total earned',
                        style: TextStyle(fontSize: 10.sp, color: sub)),
                  ],
                ),
              ],
            ),
          );
        }),
      ],
    );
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
                    // Drag Handle (also swipe-down-to-dismiss)
                    RidenDragHandle(onDismiss: widget.onHomePressed),

                    // Scrollable Content
                    Flexible(
                      child: _loading
                          ? const Padding(
                              padding: EdgeInsets.all(40),
                              child: Center(child: CircularProgressIndicator()),
                            )
                          : SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 20.h),
                        child: Column(
                          children: [
                            Center(
                              child: Text(
                                _amount,
                                style: AppTypography.priceLarge(_statusColor),
                              ),
                            ),
                            // GST/HST on their earnings (GST/HST number on file).
                            if (payoutGstNote(_detail) != null)
                              Padding(
                                padding: EdgeInsets.only(top: 6.h),
                                child: Text(
                                  payoutGstNote(_detail)!,
                                  key: const ValueKey('payout-gst-note'),
                                  textAlign: TextAlign.center,
                                  style: AppTypography.caption(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white54 : Colors.black54),
                                ),
                              ),
                            SizedBox(height: 30.h),

                            // Date Navigation
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                // Older payout on the left, newer on the right.
                                _buildNavIcon(Icons.chevron_left_rounded, _previousId),
                                Text(
                                  _period,
                                  style: AppTypography.bodyLarge(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black),
                                ),
                                _buildNavIcon(Icons.chevron_right_rounded, _nextId),
                              ],
                            ),
                            SizedBox(height: 24.h),

                            // Held payout: why, and the way to fix it.
                            if (_holdTitle.isNotEmpty || _action != null) ...[
                              _buildHoldBanner(),
                              SizedBox(height: 24.h),
                            ],

                            // Daily bar chart from the response's `chart`;
                            // hidden when there is none.
                            if (_chart != null) ...[
                              _buildChart(_chart!),
                              SizedBox(height: 24.h),
                            ],

                            // Payment Info Banner
                            if (_bankNote.isNotEmpty)
                              GlassContainer(
                                radius: 12,
                                backgroundColor: Theme.of(Get.context!).brightness == Brightness.dark
                                    ? Colors.white.withValues(alpha: 0.05)
                                    : Colors.black.withValues(alpha: 0.04),
                                borderColor: _statusColor.withValues(alpha: 0.5),
                                child: Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 16.h),
                                  child: Text(
                                    _bankNote,
                                    textAlign: TextAlign.center,
                                    style: AppTypography.bodyMedium(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black).copyWith(height: 1.5),
                                  ),
                                ),
                              ),

                            SizedBox(height: 30.h),

                            // Stats Grid
                            Row(
                              children: [
                                Expanded(child: _buildStatCard(Icons.work_outline, _amount, "Total Earning", _statusColor)),
                                SizedBox(width: 12.w),
                                // PayoutDetail nests the counts under `stats`.
                                Expanded(child: _buildStatCard(Icons.directions_car_outlined, (_detail?['stats']?['total_rides'] ?? _detail?['total_rides'])?.toString() ?? '—', "Total Rides", Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white54 : Colors.black45)),
                              ],
                            ),
                            SizedBox(height: 12.h),
                            Row(
                              children: [
                                Expanded(child: _buildStatCard(Icons.directions_car_outlined, (_detail?['stats']?['complete_rides'] ?? _detail?['complete_rides'])?.toString() ?? '—', "Complete Rides", Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white54 : Colors.black45)),
                                SizedBox(width: 12.w),
                                Expanded(child: _buildStatCard(Icons.directions_car_outlined, (_detail?['stats']?['cancelled_rides'] ?? _detail?['canceled_rides'])?.toString() ?? '—', "Cancelled Rides", Colors.redAccent)),
                              ],
                            ),
                            SizedBox(height: 18.h),
                            _buildRidesSection(),
                          ],
                        ),
                      ),
                    ),

                    // Fixed Bottom Section
                    /* PersistentBottomSection(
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

  Widget _buildNavIcon(IconData icon, String? targetId) {
    final enabled = targetId != null && targetId.isNotEmpty;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? () => _goTo(targetId) : null,
      child: Opacity(
        opacity: enabled ? 1 : 0.35,
        child: Container(
          padding: EdgeInsets.all(4.r),
          decoration: BoxDecoration(color: RidenColors.primaryBlue.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(4.r)),
          child: Icon(icon, color: RidenColors.primaryBlue, size: 20.sp),
        ),
      ),
    );
  }

  Widget _buildHoldBanner() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final reason = _holdTitle.isNotEmpty ? _holdTitle : 'On Hold';
    final action = _action;
    return GlassContainer(
      radius: 12,
      backgroundColor: dark ? Colors.white.withValues(alpha: 0.05) : Colors.black.withValues(alpha: 0.04),
      borderColor: _statusColor.withValues(alpha: 0.5),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
        child: Row(
          children: [
            Icon(Icons.error_outline_rounded, color: _statusColor, size: 22.sp),
            SizedBox(width: 12.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(reason, style: AppTypography.bodyLarge(_statusColor)),
                  Text(
                    'This payout is on hold until it is sorted out.',
                    style: AppTypography.caption(dark ? Colors.white54 : Colors.black54),
                  ),
                ],
              ),
            ),
            if (action != null && widget.onPayoutAction != null)
              GestureDetector(
                key: const Key('payout_fix_issue'),
                onTap: () => widget.onPayoutAction!(action.type),
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
                  decoration: BoxDecoration(color: _statusColor, borderRadius: BorderRadius.circular(8.r)),
                  child: Text(action.label, style: AppTypography.label(Colors.white)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildChart(PayoutChartData chart) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final symbol = currencySymbol(chart.currency ?? _currency);
    return GlassContainer(
      radius: 20,
      backgroundColor: dark
          ? Colors.white.withValues(alpha: 0.05)
          : Colors.black.withValues(alpha: 0.04),
      child: Padding(
        padding: EdgeInsets.all(20.r),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  children: chart.axisTicks.map((e) => Padding(
                    padding: EdgeInsets.symmetric(vertical: 8.h),
                    child: Text('$symbol${e.round()}', style: AppTypography.caption(dark ? Colors.white38 : Colors.black54)),
                  )).toList(),
                ),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(left: 20.w,top: 50.h),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (final b in chart.bars)
                          _buildChartBar(chart.heightFactor(b), b.label),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChartBar(double heightFactor, String label) {
    return Column(
      children: [
        Container(
          width: 14,
          height: 120 * heightFactor,
          decoration: BoxDecoration(
            color: RidenColors.primaryBlue,
            borderRadius: BorderRadius.circular(4.r),
            boxShadow: [BoxShadow(color: RidenColors.primaryBlue.withValues(alpha: 0.3), blurRadius: 4.r, spreadRadius: 1.r)],
          ),
        ),
        SizedBox(height: 12.h),
        Text(
          label,
          style: AppTypography.label(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black),
        ),
      ],
    );
  }

  Widget _buildStatCard(IconData icon, String value, String label, Color iconColor) {
    return GlassContainer(
      radius: 16,
      backgroundColor: Theme.of(Get.context!).brightness == Brightness.dark
          ? Colors.white.withValues(alpha: 0.05)
          : Colors.black.withValues(alpha: 0.04),
      child: Padding(
        padding: EdgeInsets.all(16.r),
        child: Row(
          children: [
            Container(
              padding: EdgeInsets.all(8.r),
              decoration: BoxDecoration(
                color: Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white10 : Colors.black.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(8.r),
              ),
              child: Icon(icon, color: iconColor, size: 18.sp),
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(value, style: AppTypography.priceMedium(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black)),
                  Text(label, style: AppTypography.caption(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white38 : Colors.black54)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}



