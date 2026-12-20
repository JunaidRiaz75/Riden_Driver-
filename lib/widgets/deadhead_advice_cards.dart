import 'package:flutter/material.dart';
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/l10n/app_localizations.dart';
import 'package:riden_driver_app/models/deadhead_advice.dart';
import 'package:riden_driver_app/services/deadhead_advice_service.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';

/// The app's strings, or English where a test / gallery has no delegates.
AppLocalizations _l10n(BuildContext context) =>
    Localizations.of<AppLocalizations>(context, AppLocalizations) ??
    lookupAppLocalizations(const Locale('en'));

/// The strip's colours for one verdict in one theme.
@immutable
class DeadheadStripTone {
  const DeadheadStripTone({
    required this.background,
    required this.border,
    required this.accent,
  });

  final Color background;
  final Color border;

  /// Icon + headline.
  final Color accent;

  /// Caution = the app's warning yellow / gold; strong caution = the money
  /// orange. Light mode uses the same tones, deepened for contrast on white.
  static DeadheadStripTone of(DeadheadVerdict verdict, {required bool dark}) {
    switch (verdict) {
      case DeadheadVerdict.caution:
        return dark
            ? DeadheadStripTone(
                background: RidenColors.warningGold.withValues(alpha: 0.13),
                border: RidenColors.warningYellow.withValues(alpha: 0.35),
                accent: RidenColors.warningYellow,
              )
            : DeadheadStripTone(
                background: RidenColors.warningYellow.withValues(alpha: 0.16),
                border: RidenColors.warningGold.withValues(alpha: 0.75),
                accent: Color.lerp(
                  RidenColors.warningGold,
                  AppColors.textDark,
                  0.45,
                )!,
              );
      case DeadheadVerdict.strongCaution:
        return dark
            ? DeadheadStripTone(
                background: RidenColors.moneyOrange.withValues(alpha: 0.14),
                border: RidenColors.moneyOrange.withValues(alpha: 0.55),
                accent: RidenColors.moneyOrange,
              )
            : DeadheadStripTone(
                background: RidenColors.moneyOrange.withValues(alpha: 0.16),
                border: RidenColors.moneyOrange.withValues(alpha: 0.8),
                accent: RidenColors.moneyOrangeLight,
              );
    }
  }
}

/// The "long drive back" strip inside the ride offer card, between the trip
/// details and the Accept / Decline bar. Nothing (zero size) until the
/// server's advice for this offer has arrived, and nothing when it says
/// `shown: false`. It only READS: the one request per offer is started by
/// the Home screen when the offer arrives ([DeadheadAdviceService]).
class DeadheadOfferStrip extends StatelessWidget {
  const DeadheadOfferStrip({super.key, required this.rideId});

  final String rideId;

  static const stripKey = Key('deadhead-offer-strip');

  @override
  Widget build(BuildContext context) {
    if (!ArsbUiFlags.deadheadShield || rideId.isEmpty) {
      return const SizedBox.shrink();
    }
    return ValueListenableBuilder<DeadheadAdvice?>(
      valueListenable: DeadheadAdviceService.I.offerAdvice(rideId),
      builder: (context, advice, _) {
        if (advice == null) return const SizedBox.shrink();
        return _strip(context, advice);
      },
    );
  }

