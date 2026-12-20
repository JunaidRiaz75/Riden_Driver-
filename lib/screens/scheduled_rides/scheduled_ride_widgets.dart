import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:riden_driver_app/models/scheduled_row.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/riden_primary_button.dart';

/// Pieces of the Scheduled rides screen, in the app's existing look (dark
/// sheet surfaces, Poppins via AppTypography, the gradient primary button).

bool _dark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;

Color _surface(BuildContext c) => _dark(c)
    ? Colors.white.withValues(alpha: 0.07)
    : Colors.white.withValues(alpha: 0.75);

Color _hairline(BuildContext c) => _dark(c)
    ? Colors.white.withValues(alpha: 0.08)
    : Colors.black.withValues(alpha: 0.07);

const Color _amber = Color(0xFFF0B429);

/// "Today", "Tomorrow", then "Thu 13".
String scheduledDayLabel(DateTime day, DateTime today) {
  final diff = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Tomorrow';
  return DateFormat('EEE d').format(day);
}

/// The next [count] calendar days starting today (local, at midnight).
List<DateTime> scheduledDays(DateTime now, {int count = 7}) {
  final local = now.toLocal();
  return List.generate(
    count,
    (i) => DateTime(local.year, local.month, local.day + i),
  );
}

class ScheduledDayChips extends StatelessWidget {
  const ScheduledDayChips({
    super.key,
    required this.days,
    required this.selected,
    required this.today,
    required this.onSelected,
  });

