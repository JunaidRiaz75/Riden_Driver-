import 'dart:async';

import 'package:flutter/material.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/money_format.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_tokens.dart';
import 'package:riden_driver_app/widgets/count_up_text.dart';
import 'package:riden_driver_app/widgets/riden_primary_button.dart';

/// "Trip complete" (design preview, screen 07): the driver's net earnings
/// count up from 0 over 600 ms, the tip (if any) gets its own green line, then
/// today's total ticks up by what the trip paid.
///
/// Only the driver's own money is shown: the earning (with the tolls it
/// includes), the tip and the day's total. Never the passenger's fare, a
/// commission, a service fee or a percentage (owner decision 2026-10-26).
class TripCompleteSheet extends StatefulWidget {
  const TripCompleteSheet({
    super.key,
    required this.net,
    required this.symbol,
    required this.todayBefore,
    required this.todayAfter,
    required this.onFindNext,
    this.tip,
    this.tolls,
    this.passengerName = '',
    this.onRate,
  });

  /// `driver_earning`.
  final double net;

  /// The tip, when the rider tipped (shown only above zero).
  final double? tip;

  /// The tolls already inside [net] (shown only above zero, as "Includes
  /// C$X tolls" under the amount; never added on top).
  final double? tolls;

  /// The currency symbol, e.g. "C$".
  final String symbol;

  /// Today's total before this trip, and after it (the server's figure once it
  /// lands; until then an estimate). A change in [todayAfter] counts on.
  final double todayBefore;
  final double todayAfter;
  final String passengerName;
  final VoidCallback onFindNext;

  /// The "Rate" link under the button; null hides it.
  final VoidCallback? onRate;

  @override
  State<TripCompleteSheet> createState() => _TripCompleteSheetState();
}

class _TripCompleteSheetState extends State<TripCompleteSheet> {
  /// After the net has counted up (600 ms) and a beat.
  static const Duration _revealAfter = Duration(milliseconds: 850);

  Timer? _timer;
  bool _revealed = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(_revealAfter, () {
      if (mounted) setState(() => _revealed = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _money(double v) => formatMoneyWith(v, widget.symbol);

  @override
  Widget build(BuildContext context) {
    final reduced = ArsbMotion.reduced(context);
    final shown = _revealed || reduced;
    final ink = context.textPrimary;
    final mute = context.textSecondary;
    final tip = widget.tip ?? 0;
    final tolls = widget.tolls ?? 0;
    final first = widget.passengerName.trim().split(RegExp(r'\s+')).first;
    return Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        key: const Key('trip-complete-sheet'),
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(22, 14, 22, 28),
        decoration: BoxDecoration(
          color: context.sheetBackground,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    decoration: const BoxDecoration(
                      color: ArsbSignature.go,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.check_rounded,
                      size: 16,
                      color: Color(0xFF062414),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      'Trip complete',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyLarge(ink)
                          .copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (first.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        first,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodySmall(mute),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 22),
              Center(
                child: Text('You earned', style: AppTypography.bodySmall(mute)),
              ),
              Center(
                child: CountUpText(
                  key: const Key('trip-complete-net'),
                  value: widget.net,
                  format: _money,
                  style: ArsbSignature.mono(
                    RidenColors.money(context.isDarkMode),
                    size: 56,
                    height: 1.1,
                    letterSpacing: -1.6,
                  ),
                ),
              ),
              if (tolls > 0)
                Center(
                  child: Text(
                    'Includes ${_money(tolls)} tolls',
                    key: const Key('trip-complete-tolls'),
                    style: AppTypography.bodySmall(mute),
                  ),
                ),
              AnimatedOpacity(
                opacity: shown ? 1 : 0,
                duration: reduced ? Duration.zero : const Duration(milliseconds: 250),
                child: Column(
                  children: [
                    if (tip > 0) ...[
                      const SizedBox(height: 14),
                      Row(
                        key: const Key('trip-complete-tip'),
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              first.isEmpty ? 'Tip' : 'Tip from $first',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.bodyMedium(mute),
                            ),
                          ),
                          Text(
                            '+${_money(tip)}',
                            style: ArsbSignature.mono(ArsbSignature.go, size: 15),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        color: ink.withValues(alpha: 0.05),
                        border: Border.all(color: ink.withValues(alpha: 0.13)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              "Today's total",
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.bodyMedium(mute),
                            ),
                          ),
                          if (shown)
                            CountUpText(
                              key: const Key('trip-complete-today'),
                              from: widget.todayBefore,
                              value: widget.todayAfter,
                              format: _money,
                              style: ArsbSignature.mono(ink, size: 20),
                            )
                          else
                            Text(
                              _money(widget.todayBefore),
                              style: ArsbSignature.mono(ink, size: 20),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              RidenPrimaryButton(text: 'Find next ride', onTap: widget.onFindNext),
              if (widget.onRate != null) ...[
                const SizedBox(height: 6),
                TextButton(
                  onPressed: widget.onRate,
                  child: Text(
                    first.isEmpty ? 'Rate passenger' : 'Rate $first',
                    style: AppTypography.label(mute),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
