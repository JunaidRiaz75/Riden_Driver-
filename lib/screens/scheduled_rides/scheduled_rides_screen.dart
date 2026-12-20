import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/models/scheduled_row.dart';
import 'package:riden_driver_app/screens/scheduled_rides/scheduled_ride_widgets.dart';
import 'package:riden_driver_app/services/scheduled_ride_push.dart';
import 'package:riden_driver_app/services/scheduled_rides_repository.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

/// Scheduled rides (shown only while the server's
/// `scheduled_reservations_enabled` flag is on): rides riders booked ahead.
///
///  * Available — the next 7 days, one day at a time; Reserve one.
///  * My pickups — the driver's reservations, with the time to be online by;
///    Release one (within 2 h of pickup that is a late release / strike).
///
/// The reserved ride itself arrives later as a normal ride offer.
class ScheduledRidesScreen extends StatefulWidget {
  const ScheduledRidesScreen({
    super.key,
    this.repository = const ScheduledRidesRepository(),
  });

  final ScheduledRidesRepository repository;

  /// The clock the screen reads (day chips, late-release rule). Tests swap it.
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  /// Shows a notice ("success" / "error"). Tests swap it.
  @visibleForTesting
  static void Function(bool ok, String title, String message) notice =
      _snackbar;

  static void _snackbar(bool ok, String title, String message) => ok
      ? RidenSnackbar.success(title: title, message: message)
      : RidenSnackbar.error(title: title, message: message);

  static int _open = 0;

  /// True while the screen is on the navigator.
  static bool get isOpen => _open > 0;

  /// Opens the screen, or (already open) makes it re-read.
  static void open() {
    if (isOpen) {
      ScheduledRidePush.changes.value++;
      return;
    }
    Get.to(() => const ScheduledRidesScreen());
  }

  /// The late-release warning shown before releasing within 2 h of pickup.
  static const String lateReleaseWarning =
      'Releasing now counts as a late release. 3 in 14 days pauses reserving.';

  @visibleForTesting
  static void resetForTests() {
    clock = DateTime.now;
    notice = _snackbar;
    _open = 0;
  }

  @override
  State<ScheduledRidesScreen> createState() => _ScheduledRidesScreenState();
}

class _ScheduledRidesScreenState extends State<ScheduledRidesScreen> {
  late final List<DateTime> _days;
  int _day = 0;

  ScheduledBoard? _board;
  List<ScheduledRow>? _mine;
  String? _availableError;
  String? _mineError;
  bool _unavailable = false;
  bool _loadingAvailable = true;
  bool _loadingMine = true;
  final Set<String> _busy = {};
  int _availableSeq = 0;

  ScheduledRidesRepository get _repo => widget.repository;
  DateTime get _now => ScheduledRidesScreen.clock();

  @override
  void initState() {
    super.initState();
    ScheduledRidesScreen._open++;
    _days = scheduledDays(_now);
    ScheduledRidePush.changes.addListener(_onPush);
    unawaited(_reloadAll());
  }

  @override
  void dispose() {
    ScheduledRidesScreen._open--;
    ScheduledRidePush.changes.removeListener(_onPush);
    super.dispose();
  }

  void _onPush() {
    if (mounted) unawaited(_reloadAll());
  }

  Future<void> _reloadAll() => Future.wait([_loadAvailable(), _loadMine()]);

  Future<void> _loadAvailable() async {
    final seq = ++_availableSeq;
    if (mounted && !_loadingAvailable) setState(() => _loadingAvailable = true);
    final res = await _repo.available(day: _days[_day]);
    if (!mounted || seq != _availableSeq) return; // a newer day was picked
    setState(() {
      _loadingAvailable = false;
      _unavailable = _unavailable || res.unavailable;
      if (res.ok) {
        _board = res.value;
        _availableError = null;
      } else {
        _availableError = res.message;
      }
    });
  }

  Future<void> _loadMine() async {
    if (mounted && !_loadingMine) setState(() => _loadingMine = true);
    final res = await _repo.mine();
    if (!mounted) return;
    setState(() {
      _loadingMine = false;
      _unavailable = _unavailable || res.unavailable;
      if (res.ok) {
        _mine = res.value;
        _mineError = null;
      } else {
        _mineError = res.message;
      }
    });
  }

  void _pickDay(int i) {
    if (i == _day) return;
    setState(() {
      _day = i;
      _board = _board == null
          ? null
          : ScheduledBoard(
              pausedUntil: _board!.pausedUntil,
              strikes: _board!.strikes,
              maxReservations: _board!.maxReservations,
            );
    });
    unawaited(_loadAvailable());
  }

  bool get _paused => _board?.isPaused(_now) ?? false;

  Future<void> _reserve(ScheduledRow row) async {
    if (_paused) {
      ScheduledRidesScreen.notice(
        false,
        "Can't reserve",
        scheduledPausedMessage(_board?.pausedUntil),
      );
      return;
    }
    final ok = await showScheduledConfirm(
      context,
      title: 'Reserve this pickup?',
      message:
          'Be online by ${row.onlineByLabel(now: _now)} to keep this pickup.',
      confirmLabel: 'Reserve',
    );
    if (!ok || !mounted) return;
    setState(() => _busy.add(row.rideId));
    final res = await _repo.reserve(
      row.rideId,
      pausedUntil: _board?.pausedUntil,
    );
    if (!mounted) return;
    setState(() => _busy.remove(row.rideId));
    if (res.ok) {
      ScheduledRidesScreen.notice(
        true,
        'Pickup reserved',
        'Be online by ${row.onlineByLabel(now: _now)} to keep this pickup.',
      );
    } else {
      ScheduledRidesScreen.notice(false, "Couldn't reserve", res.message ?? '');
    }
    unawaited(_reloadAll());
  }

