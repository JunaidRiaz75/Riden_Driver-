import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/earning_controller.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:riden_driver_app/models/earnings_forecast.dart';
import 'package:riden_driver_app/models/earnings_forecast_view_model.dart';
import 'package:riden_driver_app/services/earnings_forecast_repository.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';

const Color _surface = Color(0xFF16213A);

/// Whether earning amounts are hidden. The app has one shared privacy toggle
/// (EarningController.earningsHidden, hidden by default); this card shows
/// earnings, so it obeys it. [override] is for tests; with neither, amounts
/// stay hidden.
Widget _amountsHidden({
  required bool Function()? override,
  required Widget Function(bool hidden) builder,
}) {
  if (override != null) return builder(override());
  if (Get.isRegistered<EarningController>()) {
    final ec = Get.find<EarningController>();
    return Obx(() => builder(ec.earningsHidden.value));
  }
  return builder(true);
}

/// "This week: est. $X–$Y" — a compact card for the home screen, over the
/// map above the bottom bar.
///
/// Quiet by design: while loading, when the backend has the feature off
/// (404), and on ANY error it renders nothing at all — never a spinner, an
/// error banner or a placeholder. With too little history it says so, softly.
/// Tapping opens the detail sheet.
class EarningsForecastCard extends StatefulWidget {
  const EarningsForecastCard({
    super.key,
    this.repository,
    this.amountsHidden,
    this.locale,
  });

  /// Defaults to the app-wide [EarningsForecastRepository.I].
  final EarningsForecastRepository? repository;

  /// Test seam; see [_amountsHidden].
  final bool Function()? amountsHidden;

  /// intl locale override; defaults to the device's.
  final String? locale;

  @override
  State<EarningsForecastCard> createState() => _EarningsForecastCardState();
}