  final List<DateTime> days;
  final int selected;
  final DateTime today;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: days.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final on = i == selected;
          return Semantics(
            selected: on,
            button: true,
            child: InkWell(
              key: ValueKey('scheduled-day-$i'),
              borderRadius: BorderRadius.circular(20),
              onTap: () => onSelected(i),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: on ? RidenColors.primaryBlue : _surface(context),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: on ? RidenColors.primaryBlue : _hairline(context),
                  ),
                ),
                child: Text(
                  scheduledDayLabel(days[i], today),
                  style: AppTypography.label(
                    on ? Colors.white : context.textPrimary,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// "Reserving is paused until Tue, Nov 24 after too many late releases."
/// plus the strike count. Nothing when not paused and no strikes.
class ScheduledStandingBanner extends StatelessWidget {
  const ScheduledStandingBanner({
    super.key,
    required this.board,
    required this.now,
  });

  final ScheduledBoard? board;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final b = board;
    if (b == null) return const SizedBox.shrink();
    final paused = b.isPaused(now);
    if (!paused && b.strikes <= 0) return const SizedBox.shrink();
    final strikes = b.strikes == 1
        ? '1 late release in the last 14 days.'
        : '${b.strikes} late releases in the last 14 days.';
    final fg = _dark(context) ? _amber : const Color(0xFF9A6700);
    return Container(
      key: ValueKey(paused ? 'scheduled-paused-banner' : 'scheduled-strikes'),
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _amber.withValues(alpha: _dark(context) ? 0.12 : 0.16),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _amber.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            paused
                ? Icons.pause_circle_outline_rounded
                : Icons.info_outline_rounded,
            color: fg,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (paused)
                  Text(
                    scheduledPausedMessage(b.pausedUntil),
                    style: AppTypography.bodyMedium(context.textPrimary),
                  ),
                if (b.strikes > 0)
                  Padding(
                    padding: EdgeInsets.only(top: paused ? 4 : 0),
                    child: Text(
                      paused
                          ? strikes
                          : '$strikes ${ScheduledBoard.strikesLimit} pauses reserving for 14 days.',
                      style: AppTypography.bodySmall(fg),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One scheduled ride. [mine] rows show "Go online by" and Release;
/// available rows show Reserve.
class ScheduledRideCard extends StatelessWidget {
  const ScheduledRideCard({
    super.key,
    required this.row,
    required this.mine,
    required this.now,
    required this.busy,
    required this.onAction,
    this.actionEnabled = true,
  });

  final ScheduledRow row;
  final bool mine;
  final DateTime now;
  final bool busy;
  final bool actionEnabled;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final secondary = context.textSecondary;
    final earning = row.earningLabel;
    final trip = row.tripLabel;
    return Container(
      key: ValueKey('scheduled-row-${row.rideId}'),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _surface(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _hairline(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  row.timeLabel(now: now),
                  style: AppTypography.h3(context.textPrimary),
                ),
              ),
              if (earning != null)
                Text(
                  earning,
                  style: AppTypography.priceMedium(
                    RidenColors.money(_dark(context)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            row.routeLabel,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.bodyLarge(context.textPrimary),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (trip.isNotEmpty)
                Text(trip, style: AppTypography.bodySmall(secondary)),
              if (row.rideType.isNotEmpty) _Tag(text: row.rideType),
              if (row.isAirport)
                const _Tag(
                  text: 'Airport',
                  icon: Icons.local_airport_rounded,
                  key: ValueKey('scheduled-airport-tag'),
                ),
            ],
          ),
          if (mine) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.wifi_tethering_rounded, size: 16, color: secondary),
                const SizedBox(width: 6),
                Text(
                  'Go online by ${row.onlineByLabel(now: now)}',
                  style: AppTypography.label(context.textPrimary),
                ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          if (mine)
            SizedBox(
              width: double.infinity,
              height: 46,
              child: OutlinedButton(
                key: ValueKey('scheduled-release-${row.rideId}'),
                onPressed: busy ? null : onAction,
                style: OutlinedButton.styleFrom(
                  side: BorderSide(
                    color: RidenColors.brandRed.withValues(alpha: 0.7),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(
                      AppSpacing.buttonRadius,
                    ),
                  ),
                ),
                child: busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        'Release',
                        style: AppTypography.button(RidenColors.brandRed),
                      ),
              ),
            )
          else
            Opacity(
              opacity: actionEnabled ? 1 : 0.4,
              child: RidenPrimaryButton(
                key: ValueKey('scheduled-reserve-${row.rideId}'),
                text: 'Reserve',
                height: 46,
                isLoading: busy,
                onTap: actionEnabled ? onAction : () {},
              ),
            ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({super.key, required this.text, this.icon});

  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final fg = _dark(context)
        ? const Color(0xFF9CA8FF)
        : const Color(0xFF3A2DB5);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: AppTypography.caption(
              fg,
            ).copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// A centred message inside a scrollable, so pull to refresh still works.
class ScheduledEmptyState extends StatelessWidget {
  const ScheduledEmptyState({
    super.key,
    required this.title,
    required this.message,
    this.icon = Icons.event_available_rounded,
  });

  final String title;
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(32, 64, 32, 32),
      children: [
        Icon(icon, size: 44, color: context.textSecondary),
        const SizedBox(height: 14),
        Text(
          title,
          textAlign: TextAlign.center,
          style: AppTypography.h3(context.textPrimary),
        ),
        const SizedBox(height: 6),
        Text(
          message,
          textAlign: TextAlign.center,
          style: AppTypography.bodyMedium(context.textSecondary),
        ),
      ],
    );
  }
}

/// Cancel / confirm dialog in the sheet colours. Resolves true on confirm.
Future<bool> showScheduledConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: ctx.sheetBackground,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(title, style: AppTypography.h3(ctx.textPrimary)),
      content: Text(
        message,
        key: const ValueKey('scheduled-confirm-message'),
        style: AppTypography.bodyMedium(ctx.textSecondary),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text('Cancel', style: AppTypography.button(ctx.textSecondary)),
        ),
        TextButton(
          key: const ValueKey('scheduled-confirm-yes'),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(
            confirmLabel,
            style: AppTypography.button(
              destructive
                  ? RidenColors.brandRed
                  : (_dark(ctx)
                        ? const Color(0xFF9CA8FF)
                        : const Color(0xFF3A2DB5)),
            ),
          ),
        ),
      ],
    ),
  );
  return ok == true;
}
