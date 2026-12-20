import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/models/drive_report.dart';
import 'package:riden_driver_app/screens/drive_report/safety_score_donut.dart';
import 'package:riden_driver_app/services/drive_report_service.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/riden_primary_button.dart';

enum _Phase { loading, ready, notReady, unavailable }

/// How the last trip went: a safety-score donut, what went well, coaching for
/// next time and the trip's numbers.
///
/// The report is produced a couple of minutes after a ride, so opening this
/// early shows a calm "preparing" state while it waits (polling at the
/// server's pace for up to ~5 minutes) and stops the moment the driver leaves.
/// If it never arrives, the screen says so quietly — nothing alarming, and the
/// trip's details keep a way back in.
///
/// Tone is deliberately warm: no scary colours, a low score is "room to grow".
class DriveReportScreen extends StatefulWidget {
  const DriveReportScreen({super.key, required this.rideId, this.service});

  final String rideId;

  /// Injected in tests; defaults to the app-wide service.
  final DriveReportService? service;

  /// Opens the report for [rideId].
  static void open(String rideId) {
    try {
      Get.to<void>(() => DriveReportScreen(rideId: rideId), preventDuplicates: false);
    } catch (_) {}
  }

  @override
  State<DriveReportScreen> createState() => _DriveReportScreenState();
}

class _DriveReportScreenState extends State<DriveReportScreen> {
  DriveReportService get _service => widget.service ?? DriveReportService.I;

  DriveReportPoll? _poll;
  _Phase _phase = _Phase.loading;
  DriveReport? _report;

  @override
  void initState() {
    super.initState();
    final cached = _service.cached(widget.rideId);
    if (cached != null) {
      _report = cached;
      _phase = _Phase.ready;
    } else {
      _startPolling();
    }
  }

  void _startPolling() {
    _poll?.cancel();
    final poll = _service.poll(widget.rideId);
    _poll = poll;
    unawaited(poll.result.then((outcome) {
      if (!mounted || !identical(_poll, poll)) return;
      setState(() {
        switch (outcome) {
          case DriveReportReady(:final report):
            _report = report;
            _phase = _Phase.ready;
          case DriveReportUnavailable():
            _phase = _Phase.unavailable;
          case DriveReportNotReady():
            _phase = _Phase.notReady;
          case DriveReportCancelled():
            break;
        }
      });
    }));
  }

  void _retry() {
    setState(() => _phase = _Phase.loading);
    _startPolling();
  }

