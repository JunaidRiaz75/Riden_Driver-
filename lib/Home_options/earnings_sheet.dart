import 'dart:convert';
import 'package:riden_driver_app/utils/tablet_layout.dart';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/earning_controller.dart';
import 'package:riden_driver_app/models/payout.dart';
import 'package:riden_driver_app/screens/earnings/earnings_records_screen.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/authed_http.dart';
import 'package:riden_driver_app/utils/money_format.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/glass_container.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/swipe_down_dismissible.dart';

class EarningsSheet extends StatefulWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  final VoidCallback onActionPressed;
  final String currentActionText;
  final Function(String payoutId, String amount, String period, Color color)
  onPayoutPressed;
  final VoidCallback onSeeAllPressed;
  final VoidCallback? onScheduledPayoutsPressed;
  final VoidCallback? onCompletedRidesPressed;
  final VoidCallback? onCancelledRidesPressed;

  /// A held payout's "Fix Issue" button: the API's `action.type`.
  final void Function(String actionType)? onPayoutAction;

  const EarningsSheet({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.onActionPressed,
    required this.currentActionText,
    required this.onPayoutPressed,
    required this.onSeeAllPressed,
    this.onScheduledPayoutsPressed,
    this.onCompletedRidesPressed,
    this.onCancelledRidesPressed,
    this.onPayoutAction,
  });

  @override
  State<EarningsSheet> createState() => _EarningsSheetState();
}

class _EarningsSheetState extends State<EarningsSheet> {
  static const String _period = 'weekly';
  static const int _offset = 0;
  bool _loading = true;
  List<Map<String, dynamic>> _series = [];
  String? _currency;

  bool _payoutsLoading = true;
  List<Map<String, dynamic>> _payouts = [];

  final ScrollController _scrollController = ScrollController();
  final GlobalKey<SwipeDownDismissibleState> _dismissKey =
      GlobalKey<SwipeDownDismissibleState>();

  void _onHandleDragUpdate(DragUpdateDetails details) {
    _dismissKey.currentState?.handleExternalDragUpdate(details.primaryDelta!);
  }

  void _onHandleDragEnd(DragEndDetails details) {
    _dismissKey.currentState?.handleExternalDragEnd(
      details.primaryVelocity ?? 0,
    );
  }

  @override
  void initState() {
    super.initState();
    _fetch();
    _fetchPayouts();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  // Monotonic fetch id: a slower response for a period the driver has
  // already switched away from must not overwrite the newer one's data.
  int _fetchEpoch = 0;

  Future<void> _fetch() async {
    final epoch = ++_fetchEpoch;
    if (mounted) setState(() => _loading = true);
    try {
      final tz = await driverTimezone();
      final query = {
        'period': _period,
        'offset': '$_offset',
        // Cut weeks/months on the driver's local days, not UTC.
        'tz': ?tz,
      };
      final uri = Uri.parse(
        ApiConstants.driverEarningsEndpoint,
      ).replace(queryParameters: query);
      final res = await authedGet(uri, timeout: const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = json.decode(res.body) as Map<String, dynamic>;
        if (mounted && epoch == _fetchEpoch) {
          setState(() {
            _series = ((data['series'] as List?) ?? [])
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
            _currency = data['currency']?.toString();
            _loading = false;
          });
          // Every period's response carries the same lifetime totals and
          // last ride — keep the stat cards current even while offline
          // (EarningController only polls while the driver is online).
          if (Get.isRegistered<EarningController>()) {
            final ec = Get.find<EarningController>();
            ec.applyEarnings(data);
            final totals = data['period_totals'];
            if (_period == 'weekly' && _offset == 0 && totals is Map) {
              ec.applyWeeklyPeriodTotals(Map<String, dynamic>.from(totals));
            }
          }
        }
        return;
      }
    } catch (_) {}
    if (mounted && epoch == _fetchEpoch) setState(() => _loading = false);
  }

  /// Preview of the most recent payouts shown at the bottom of this sheet
  /// (the full, filterable list lives in PayoutHistorySheet).
  Future<void> _fetchPayouts() async {
    try {
      final res = await authedGet(
        Uri.parse('${ApiConstants.driverPayoutsBaseUrl}?limit=3'),
        timeout: const Duration(seconds: 10),
      );
      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        final items = (data is Map ? data['items'] : data) as List?;
        if (mounted) {
          setState(() {
            _payouts = (items ?? [])
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
            _payoutsLoading = false;
          });
        }
        return;
      }
    } catch (_) {}
    if (mounted) setState(() => _payoutsLoading = false);
  }

