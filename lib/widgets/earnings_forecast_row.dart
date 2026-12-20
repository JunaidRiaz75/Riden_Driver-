import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/earning_controller.dart';
import 'package:riden_driver_app/controllers/earnings_forecast_row_controller.dart';
import 'package:riden_driver_app/l10n/app_localizations.dart';
import 'package:riden_driver_app/models/earnings_forecast_view_model.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/widgets/arsb/arsb.dart';

/// "Forecast this week   $420-$580  (i)": one row for the earnings summary.
///
///  * the range comes from the real forecast response and its own currency
///    code - no symbol or currency is written here;
///  * it follows the app's one privacy toggle (hidden amounts show as dots);
///  * loading shows a shimmer row of the same height; no estimate (flag off on
///    the backend, an error, too little history) removes the row from the tree;
///  * it fades and slides in once data has loaded;
///  * the (i) opens a short explanation.
class EarningsForecastRow extends StatefulWidget {
  const EarningsForecastRow({
    super.key,
    this.controller,
    this.amountsHidden,
  });

  /// Defaults to the app-wide controller, created on first use.
  final EarningsForecastRowController? controller;

  /// Test seam for the privacy toggle (EarningController.earningsHidden).
  final bool Function()? amountsHidden;

  @override
  State<EarningsForecastRow> createState() => _EarningsForecastRowState();
}

class _EarningsForecastRowState extends State<EarningsForecastRow> {
  late final EarningsForecastRowController _controller;

  @override
  void initState() {
    super.initState();
    if (widget.controller != null) {
      _controller = widget.controller!;
      // Starts the first read for a controller nobody registered (a no-op while
      // one is already running; the repository's memory covers a repeat).
      _controller.load();
    } else if (Get.isRegistered<EarningsForecastRowController>()) {
      _controller = Get.find<EarningsForecastRowController>();
      _controller.load(); // refresh quietly; the repository's memory decides
    } else {
      _controller = Get.put(EarningsForecastRowController());
    }
  }

  bool _hidden() {
    final override = widget.amountsHidden;
    if (override != null) return override();
    return Get.isRegistered<EarningController>()
        ? Get.find<EarningController>().earningsHidden.value
        : true;
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      switch (_controller.state.value) {
        case ForecastRowState.none:
          return const SizedBox.shrink();
        case ForecastRowState.loading:
          return const _ForecastSkeleton();
        case ForecastRowState.ready:
          final vm = _controller.viewModel.value;
          if (vm == null) return const SizedBox.shrink();
          // Reading the toggle inside Obx keeps the row live with it.
          final hidden = _hidden();
          return ArsbEntrance(
            key: const ValueKey('forecast-row-entrance'),
            child: _ForecastContent(vm: vm, hidden: hidden),
          );
      }
    });
  }
}

const double _kRowHeight = 48;

class _ForecastContent extends StatelessWidget {
  const _ForecastContent({required this.vm, required this.hidden});

  final EarningsForecastViewModel vm;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    final l10n = AppLocalizations.of(context);
    final range = vm.rangeText(hidden: hidden);
    if (range == null) return const SizedBox.shrink();

    return Semantics(
      container: true,
      label: hidden
          ? l10n.forecastRowHiddenSemantics
          : l10n.forecastRowSemantics(range),
      excludeSemantics: true,
      child: ConstrainedBox(
        key: const ValueKey('forecast-row'),
        constraints: const BoxConstraints(minHeight: _kRowHeight),
        child: Row(
          children: [
            Expanded(
              child: Text(
                l10n.forecastRowLabel,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: ArsbType.bodySmall(p.onSurfaceVariant),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  range,
                  maxLines: 1,
                  // Earnings are the driver app's one warm accent.
                  style: ArsbType.titleMedium(RidenColors.money(p.dark)),
                ),
              ),
            ),
            _InfoButton(palette: p, l10n: l10n),
          ],
        ),
      ),
    );
  }
}

class _InfoButton extends StatelessWidget {
  const _InfoButton({required this.palette, required this.l10n});

  final ArsbPalette palette;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 48,
      height: 48,
      child: IconButton(
        tooltip: l10n.forecastInfoTooltip,
        padding: EdgeInsets.zero,
        onPressed: () {
          ArsbHaptics.selection();
          showForecastInfoSheet(context);
        },
        icon: Icon(
          Icons.info_outline_rounded,
          size: 16,
          color: palette.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// "Based on your recent activity and local demand".
Future<void> showForecastInfoSheet(BuildContext context) {
  return showArsbSheet<void>(
    context: context,
    builder: (sheet) {
      final p = ArsbPalette.of(sheet);
      final l10n = AppLocalizations.of(sheet);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            l10n.forecastRowLabel,
            textAlign: TextAlign.center,
            style: ArsbType.titleMedium(p.onSurface),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.forecastInfoBody,
            textAlign: TextAlign.center,
            style: ArsbType.bodyMedium(p.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(double.infinity, 48),
              foregroundColor: p.link,
            ),
            onPressed: () => Navigator.of(sheet).pop(),
            child: Text(l10n.commonGotIt, style: ArsbType.labelLarge(p.link)),
          ),
        ],
      );
    },
  );
}

/// The loading row: the same height as the real one, label and value shaped.
class _ForecastSkeleton extends StatelessWidget {
  const _ForecastSkeleton();

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      key: const ValueKey('forecast-skeleton'),
      constraints: const BoxConstraints(minHeight: _kRowHeight),
      child: const ArsbShimmer(
        child: Row(
          children: [
            ArsbSkeletonBox(width: 120, height: 12),
            Spacer(),
            ArsbSkeletonBox(width: 96, height: 18),
            SizedBox(width: 16),
            ArsbSkeletonBox(width: 16, height: 16, radius: 8),
            SizedBox(width: 16),
          ],
        ),
      ),
    );
  }
}