class _EarningsForecastCardState extends State<EarningsForecastCard> {
  EarningsForecast? _forecast;
  String _locale = 'en_US';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final repo = widget.repository ?? EarningsForecastRepository.I;
      final forecast = await repo.fetch();
      if (forecast == null) return; // flag off, or any error: stay hidden
      final locale = await EarningsForecastViewModel.prepareLocale(
        widget.locale ?? ui.PlatformDispatcher.instance.locale.toString(),
      );
      if (!mounted) return;
      setState(() {
        _forecast = forecast;
        _locale = locale;
      });
    } catch (_) {
      // Nothing to show; never surface an error on the home screen.
    }
  }

  @override
  Widget build(BuildContext context) {
    final forecast = _forecast;
    if (forecast == null) return const SizedBox.shrink();

    final vm = EarningsForecastViewModel(
      forecast,
      locale: _locale,
      use24Hour: MediaQuery.alwaysUse24HourFormatOf(context),
    );

    return _amountsHidden(
      override: widget.amountsHidden,
      builder: (hidden) => Material(
        color: _surface.withValues(alpha: 0.97),
        borderRadius: BorderRadius.circular(16.r),
        elevation: 4,
        child: InkWell(
          key: const ValueKey('earnings-forecast-card'),
          borderRadius: BorderRadius.circular(16.r),
          onTap: () => showEarningsForecastSheet(
            context,
            vm: vm,
            amountsHidden: widget.amountsHidden,
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
            child: Row(
              children: [
                Container(
                  padding: EdgeInsets.all(8.r),
                  decoration: BoxDecoration(
                    color: RidenColors.accentCyan.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.trending_up_rounded,
                    color: RidenColors.accentCyan,
                    size: 20.sp,
                  ),
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        vm.cardLabel(hidden: hidden),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.label(
                          vm.hasEstimate
                              ? Colors.white
                              : RidenColors.textSecondary,
                        ).copyWith(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        vm.hasEstimate
                            ? '${vm.confidenceLabel} · tap for details'
                            : 'Tap for details',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.caption(RidenColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  color: RidenColors.textSecondary,
                  size: 22.sp,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The detail sheet: earned so far, the range, confidence and the peak
/// windows. Reusable on its own (tests, other entry points).
Future<void> showEarningsForecastSheet(
  BuildContext context, {
  required EarningsForecastViewModel vm,
  bool Function()? amountsHidden,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => TabletSheetWidth(
      child: EarningsForecastSheet(vm: vm, amountsHidden: amountsHidden),
    ),
  );
}

class EarningsForecastSheet extends StatelessWidget {
  const EarningsForecastSheet({
    super.key,
    required this.vm,
    this.amountsHidden,
  });

  final EarningsForecastViewModel vm;
  final bool Function()? amountsHidden;

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.85;
    final lines = vm.windowLines;
    final canToggle =
        amountsHidden == null && Get.isRegistered<EarningController>();

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Container(
        decoration: BoxDecoration(
          color: _surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 20.h),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40.w,
                    height: 4.h,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(2.r),
                    ),
                  ),
                ),
                SizedBox(height: 14.h),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'This week',
                            style: AppTypography.h3(Colors.white),
                          ),
                          if (vm.weekLabel != null)
                            Text(
                              vm.weekLabel!,
                              style: AppTypography.caption(
                                RidenColors.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (canToggle) const _VisibilityToggle(),
                  ],
                ),
                SizedBox(height: 16.h),
                _amountsHidden(
                  override: amountsHidden,
                  builder: (hidden) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _StatRow(
                        label: 'Earned so far',
                        value: vm.earnedText(hidden: hidden),
                      ),
                      _StatRow(
                        label: 'Estimated week',
                        value:
                            vm.rangeText(hidden: hidden) ??
                            EarningsForecastViewModel.noHistoryText,
                        quiet: !vm.hasEstimate,
                      ),
                    ],
                  ),
                ),
                if (vm.hasEstimate)
                  _StatRow(
                    label: 'Confidence',
                    value: vm.confidenceLabel.replaceAll(' confidence', ''),
                  ),
                Padding(
                  padding: EdgeInsets.only(top: 2.h),
                  child: Text(
                    vm.basedOnText,
                    style: AppTypography.caption(RidenColors.textSecondary),
                  ),
                ),
                SizedBox(height: 18.h),
                Text('Peak windows', style: AppTypography.label(Colors.white)),
                SizedBox(height: 8.h),
                if (lines.isEmpty)
                  Text(
                    'No peak windows to show yet.',
                    style: AppTypography.bodySmall(RidenColors.textSecondary),
                  )
                else
                  for (final line in lines) _WindowRow(line: line),
                SizedBox(height: 14.h),
                Text(
                  EarningsForecastViewModel.disclaimer,
                  style: AppTypography.caption(RidenColors.textHint),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VisibilityToggle extends StatelessWidget {
  const _VisibilityToggle();

  @override
  Widget build(BuildContext context) {
    final ec = Get.find<EarningController>();
    return Obx(
      () => IconButton(
        tooltip: ec.earningsHidden.value ? 'Show amounts' : 'Hide amounts',
        onPressed: ec.toggleEarningsVisibility,
        icon: Icon(
          ec.earningsHidden.value
              ? Icons.visibility_off_outlined
              : Icons.visibility_outlined,
          color: RidenColors.textSecondary,
        ),
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({
    required this.label,
    required this.value,
    this.quiet = false,
  });

  final String label;
  final String value;
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 6.h),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: AppTypography.bodyMedium(RidenColors.textSecondary),
            ),
          ),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: quiet
                  ? AppTypography.bodyMedium(RidenColors.textSecondary)
                  : AppTypography.priceMedium(Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

class _WindowRow extends StatelessWidget {
  const _WindowRow({required this.line});

  final ForecastWindowLine line;

  @override
  Widget build(BuildContext context) {
    final isRule = line.window.source == ForecastWindowSource.rule;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 6.h),
      child: Row(
        children: [
          Icon(
            isRule ? Icons.bolt_rounded : Icons.trending_up_rounded,
            color: isRule ? RidenColors.warningYellow : RidenColors.accentCyan,
            size: 18.sp,
          ),
          SizedBox(width: 10.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.day,
                  style: AppTypography.label(
                    Colors.white,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  line.time,
                  style: AppTypography.caption(RidenColors.textSecondary),
                ),
              ],
            ),
          ),
          SizedBox(width: 8.w),
          Flexible(
            child: Text(
              line.detail,
              textAlign: TextAlign.end,
              style: AppTypography.caption(
                isRule ? RidenColors.warningYellow : RidenColors.accentCyan,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