  @override
  void dispose() {
    // Leaving the screen ends the wait.
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = isDark ? Colors.white : AppColors.textDark;
    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0D0D0D) : const Color(0xFFE7EFFC),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Back',
                    icon: Icon(Icons.arrow_back_ios_new_rounded, color: primary, size: 20),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  Expanded(
                    child: Text('Drive report',
                        textAlign: TextAlign.center, style: AppTypography.h3(primary)),
                  ),
                  const SizedBox(width: 48), // balances the back button
                ],
              ),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: switch (_phase) {
                  _Phase.loading => const _Preparing(key: ValueKey('loading')),
                  _Phase.ready => _ReportBody(key: const ValueKey('ready'), report: _report!),
                  _Phase.notReady => _Quiet(
                      key: const ValueKey('not-ready'),
                      icon: Icons.hourglass_empty_rounded,
                      title: 'Your report isn\'t ready yet',
                      message: 'We\'re still reviewing this trip. Check back in a few minutes — '
                          'you\'ll also find it in the trip\'s details.',
                      actionLabel: 'Check again',
                      onAction: _retry,
                    ),
                  _Phase.unavailable => const _Quiet(
                      key: ValueKey('unavailable'),
                      icon: Icons.insights_outlined,
                      title: 'No report for this trip',
                      message: 'Short trips don\'t get a drive report. The next longer one will.',
                    ),
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── states ──────────────────────────────────────────────────────────────────

class _Preparing extends StatelessWidget {
  const _Preparing({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = isDark ? Colors.white : AppColors.textDark;
    final secondary = isDark ? RidenColors.textSecondary : AppColors.textLight;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 38,
              height: 38,
              child: CircularProgressIndicator(strokeWidth: 3, color: RidenColors.accentCyan),
            ),
            const SizedBox(height: 22),
            Text('Preparing your drive report…',
                textAlign: TextAlign.center, style: AppTypography.bodyLarge(primary)),
            const SizedBox(height: 8),
            Text(
              'It usually takes a couple of minutes after a trip.',
              textAlign: TextAlign.center,
              style: AppTypography.bodySmall(secondary).copyWith(height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}

class _Quiet extends StatelessWidget {
  const _Quiet({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = isDark ? Colors.white : AppColors.textDark;
    final secondary = isDark ? RidenColors.textSecondary : AppColors.textLight;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: RidenColors.primaryBlue.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: RidenColors.accentCyan, size: 34),
            ),
            const SizedBox(height: 20),
            Text(title,
                textAlign: TextAlign.center,
                style: AppTypography.h3(primary)),
            const SizedBox(height: 8),
            Text(message,
                textAlign: TextAlign.center,
                style: AppTypography.bodyMedium(secondary).copyWith(height: 1.5)),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 24),
              SizedBox(
                width: 200,
                child: RidenPrimaryButton(text: actionLabel!, onTap: onAction!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ── the report ──────────────────────────────────────────────────────────────

class _ReportBody extends StatelessWidget {
  const _ReportBody({super.key, required this.report});

  final DriveReport report;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = isDark ? Colors.white : AppColors.textDark;
    final secondary = isDark ? RidenColors.textSecondary : AppColors.textLight;
    final band = report.band;
    final trend = driveTrendLine(report);
    final strength = humanizeReportKey(report.strength);
    final improvement = humanizeReportKey(report.improvement);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        _Card(
          child: Column(
            children: [
              const SizedBox(height: 8),
              SafetyScoreDonut(score: report.safetyScore),
              const SizedBox(height: 14),
              Text(
                band == null ? 'Thanks for driving safely' : safetyBandLabel(band),
                textAlign: TextAlign.center,
                style: AppTypography.h3(primary),
              ),
              if (trend != null) ...[
                const SizedBox(height: 4),
                Text(trend,
                    textAlign: TextAlign.center,
                    style: AppTypography.bodySmall(RidenColors.accentCyan)),
              ],
              if (report.summary.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(report.summary,
                    textAlign: TextAlign.center,
                    style: AppTypography.bodyMedium(secondary).copyWith(height: 1.5)),
              ],
              if (!report.hasScore) ...[
                const SizedBox(height: 10),
                Text('There wasn\'t enough driving data to score this trip.',
                    textAlign: TextAlign.center, style: AppTypography.caption(secondary)),
              ],
              const SizedBox(height: 6),
            ],
          ),
        ),
        if (!report.components.isEmpty) ...[
          const SizedBox(height: 14),
          _ComponentsCard(components: report.components),
        ],
        if (strength.isNotEmpty || improvement.isNotEmpty) ...[
          const SizedBox(height: 14),
          // Equal-height cards. `stretch` needs a bounded height, which a
          // ListView child does not have, hence IntrinsicHeight.
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (strength.isNotEmpty)
                  Expanded(
                    child: _Highlight(
                      icon: Icons.thumb_up_alt_outlined,
                      color: RidenColors.successGreen,
                      label: 'Your strength',
                      value: strength,
                    ),
                  ),
                if (strength.isNotEmpty && improvement.isNotEmpty) const SizedBox(width: 12),
                if (improvement.isNotEmpty)
                  Expanded(
                    child: _Highlight(
                      icon: Icons.flag_outlined,
                      color: RidenColors.accentCyan,
                      label: 'Next focus',
                      value: improvement,
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (report.coachingSuggestions.isNotEmpty) ...[
          const SizedBox(height: 22),
          Text('Coaching for next time', style: AppTypography.label(secondary)),
          const SizedBox(height: 10),
          for (final tip in report.coachingSuggestions) ...[
            _CoachingCard(text: tip),
            const SizedBox(height: 10),
          ],
        ],
        const SizedBox(height: 12),
        _StatsRow(stats: report.stats),
      ],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.padding = const EdgeInsets.all(18)});

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: isDark ? Colors.white.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: isDark ? Colors.white.withValues(alpha: 0.12) : Colors.white),
      ),
      child: child,
    );
  }
}

class _ComponentsCard extends StatelessWidget {
  const _ComponentsCard({required this.components});

  final DriveReportComponents components;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final secondary = isDark ? RidenColors.textSecondary : AppColors.textLight;
    final rows = <(String, double?)>[
      ('Speed', components.speedCompliance),
      ('Smooth driving', components.smoothDriving),
      ('Check-ins', components.checkinResponsiveness),
      ('Safe zones', components.geofenceCompliance),
    ].where((r) => r.$2 != null).toList();

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('How you drove', style: AppTypography.label(secondary)),
          const SizedBox(height: 12),
          for (var i = 0; i < rows.length; i++) ...[
            _ComponentBar(label: rows[i].$1, value: rows[i].$2!),
            if (i != rows.length - 1) const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }
}

class _ComponentBar extends StatelessWidget {
  const _ComponentBar({required this.label, required this.value});

  final String label;

  /// 0–100.
  final double value;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = isDark ? Colors.white : AppColors.textDark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: AppTypography.bodySmall(primary))),
            Text('${value.round()}',
                style: AppTypography.bodySmall(primary).copyWith(fontWeight: FontWeight.w600)),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Stack(
            children: [
              Container(height: 6, color: primary.withValues(alpha: 0.09)),
              // Always the same warm gradient: a shorter bar is simply shorter,
              // never a different, alarming colour.
              FractionallySizedBox(
                widthFactor: (value / 100).clamp(0.02, 1.0),
                child: Container(
                  height: 6,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFF12C5ED), Color(0xFF26A766)],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Highlight extends StatelessWidget {
  const _Highlight({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = isDark ? Colors.white : AppColors.textDark;
    final secondary = isDark ? RidenColors.textSecondary : AppColors.textLight;
    return _Card(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 18),
              const SizedBox(width: 6),
              Expanded(child: Text(label, style: AppTypography.caption(secondary))),
            ],
          ),
          const SizedBox(height: 8),
          Text(value,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.bodyMedium(primary).copyWith(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _CoachingCard extends StatelessWidget {
  const _CoachingCard({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = isDark ? Colors.white : AppColors.textDark;
    return _Card(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: RidenColors.successGreen.withValues(alpha: 0.16),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.lightbulb_outline_rounded,
                color: RidenColors.successGreen, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: AppTypography.bodyMedium(primary).copyWith(height: 1.45)),
          ),
        ],
      ),
    );
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow({required this.stats});

  final DriveReportStats stats;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final divider = (isDark ? Colors.white : Colors.black).withValues(alpha: 0.10);
    Widget cell(String value, String label, {Color? color}) => Expanded(
          child: _Stat(value: value, label: label, color: color),
        );
    return _Card(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 6),
      child: Row(
        children: [
          cell(formatReportDistance(stats.distanceKm), 'Distance'),
          Container(width: 1, height: 34, color: divider),
          cell(formatReportDuration(stats.durationMin), 'Time'),
          Container(width: 1, height: 34, color: divider),
          cell(formatReportMoney(stats.earningsCad), 'Earned', color: RidenColors.indicatorGreen),
          Container(width: 1, height: 34, color: divider),
          cell(formatReportMoney(stats.tipCad), 'Tips', color: const Color(0xFFF5A623)),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label, this.color});

  final String value;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = isDark ? Colors.white : AppColors.textDark;
    final secondary = isDark ? RidenColors.textSecondary : AppColors.textLight;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(value, maxLines: 1, style: AppTypography.priceMedium(color ?? primary)),
        ),
        const SizedBox(height: 4),
        Text(label, style: AppTypography.caption(secondary)),
      ],
    );
  }
}