  String _money(dynamic value) {
    if (value == null) return '—';
    final amount = (value is num) ? value : num.tryParse(value.toString());
    if (amount == null) return '—';
    return formatMoneyWith(amount, EarningController.currencySymbol(_currency));
  }

  String _todayDateLabel() {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final today = DateTime.now();
    return '${months[today.month - 1]} ${today.day}';
  }

  String _currentWeekLabel() {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final start = today.subtract(Duration(days: today.weekday - 1));
    final end = start.add(const Duration(days: 6));
    return '${months[start.month - 1]} ${start.day} - '
        '${months[end.month - 1]} ${end.day}';
  }

  Widget _buildTodaySummary(BuildContext context, EarningController ec) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final moneyColor = RidenColors.money(isDark);
    final muted = context.textSecondary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _todayDateLabel(),
                    style: AppTypography.bodyMedium(muted),
                  ),
                  SizedBox(height: 3.h),
                  Text('Today', style: AppTypography.h1(context.textPrimary)),
                ],
              ),
            ),
            Container(
              width: 42.r,
              height: 42.r,
              decoration: BoxDecoration(
                color: RidenColors.primaryBlue.withValues(alpha: 0.18),
                shape: BoxShape.circle,
              ),
              child: IconButton(
                tooltip: ec.earningsHidden.value
                    ? 'Show earnings'
                    : 'Hide earnings',
                onPressed: ec.toggleEarningsVisibility,
                padding: EdgeInsets.zero,
                icon: Icon(
                  ec.earningsHidden.value
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 19.sp,
                ),
                color: context.textPrimary,
              ),
            ),
          ],
        ),
        SizedBox(height: 14.h),
        Center(
          child: Text(
            "Today's total earning",
            style: AppTypography.bodyMedium(muted),
          ),
        ),
        SizedBox(height: 4.h),
        Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              ec.maskIfHidden(ec.formattedTodayEarning),
              style: AppTypography.priceLarge(
                moneyColor,
              ).copyWith(fontSize: 50, fontWeight: FontWeight.w700),
            ),
          ),
        ),
        SizedBox(height: 14.h),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _buildRideCountBadge(
              label: 'COMPLETED ${ec.lifetimeCompleteRides.value}',
              color: RidenColors.successGreen,
              onPressed: widget.onCompletedRidesPressed ?? () {},
            ),
            SizedBox(width: 8.w),
            _buildRideCountBadge(
              label: 'CANCELLED ${ec.lifetimeCanceledRides.value}',
              color: const Color(0xFFEF4444),
              onPressed: widget.onCancelledRidesPressed ?? () {},
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildRideCountBadge({
    required String label,
    required Color color,
    required VoidCallback onPressed,
  }) {
    return Material(
      color: color.withValues(alpha: 0.2),
      borderRadius: BorderRadius.circular(24.r),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(24.r),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
          child: Text(label, style: AppTypography.label(color)),
        ),
      ),
    );
  }

  Widget _buildHighlightCard(
    BuildContext context, {
    required String label,
    required String value,
    String? detail,
    bool centerValue = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GlassContainer(
      radius: 22,
      backgroundColor: isDark
          ? Colors.white.withValues(alpha: 0.05)
          : Colors.black.withValues(alpha: 0.04),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 18.h),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.bodyMedium(context.textSecondary),
            ),
            SizedBox(height: 12.h),
            SizedBox(
              width: double.infinity,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: centerValue
                    ? Alignment.center
                    : Alignment.centerLeft,
                child: Text(
                  value,
                  textAlign: centerValue ? TextAlign.center : TextAlign.start,
                  style: AppTypography.priceLarge(
                    RidenColors.money(isDark),
                  ).copyWith(fontSize: 28),
                ),
              ),
            ),
            if (detail != null) ...[
              SizedBox(height: 10.h),
              Text(
                detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: centerValue ? TextAlign.center : TextAlign.start,
                style: AppTypography.caption(context.textSecondary),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCurrentWeekCard(BuildContext context, EarningController ec) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(20.r),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: isDark
              ? [RidenColors.primaryBlue, RidenColors.destinationVioletDeep]
              : [
                  AppColors.lightButtonGradientStart,
                  AppColors.lightButtonGradientEnd,
                ],
        ),
        borderRadius: BorderRadius.circular(20.r),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('This week', style: AppTypography.h3(Colors.white)),
                SizedBox(height: 5.h),
                Text(
                  _currentWeekLabel(),
                  style: AppTypography.bodySmall(Colors.white70),
                ),
                SizedBox(height: 8.h),
                Text(
                  '${ec.weeklyRides.value} rides',
                  style: AppTypography.caption(Colors.white70),
                ),
              ],
            ),
          ),
          SizedBox(width: 12.w),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'Weekly earnings',
                  style: AppTypography.caption(Colors.white70),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    ec.maskIfHidden(ec.formattedWeeklyEarning),
                    style: AppTypography.priceLarge(
                      Colors.white,
                    ).copyWith(fontSize: 30, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The backend doesn't send an accent colour for payout items, so it's
  /// derived from status the same way the design always distinguished them.
  Color _payoutColorFor(String status) {
    final s = status.toLowerCase();
    if (s.contains('paid')) return Colors.green;
    if (s.contains('hold')) return Colors.orange;
    return Colors.blue; // scheduled / default
  }

  String _humanizeStatus(String status) => status
      .split(RegExp('[_-]'))
      .where((w) => w.isNotEmpty)
      .map((w) => w[0].toUpperCase() + w.substring(1))
      .join(' ');

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      children: [
        Positioned(
          top: 30.h,
          left: 0,
          right: 0,
          child: SafeArea(child: RidenTopBar(onBack: widget.onBackPressed)),
        ),
        SwipeDownDismissible(
          key: _dismissKey,
          handleOnly: true,
          onDismiss: widget.onHomePressed,
          child: Align(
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
                  painter: ConicBorderPainter(
                    radius: 30,
                    onlyTop: true,
                    lightMode: !isDark,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onVerticalDragUpdate: _onHandleDragUpdate,
                        onVerticalDragEnd: _onHandleDragEnd,
                        child: const RidenDragHandle(),
                      ),
                      // Scrollable Content
                      Flexible(
                        child: SingleChildScrollView(
                          controller: _scrollController,
                          padding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 20.h),
                          child: Column(
                            children: [
                              Obx(() {
                                final ec = Get.find<EarningController>();
                                return _buildTodaySummary(context, ec);
                              }),
                              SizedBox(height: 22.h),

                              SizedBox(height: 10.h),

                              _buildChart(),
                              _buildBestPeriodSummary(),

                              SizedBox(height: 18.h),

                              Obx(() {
                                final ec = Get.find<EarningController>();
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    IntrinsicHeight(
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Expanded(
                                            child: _buildHighlightCard(
                                              context,
                                              label: 'Last ride',
                                              value: ec.maskIfHidden(
                                                ec.formattedLastRideEarning,
                                              ),
                                              detail:
                                                  'Distance: ${ec.formattedLastRideDistance}',
                                              centerValue: true,
                                            ),
                                          ),
                                          SizedBox(width: 12.w),
                                          Expanded(
                                            child: _buildHighlightCard(
                                              context,
                                              label: 'Trips this week',
                                              value:
                                                  'Trips : ${ec.weeklyRides.value}',
                                              detail:
                                                  'Tips ${ec.maskIfHidden(ec.formatAmount(ec.weeklyTips.value))}',
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    SizedBox(height: 14.h),
                                    _buildCurrentWeekCard(context, ec),
                                  ],
                                );
                              }),

                              SizedBox(height: 18.h),

                              const EarningsRecordsEntry(),

                              Material(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.05)
                                    : Colors.black.withValues(alpha: 0.04),
                                borderRadius: BorderRadius.circular(16.r),
                                child: InkWell(
                                  key: const Key('scheduled-payouts-entry'),
                                  onTap:
                                      widget.onScheduledPayoutsPressed ??
                                      widget.onSeeAllPressed,
                                  borderRadius: BorderRadius.circular(16.r),
                                  child: Padding(
                                    padding: EdgeInsets.all(16.r),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 42.r,
                                          height: 42.r,
                                          decoration: BoxDecoration(
                                            color: RidenColors.primaryBlue
                                                .withValues(alpha: 0.14),
                                            shape: BoxShape.circle,
                                          ),
                                          child: Icon(
                                            Icons.schedule_rounded,
                                            color: RidenColors.primaryBlue,
                                            size: 21.sp,
                                          ),
                                        ),
                                        SizedBox(width: 12.w),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                'Scheduled payouts',
                                                style: AppTypography.bodyMedium(
                                                  context.textPrimary,
                                                ),
                                              ),
                                              SizedBox(height: 2.h),
                                              Text(
                                                'View your upcoming payouts',
                                                style: AppTypography.caption(
                                                  context.textSecondary,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Icon(
                                          Icons.chevron_right_rounded,
                                          color: RidenColors.primaryBlue,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(height: 16.h),

                              // Payout History Header
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    "Payout History",
                                    style: AppTypography.h3(
                                      Theme.of(Get.context!).brightness ==
                                              Brightness.dark
                                          ? Colors.white
                                          : Colors.black,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'View payout history',
                                    onPressed: widget.onSeeAllPressed,
                                    icon: Icon(
                                      Icons.arrow_forward_rounded,
                                      color: RidenColors.primaryBlue,
                                      size: 20.sp,
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(height: 12.h),

                              // Keep the recent payout preview compact; all
                              // scheduled payouts are available from the entry
                              // above.
                              if (_payoutsLoading)
                                const Padding(
                                  padding: EdgeInsets.all(20),
                                  child: Center(
                                    child: CircularProgressIndicator(),
                                  ),
                                )
                              else if (_payouts.isEmpty)
                                Padding(
                                  padding: EdgeInsets.symmetric(vertical: 12.h),
                                  child: Text(
                                    "No payouts yet.",
                                    style: AppTypography.bodyMedium(
                                      Theme.of(Get.context!).brightness ==
                                              Brightness.dark
                                          ? Colors.white70
                                          : Colors.black87,
                                    ),
                                  ),
                                )
                              else
                                for (final p in _payouts.where(
                                  (p) =>
                                      p['status']?.toString().toLowerCase() !=
                                      'scheduled',
                                ))
                                  _buildPayoutItem(
                                    // PayoutListItem's key is payout_id, not id.
                                    (p['payout_id'] ?? p['id'])?.toString() ??
                                        '',
                                    p['status_badge']?.toString() ??
                                        _humanizeStatus(
                                          p['status']?.toString() ?? '',
                                        ),
                                    // Each payout carries its own currency.
                                    payoutMoney(
                                      p['amount'],
                                      p['currency']?.toString(),
                                    ),
                                    p['title']?.toString() ?? '',
                                    p['subtitle']?.toString() ?? '',
                                    _payoutColorFor(
                                      p['status']?.toString() ?? '',
                                    ),
                                    action: PayoutAction.fromJson(p['action']),
                                  ),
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
        ),
      ],
    );
  }

  Map<String, dynamic> _bestSeriesBar() => _series.reduce((best, bar) {
    final bestEarning = (best['earning'] as num?)?.toDouble() ?? 0;
    final barEarning = (bar['earning'] as num?)?.toDouble() ?? 0;
    return barEarning > bestEarning ? bar : best;
  });

  Widget _buildChart() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_series.isEmpty) {
      return GlassContainer(
        radius: 20,
        backgroundColor: Theme.of(Get.context!).brightness == Brightness.dark
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.black.withValues(alpha: 0.04),
        child: Padding(
          padding: EdgeInsets.all(24.r),
          child: Text(
            "No earnings in this period.",
            style: AppTypography.bodyMedium(
              Theme.of(Get.context!).brightness == Brightness.dark
                  ? Colors.white70
                  : Colors.black87,
            ),
          ),
        ),
      );
    }

    final maxEarning = _series
        .map((b) => (b['earning'] as num?)?.toDouble() ?? 0)
        .fold<double>(0, (a, b) => a > b ? a : b);
    final bestBar = _bestSeriesBar();
    final isDark = Theme.of(Get.context!).brightness == Brightness.dark;
    final barMax = maxEarning > 0 ? maxEarning : 1.0;
    final highlightColor = isDark
        ? RidenColors.indicatorGreen
        : RidenColors.successGreen;

    return GlassContainer(
      radius: 20,
      backgroundColor: Theme.of(Get.context!).brightness == Brightness.dark
          ? Colors.white.withValues(alpha: 0.05)
          : Colors.black.withValues(alpha: 0.04),
      child: Padding(
        padding: EdgeInsets.fromLTRB(18.w, 20.h, 18.w, 18.h),
        child: SizedBox(
          height: 158.h,
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (_series.length <= 7 && constraints.maxWidth.isFinite) {
                final barWidth = (constraints.maxWidth / _series.length * 0.52)
                    .clamp(18.w, 32.w);
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final bar in _series)
                      Expanded(
                        child: _buildChartBar(
                          ((bar['earning'] as num?)?.toDouble() ?? 0) / barMax,
                          bar['label']?.toString() ?? '',
                          width: barWidth,
                          barColor: identical(bar, bestBar)
                              ? highlightColor
                              : null,
                        ),
                      ),
                  ],
                );
              }
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final bar in _series) ...[
                      _buildChartBar(
                        ((bar['earning'] as num?)?.toDouble() ?? 0) / barMax,
                        bar['label']?.toString() ?? '',
                        barColor: identical(bar, bestBar)
                            ? highlightColor
                            : null,
                      ),
                      SizedBox(width: 20.w),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildBestPeriodSummary() {
    if (_loading || _series.isEmpty) return const SizedBox.shrink();
    final bestBar = _bestSeriesBar();
    final bestLabel = (bestBar['label']?.toString() ?? '—').split(' ').first;
    final isDay = _period == 'daily' || _period == 'weekly';
    final isDark = Theme.of(Get.context!).brightness == Brightness.dark;
    return Padding(
      padding: EdgeInsets.fromLTRB(6.w, 12.h, 6.w, 0),
      child: Obx(() {
        final ec = Get.find<EarningController>();
        return Align(
          alignment: Alignment.centerLeft,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: isDay ? 'Best day: ' : 'Best period: '),
                TextSpan(
                  text: bestLabel,
                  style: TextStyle(
                    color: RidenColors.money(isDark),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                TextSpan(
                  text: ' · ${ec.maskIfHidden(_money(bestBar['earning']))}',
                ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.bodyMedium(Get.context!.textSecondary),
          ),
        );
      }),
    );
  }

  Widget _buildChartBar(
    double heightFactor,
    String label, {
    double? width,
    Color? barColor,
  }) {
    final clamped = heightFactor.clamp(0.0, 1.0);
    // The backend's series label is already "Mon 28" (day + day-of-month,
    // confirmed live from the actual API response) — split it into two
    // stacked lines instead of one cramped line, so each bar reads as
    // "Mon" over "28" the way a real calendar/chart does.
    final parts = label.split(' ');
    final dayPart = parts.isNotEmpty ? parts.first : label;
    final datePart = parts.length > 1 ? parts.sublist(1).join(' ') : null;
    final isDark = Theme.of(Get.context!).brightness == Brightness.dark;
    final color = barColor ?? RidenColors.primaryBlue;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: width ?? 14.w,
          height: 120.h * clamped,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(4.r),
            boxShadow: [
              BoxShadow(
                color: color.withValues(alpha: 0.3),
                blurRadius: 4.r,
                spreadRadius: 1.r,
              ),
            ],
          ),
        ),
        SizedBox(height: 8.h),
        // Unconstrained, either line could be wider than a narrow bar's own
        // slot and visually bleed into the next bar — which is exactly what
        // made the day sequence look scrambled once bars got narrow enough
        // to fit a full week without scrolling. One line each, ellipsized,
        // so a label never grows past its own bar.
        Text(
          dayPart,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.bodySmall(isDark ? Colors.white : Colors.black),
        ),
        if (datePart != null && _period != 'weekly' && _period != 'daily') ...[
          SizedBox(height: 2.h),
          Text(
            datePart,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.caption(
              isDark ? Colors.white54 : Colors.black54,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPayoutItem(
    String id,
    String status,
    String amount,
    String subtext,
    String period,
    Color statusColor, {
    PayoutAction? action,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: 12.h),
      child: GestureDetector(
        onTap: () => widget.onPayoutPressed(id, amount, period, statusColor),
        child: GlassContainer(
          radius: 16,
          backgroundColor: Theme.of(Get.context!).brightness == Brightness.dark
              ? Colors.white.withValues(alpha: 0.05)
              : Colors.black.withValues(alpha: 0.04),
          child: Padding(
            padding: EdgeInsets.all(16.r),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 10.w,
                        vertical: 4.h,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(6.r),
                        border: Border.all(
                          color: statusColor.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Text(
                        status,
                        style: AppTypography.caption(statusColor),
                      ),
                    ),
                    Text(
                      amount,
                      style: AppTypography.priceLarge(RidenColors.primaryBlue),
                    ),
                  ],
                ),
                SizedBox(height: 8.h),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    // Expanded: a long title ("Verification Required Apr 7")
                    // next to the action label must not overflow the card.
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            subtext,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.label(statusColor),
                          ),
                          Text(
                            period,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.caption(
                              Theme.of(Get.context!).brightness ==
                                      Brightness.dark
                                  ? Colors.white38
                                  : Colors.black54,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Row(
                      children: [
                        if (action != null)
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: widget.onPayoutAction == null
                                ? null
                                : () => widget.onPayoutAction!(action.type),
                            child: Padding(
                              padding: EdgeInsets.only(right: 8.w),
                              child: Text(
                                action.label,
                                style: AppTypography.caption(statusColor),
                              ),
                            ),
                          ),
                        Container(
                          padding: EdgeInsets.all(6.r),
                          decoration: BoxDecoration(
                            color: statusColor,
                            borderRadius: BorderRadius.circular(6.r),
                          ),
                          child: Icon(
                            Icons.chevron_right_rounded,
                            color:
                                Theme.of(Get.context!).brightness ==
                                    Brightness.dark
                                ? Colors.white
                                : Colors.black,
                            size: 18.sp,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