  Future<void> _release(ScheduledRow row) async {
    final late = row.isLateRelease(_now);
    final ok = await showScheduledConfirm(
      context,
      title: 'Release this pickup?',
      message: late
          ? ScheduledRidesScreen.lateReleaseWarning
          : 'The ride goes back to other drivers.',
      confirmLabel: 'Release',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy.add(row.rideId));
    final res = await _repo.release(row.rideId);
    if (!mounted) return;
    setState(() => _busy.remove(row.rideId));
    if (res.ok) {
      ScheduledRidesScreen.notice(
        true,
        'Pickup released',
        res.value?.strike == true
            ? 'This counted as a late release.'
            : 'The ride is back in the list for other drivers.',
      );
    } else {
      ScheduledRidesScreen.notice(false, "Couldn't release", res.message ?? '');
    }
    unawaited(_reloadAll());
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final mineCount = _mine?.length;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: dark
            ? RidenColors.backgroundBase
            : AppColors.lightBackground,
        appBar: AppBar(
          backgroundColor: dark
              ? RidenColors.backgroundBase
              : AppColors.lightBackground,
          foregroundColor: context.textPrimary,
          elevation: 0,
          title: Text(
            'Scheduled rides',
            style: AppTypography.h3(context.textPrimary),
          ),
          bottom: _unavailable
              ? null
              : TabBar(
                  indicatorColor: RidenColors.primaryBlue,
                  labelStyle: AppTypography.label(
                    context.textPrimary,
                  ).copyWith(fontWeight: FontWeight.w600),
                  unselectedLabelStyle: AppTypography.label(
                    context.textSecondary,
                  ),
                  labelColor: context.textPrimary,
                  unselectedLabelColor: context.textSecondary,
                  tabs: [
                    const Tab(text: 'Available'),
                    Tab(
                      text: mineCount == null || mineCount == 0
                          ? 'My pickups'
                          : 'My pickups ($mineCount)',
                    ),
                  ],
                ),
        ),
        body: SafeArea(
          top: false,
          child: _unavailable
              ? const ScheduledEmptyState(
                  key: ValueKey('scheduled-unavailable'),
                  icon: Icons.event_busy_rounded,
                  title: "Scheduled rides aren't available",
                  message: 'Check back later.',
                )
              : TabBarView(children: [_availableTab(), _mineTab()]),
        ),
      ),
    );
  }

  Widget _availableTab() {
    final rows = _board?.items ?? const <ScheduledRow>[];
    final now = _now;
    Widget list;
    if (_loadingAvailable && rows.isEmpty) {
      list = const Center(child: CircularProgressIndicator());
    } else if (_availableError != null && rows.isEmpty) {
      list = ScheduledEmptyState(
        icon: Icons.cloud_off_rounded,
        title: "Couldn't load rides",
        message: _availableError!,
      );
    } else if (rows.isEmpty) {
      list = const ScheduledEmptyState(
        key: ValueKey('scheduled-available-empty'),
        title: 'No scheduled rides this day',
        message: 'Try another day, or pull down to refresh.',
      );
    } else {
      list = ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 4, bottom: 24),
        itemCount: rows.length,
        itemBuilder: (_, i) => ScheduledRideCard(
          row: rows[i],
          mine: false,
          now: now,
          busy: _busy.contains(rows[i].rideId),
          actionEnabled: !_paused && !rows[i].reservedByMe,
          onAction: () => _reserve(rows[i]),
        ),
      );
    }
    return Column(
      children: [
        ScheduledStandingBanner(board: _board, now: now),
        const SizedBox(height: 12),
        ScheduledDayChips(
          days: _days,
          selected: _day,
          today: now,
          onSelected: _pickDay,
        ),
        const SizedBox(height: 12),
        Expanded(
          child: RefreshIndicator(onRefresh: _reloadAll, child: list),
        ),
      ],
    );
  }

  Widget _mineTab() {
    final rows = _mine ?? const <ScheduledRow>[];
    final now = _now;
    Widget list;
    if (_loadingMine && _mine == null) {
      list = const Center(child: CircularProgressIndicator());
    } else if (_mineError != null && rows.isEmpty) {
      list = ScheduledEmptyState(
        icon: Icons.cloud_off_rounded,
        title: "Couldn't load your pickups",
        message: _mineError!,
      );
    } else if (rows.isEmpty) {
      list = const ScheduledEmptyState(
        key: ValueKey('scheduled-mine-empty'),
        title: "You haven't reserved any pickups",
        message: 'Reserve one from Available.',
      );
    } else {
      final max = _board?.maxReservations;
      list = ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 12, bottom: 24),
        itemCount: rows.length + (max == null ? 0 : 1),
        itemBuilder: (context, i) {
          if (max != null && i == 0) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Text(
                '${rows.length} of $max pickups reserved',
                style: AppTypography.bodySmall(context.textSecondary),
              ),
            );
          }
          final row = rows[max == null ? i : i - 1];
          return ScheduledRideCard(
            row: row,
            mine: true,
            now: now,
            busy: _busy.contains(row.rideId),
            onAction: () => _release(row),
          );
        },
      );
    }
    return Column(
      children: [
        ScheduledStandingBanner(board: _board, now: now),
        Expanded(
          child: RefreshIndicator(onRefresh: _reloadAll, child: list),
        ),
      ],
    );
  }
}