  Widget _strip(BuildContext context, DeadheadAdvice advice) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tone = DeadheadStripTone.of(advice.verdict, dark: dark);
    final strong = advice.verdict == DeadheadVerdict.strongCaution;
    final body = dark
        ? Colors.white.withValues(alpha: 0.78)
        : AppColors.textDark.withValues(alpha: 0.85);
    final quiet = dark
        ? Colors.white.withValues(alpha: 0.45)
        : AppColors.textLight;
    final disclaimer = advice.disclaimer.isNotEmpty
        ? advice.disclaimer
        : _l10n(context).deadheadEstimateOnly;
    return Container(
      key: stripKey,
      width: double.infinity,
      margin: EdgeInsets.fromLTRB(10.w, 0, 10.w, 15.h),
      padding: EdgeInsets.symmetric(horizontal: 11.w, vertical: 9.h),
      decoration: BoxDecoration(
        color: tone.background,
        borderRadius: BorderRadius.circular(18.r),
        border: Border.all(color: tone.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(top: 1.h),
            child: Icon(
              strong ? Icons.warning_amber_rounded : Icons.u_turn_left_rounded,
              size: 18.sp,
              color: tone.accent,
            ),
          ),
          SizedBox(width: 9.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  advice.headline,
                  style: AppTypography.label(
                    tone.accent,
                  ).copyWith(fontWeight: FontWeight.w600, height: 1.3),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (advice.detail.isNotEmpty) ...[
                  SizedBox(height: 2.h),
                  Text(
                    advice.detail,
                    style: AppTypography.bodySmall(body).copyWith(height: 1.35),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                SizedBox(height: 3.h),
                Text(
                  disclaimer,
                  style: AppTypography.caption(quiet),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Plan your way back" on the trip panel: up to three busier places near
/// the drop-off. Collapsed to one row by default; a tap opens it. Shown only
/// while the trip's advice says `shown: true` with a non-empty strategy. It
/// never starts navigation.
class DeadheadPlanCard extends StatefulWidget {
  const DeadheadPlanCard({super.key, required this.rideId, this.padding});

  final String rideId;

  /// Space around the card, only while it shows.
  final EdgeInsetsGeometry? padding;

  static const cardKey = Key('deadhead-plan-card');
  static const headerKey = Key('deadhead-plan-header');

  /// Option rows are keyed `deadhead-plan-option-<index>`.
  static Key optionKey(int index) => ValueKey('deadhead-plan-option-$index');
  static const thrustKey = Key('deadhead-plan-thrust');

  /// At most this many suggestions are listed.
  static const int maxOptions = 3;

  @override
  State<DeadheadPlanCard> createState() => _DeadheadPlanCardState();
}

class _DeadheadPlanCardState extends State<DeadheadPlanCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    if (!ArsbUiFlags.deadheadShield || widget.rideId.isEmpty) {
      return const SizedBox.shrink();
    }
    return ValueListenableBuilder<DeadheadAdvice?>(
      valueListenable: DeadheadAdviceService.I.tripAdvice(widget.rideId),
      builder: (context, advice, _) {
        if (advice == null || advice.strategy.isEmpty) {
          return const SizedBox.shrink();
        }
        final card = _card(context, advice);
        final pad = widget.padding;
        return pad == null ? card : Padding(padding: pad, child: card);
      },
    );
  }

  Widget _card(BuildContext context, DeadheadAdvice advice) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final l10n = _l10n(context);
    final ink = dark ? Colors.white : AppColors.textDark;
    final muted = dark ? RidenColors.textSecondary : AppColors.textLight;
    final accent = dark ? RidenColors.accentCyan : RidenColors.primaryBlue;
    final line = dark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.07);
    final options = advice.strategy.take(DeadheadPlanCard.maxOptions).toList();
    return Container(
      key: DeadheadPlanCard.cardKey,
      decoration: BoxDecoration(
        color: dark ? RidenColors.containerGray : Colors.white,
        borderRadius: BorderRadius.circular(20.r),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            button: true,
            expanded: _open,
            child: GestureDetector(
              key: DeadheadPlanCard.headerKey,
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _open = !_open),
              child: Padding(
                padding: EdgeInsets.all(12.r),
                child: Row(
                  children: [
                    Icon(Icons.u_turn_left_rounded, size: 18.sp, color: accent),
                    SizedBox(width: 8.w),
                    Expanded(
                      child: Text(
                        l10n.deadheadPlanTitle,
                        style: AppTypography.label(
                          ink,
                        ).copyWith(fontWeight: FontWeight.w600),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Icon(
                      _open
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 20.sp,
                      color: muted,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_open)
            Padding(
              padding: EdgeInsets.fromLTRB(12.w, 0, 12.w, 12.h),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    advice.detail.isNotEmpty
                        ? advice.detail
                        : l10n.deadheadPlanSub,
                    style: AppTypography.bodySmall(muted).copyWith(height: 1.4),
                  ),
                  SizedBox(height: 6.h),
                  for (var i = 0; i < options.length; i++)
                    _option(
                      context,
                      i,
                      options[i],
                      ink: ink,
                      muted: muted,
                      accent: accent,
                      line: line,
                      dark: dark,
                    ),
                  SizedBox(height: 8.h),
                  Text(
                    l10n.deadheadPlanFooter,
                    textAlign: TextAlign.center,
                    style: AppTypography.caption(
                      dark
                          ? Colors.white.withValues(alpha: 0.45)
                          : AppColors.textLight,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// "27 km" (whole km from 10 up, else one decimal), as the server sent it.
  static String _km(double km) => km.toStringAsFixed(km < 10 ? 1 : 0);

  /// "1.3" for a Thrust multiplier.
  static String _thrust(double t) => t.toStringAsFixed(1);

  Widget _option(
    BuildContext context,
    int index,
    DeadheadStrategyOption o, {
    required Color ink,
    required Color muted,
    required Color accent,
    required Color line,
    required bool dark,
  }) {
    final l10n = _l10n(context);
    final money = RidenColors.money(dark);
    return Container(
      key: DeadheadPlanCard.optionKey(index),
      padding: EdgeInsets.symmetric(vertical: 8.h),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: line)),
      ),
      child: Row(
        children: [
          Container(
            width: 30.r,
            height: 30.r,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: accent.withValues(alpha: 0.12),
            ),
            child: Icon(
              o.isAirportQueue ? Icons.flight_rounded : Icons.gps_fixed_rounded,
              size: 16.sp,
              color: accent,
            ),
          ),
          SizedBox(width: 10.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        o.name,
                        style: AppTypography.bodySmall(
                          ink,
                        ).copyWith(fontWeight: FontWeight.w600),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (o.thrust != null) ...[
                      SizedBox(width: 5.w),
                      Container(
                        key: DeadheadPlanCard.thrustKey,
                        padding: EdgeInsets.symmetric(
                          horizontal: 6.w,
                          vertical: 2.h,
                        ),
                        decoration: BoxDecoration(
                          color: RidenColors.moneyOrange.withValues(
                            alpha: 0.15,
                          ),
                          borderRadius: BorderRadius.circular(10.r),
                        ),
                        child: Text(
                          l10n.deadheadThrustChip(_thrust(o.thrust!)),
                          style: AppTypography.caption(
                            money,
                          ).copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ],
                ),
                if (o.note.isNotEmpty)
                  Text(
                    o.note,
                    style: AppTypography.caption(muted),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          if (o.distanceKm != null) ...[
            SizedBox(width: 8.w),
            Text(
              l10n.deadheadDistanceKm(_km(o.distanceKm!)),
              style: AppTypography.bodySmall(
                accent,
              ).copyWith(fontWeight: FontWeight.w600),
            ),
          ],
        ],
      ),
    );
  }
}
