import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:riden_driver_app/models/earnings_record.dart';
import 'package:riden_driver_app/services/earnings_records_repository.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/money_format.dart';

/// Where "View ticket" goes: the Complaints detail sheet on Home. Registered
/// by HomeScreen while it is on screen; null otherwise (the button hides).
class EarningsRecordsNav {
  const EarningsRecordsNav._();

  static void Function(String complaintId)? openTicket;
}

Color _fg(BuildContext c) => c.textPrimary;
Color _muted(BuildContext c) => c.textSecondary;
Color _moneyColor(BuildContext c) =>
    RidenColors.money(Theme.of(c).brightness == Brightness.dark);

/// "Trip records & statements" on the Earnings sheet. Probes the records
/// endpoint once: an older server (404) or a failure shows nothing, so the
/// Earnings sheet stays exactly as it was.
class EarningsRecordsEntry extends StatefulWidget {
  const EarningsRecordsEntry({super.key, this.repo});

  final EarningsRecordsRepository? repo;

  @override
  State<EarningsRecordsEntry> createState() => _EarningsRecordsEntryState();
}

class _EarningsRecordsEntryState extends State<EarningsRecordsEntry> {
  late final EarningsRecordsRepository _repo = widget.repo ?? EarningsRecordsRepository();
  bool _available = false;

  @override
  void initState() {
    super.initState();
    _repo.records(limit: 1).then((r) {
      if (mounted && r.status == RecordsStatus.ok) setState(() => _available = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_available) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Material(
        color: RidenColors.primaryBlue.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => EarningsRecordsScreen.open(repo: _repo),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                const Icon(Icons.receipt_long_outlined, color: RidenColors.primaryBlue),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Trip records & statements',
                          style: AppTypography.label(_fg(context))),
                      Text('Earnings, tips and adjustments for each trip',
                          style: AppTypography.caption(_muted(context))),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: _muted(context)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Trip records (last 30 days) and the weekly / monthly statement.
class EarningsRecordsScreen extends StatefulWidget {
  const EarningsRecordsScreen({
    super.key,
    this.repo,
    this.clock = DateTime.now,
    this.initialTab = 0,
    this.initialAnchor,
  });

  final EarningsRecordsRepository? repo;
  final DateTime Function() clock;

  /// 0 = trips (default), 1 = week, 2 = month.
  final int initialTab;

  /// Which week / month the statement tab starts on; null = the current one.
  final DateTime? initialAnchor;

  static Future<void> open({
    EarningsRecordsRepository? repo,
    int initialTab = 0,
    DateTime? initialAnchor,
  }) =>
      Get.to<void>(
        () => EarningsRecordsScreen(
          repo: repo,
          initialTab: initialTab,
          initialAnchor: initialAnchor,
        ),
      ) ??
      Future.value();

  @override
  State<EarningsRecordsScreen> createState() => _EarningsRecordsScreenState();
}

class _EarningsRecordsScreenState extends State<EarningsRecordsScreen> {
  late final EarningsRecordsRepository _repo = widget.repo ?? EarningsRecordsRepository();

  /// 0 = trips, 1 = week, 2 = month.
  int _tab = 0;
  DateTime? _anchor; // which week / month; null = current

  /// Trips tab: the first page's result (status), then every page loaded
  /// so far in [_items]. More pages load as the list nears its end.
  RecordsResult<EarningsRecordPage>? _records;
  final List<EarningsRecord> _items = [];
  int _page = 1;
  bool _hasMore = false;
  bool _loadingMore = false;
  bool _moreFailed = false;
  static const _pageSize = 50;

  RecordsResult<EarningsStatement>? _statement;
  bool _loading = true;
  int _epoch = 0;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 2);
    _anchor = _tab == 0 ? null : widget.initialAnchor;
    _load();
    EarningsRecordsRepository.changes.addListener(_load);
  }

  @override
  void dispose() {
    EarningsRecordsRepository.changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final epoch = ++_epoch;
    setState(() => _loading = true);
    if (_tab == 0) {
      final r = await _repo.records(page: 1, limit: _pageSize);
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _records = r;
        _items
          ..clear()
          ..addAll(r.data?.items ?? const []);
        _page = 1;
        _hasMore = r.status == RecordsStatus.ok && r.data!.hasMore;
        _loadingMore = false;
        _moreFailed = false;
        _loading = false;
      });
    } else {
      final s = await _repo.statement(_tab == 1 ? 'week' : 'month', date: _anchor);
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _statement = s;
        _loading = false;
      });
    }
  }

  /// The next page of trip records, appended to [_items]. A reload (tab
  /// change, refresh) bumps [_epoch] and drops a page still in flight.
  Future<void> _loadMore() async {
    if (_tab != 0 || _loading || _loadingMore || !_hasMore) return;
    final epoch = _epoch;
    setState(() {
      _loadingMore = true;
      _moreFailed = false;
    });
    final r = await _repo.records(page: _page + 1, limit: _pageSize);
    if (!mounted || epoch != _epoch) return;
    setState(() {
      _loadingMore = false;
      if (r.status != RecordsStatus.ok) {
        _moreFailed = true;
        return;
      }
      final page = r.data!;
      final seen = {for (final e in _items) e.rideId};
      _items.addAll(page.items.where((e) => seen.add(e.rideId)));
      _page = page.page;
      _hasMore = page.hasMore && page.items.isNotEmpty;
    });
  }

  void _select(int tab) {
    if (tab == _tab) return;
    _tab = tab;
    _anchor = null;
    _load();
  }

  void _shift(int dir) {
    final base = _anchor ?? widget.clock();
    // Calendar days, not 168 h: a week that crosses a DST change is 167 or
    // 169 hours long, and Duration(days: 7) would land in the wrong week.
    _anchor = _tab == 1
        ? DateTime(base.year, base.month, base.day + 7 * dir)
        : DateTime(base.year, base.month + dir, 1);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Trip records', style: AppTypography.h3(_fg(context))),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: SegmentedButton<int>(
              style: ButtonStyle(
                backgroundColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.selected)
                      ? RidenColors.primaryBlue
                      : context.sheetBackground,
                ),
                foregroundColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.selected)
                      ? Colors.white
                      : context.textSecondary,
                ),
                side: WidgetStateProperty.resolveWith(
                  (states) => BorderSide(
                    color: states.contains(WidgetState.selected)
                        ? RidenColors.primaryBlue
                        : _muted(context).withValues(alpha: 0.3),
                  ),
                ),
              ),
              segments: const [
                ButtonSegment(value: 0, label: Text('Trips')),
                ButtonSegment(value: 1, label: Text('Week')),
                ButtonSegment(value: 2, label: Text('Month')),
              ],
              selected: {_tab},
              showSelectedIcon: false,
              onSelectionChanged: (s) => _select(s.first),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : (_tab == 0 ? _recordsBody() : _statementBody()),
          ),
        ],
      ),
    );
  }

  Widget _message(String text, {bool retry = false}) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(text,
                textAlign: TextAlign.center,
                style: AppTypography.bodyMedium(_muted(context))),
            if (retry) TextButton(onPressed: _load, child: const Text('Try again')),
          ]),
        ),
      );

  Widget _recordsBody() {
    final r = _records;
    if (r == null || r.status == RecordsStatus.failed) {
      return _message("Couldn't load your trip records.", retry: true);
    }
    if (r.status == RecordsStatus.unsupported) {
      return _message('Trip records are not available yet.');
    }
    final items = _items;
    if (items.isEmpty) return _message('No trips in the last 30 days.');
    final footer = _hasMore || _moreFailed;
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.extentAfter < 600) _loadMore();
        return false;
      },
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        itemCount: items.length + (footer ? 1 : 0),
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (_, i) {
          if (i < items.length) return EarningsRecordRow(record: items[i], repo: _repo);
          return _moreFooter();
        },
      ),
    );
  }

  /// The end of the trips list while more pages exist: a spinner (and the
  /// load itself, for a list too short to scroll), or a retry after a
  /// failed page.
  Widget _moreFooter() {
    if (_moreFailed) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(children: [
          Text("Couldn't load more trips.",
              style: AppTypography.caption(_muted(context))),
          TextButton(onPressed: _loadMore, child: const Text('Try again')),
        ]),
      );
    }
    if (!_loadingMore) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadMore();
      });
    }
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 16),
      child: Center(
        child: SizedBox(
            width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)),
      ),
    );
  }

  Widget _statementBody() {
    final r = _statement;
    if (r == null || r.status == RecordsStatus.failed) {
      return _message("Couldn't load your statement.", retry: true);
    }
    if (r.status == RecordsStatus.unsupported) {
      return _message('Statements are not available yet.');
    }
    final s = r.data!;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Previous',
              onPressed: () => _shift(-1),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Expanded(
              child: Text(statementRangeLabel(s),
                  textAlign: TextAlign.center,
                  style: AppTypography.bodyMedium(_fg(context))),
            ),
            IconButton(
              tooltip: 'Next',
              onPressed: () => _shift(1),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
        EarningsStatementSummary(statement: s),
        const SizedBox(height: 12),
        if (s.records.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text('No trips in this period.',
                style: AppTypography.bodyMedium(_muted(context))),
          )
        else
          for (final rec in s.records) EarningsRecordRow(record: rec, repo: _repo),
      ],
    );
  }
}

/// "6 Oct – 12 Oct 2026" / "October 2026".
String statementRangeLabel(EarningsStatement s) {
  final start = s.periodStart, end = s.periodEnd;
  if (start == null) return s.period == 'month' ? 'This month' : 'This week';
  if (s.period == 'month') return DateFormat('MMMM yyyy').format(start);
  if (end == null) return DateFormat('d MMM yyyy').format(start);
  return '${DateFormat('d MMM').format(start)} – ${DateFormat('d MMM yyyy').format(end)}';
}

/// The statement's totals: your earnings, tips, adjustments, total earned
/// and anything on hold. Never the rider's price.
class EarningsStatementSummary extends StatelessWidget {
  const EarningsStatementSummary({super.key, required this.statement});

  final EarningsStatement statement;

  @override
  Widget build(BuildContext context) {
    final s = statement;
    Widget row(String l, String v, {bool strong = false, bool money = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            Expanded(
                child: Text(l,
                    style: strong
                        ? AppTypography.label(_fg(context))
                        : AppTypography.bodyMedium(_muted(context)))),
            Text(v,
                style: strong
                    ? AppTypography.priceMedium(_moneyColor(context))
                    : AppTypography.bodyMedium(
                        money ? _moneyColor(context) : _fg(context),
                      )),
          ]),
        );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _muted(context).withValues(alpha: 0.25)),
      ),
      child: Column(children: [
        row('Trips', '${s.trips}'),
        if (s.cancellationCompensations > 0)
          row('Cancellation compensations', '${s.cancellationCompensations}'),
        row('Your earnings', s.money(s.driverEarning), money: true),
        row('Tips', s.money(s.tips), money: true),
        if (s.adjustments.abs() >= 0.005)
          row('Adjustments', signedMoney(s.adjustments, s.currency), money: true),
        const Divider(),
        row('Total earned', s.money(s.totalEarned), strong: true),
        if (s.onHold >= 0.005)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
                '${s.money(s.onHold)} is on hold while a dispute is open. '
                "It's paid once the dispute is settled.",
                style: AppTypography.caption(RidenColors.warningGold)),
          ),
      ]),
    );
  }
}

/// "+C$4.00" / "-C$3.20".
String signedMoney(double v, String? currency) => formatSignedMoney(v, currency);

/// One ride in a list: date, kind, total earned; taps through to the record.
class EarningsRecordRow extends StatelessWidget {
  const EarningsRecordRow({super.key, required this.record, this.repo});

  final EarningsRecord record;
  final EarningsRecordsRepository? repo;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final when = r.settledAt != null ? DateFormat('EEE d MMM, h:mm a').format(r.settledAt!) : '';
    final sub = [
      r.kindLabel,
      if (r.tip > 0) 'tip ${r.money(r.tip)}',
      if (r.adjustmentsTotal.abs() >= 0.005) 'adjusted',
      if (r.onHold) 'on hold',
    ].join(' · ');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      onTap: () => EarningsRecordDetailScreen.open(r.rideId, repo: repo),
      title: Text(when.isEmpty ? r.kindLabel : when, style: AppTypography.label(_fg(context))),
      subtitle: Text(sub, style: AppTypography.caption(_muted(context))),
      trailing: Text(
        r.money(r.totalEarned),
        style: AppTypography.priceMedium(_moneyColor(context)),
      ),
    );
  }
}

/// One ride's record: your earnings, tip, each adjustment in plain words
/// (with a Dispute button while its window is open), total earned.
class EarningsRecordDetailScreen extends StatefulWidget {
  const EarningsRecordDetailScreen({
    super.key,
    required this.rideId,
    this.repo,
    this.clock = DateTime.now,
  });

  final String rideId;
  final EarningsRecordsRepository? repo;
  final DateTime Function() clock;

  static Future<void> open(String rideId, {EarningsRecordsRepository? repo}) =>
      Get.to<void>(() => EarningsRecordDetailScreen(rideId: rideId, repo: repo),
          preventDuplicates: false) ??
      Future.value();

  @override
  State<EarningsRecordDetailScreen> createState() => _EarningsRecordDetailScreenState();
}

class _EarningsRecordDetailScreenState extends State<EarningsRecordDetailScreen> {
  late final EarningsRecordsRepository _repo = widget.repo ?? EarningsRecordsRepository();
  RecordsResult<EarningsRecord>? _result;

  @override
  void initState() {
    super.initState();
    _load();
    EarningsRecordsRepository.changes.addListener(_load);
  }

  @override
  void dispose() {
    EarningsRecordsRepository.changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final r = await _repo.record(widget.rideId);
    if (mounted) setState(() => _result = r);
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    Widget body;
    if (r == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (r.status != RecordsStatus.ok) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(
                r.status == RecordsStatus.unsupported
                    ? "This trip's record isn't available."
                    : "Couldn't load this trip's record.",
                textAlign: TextAlign.center,
                style: AppTypography.bodyMedium(_muted(context))),
            if (r.status == RecordsStatus.failed)
              TextButton(onPressed: _load, child: const Text('Try again')),
          ]),
        ),
      );
    } else {
      body = _details(r.data!);
    }
    return Scaffold(
      appBar: AppBar(title: Text('Trip record', style: AppTypography.h3(_fg(context)))),
      body: body,
    );
  }

  Widget _details(EarningsRecord rec) {
    Widget row(String l, String v, {bool strong = false, bool money = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Expanded(
                child: Text(l,
                    style: strong
                        ? AppTypography.label(_fg(context))
                        : AppTypography.bodyMedium(_muted(context)))),
            Text(v,
                style: strong
                    ? AppTypography.priceLarge(_moneyColor(context))
                    : AppTypography.bodyMedium(
                        money ? _moneyColor(context) : _fg(context),
                      )),
          ]),
        );
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Text(rec.kindLabel, style: AppTypography.h3(_fg(context))),
        if (rec.settledAt != null)
          Text(DateFormat('EEEE d MMMM yyyy, h:mm a').format(rec.settledAt!),
              style: AppTypography.bodySmall(_muted(context))),
        const SizedBox(height: 16),
        row(rec.isCancellation ? 'Compensation' : 'Your earnings',
            rec.money(rec.driverEarning),
            money: true),
        row('Tip', rec.money(rec.tip), money: true),
        if (rec.adjustmentsTotal.abs() >= 0.005)
          row('Adjustments', signedMoney(rec.adjustmentsTotal, rec.currency),
              money: true),
        const Divider(),
        row('Total earned', rec.money(rec.totalEarned), strong: true),
        if (rec.onHold)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
                "This trip is on hold on your weekly payout while a dispute is open. "
                "It's paid once the dispute is settled.",
                style: AppTypography.caption(RidenColors.warningGold)),
          ),
        if (rec.adjustments.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text('ADJUSTMENTS',
              style: AppTypography.caption(_muted(context))
                  .copyWith(letterSpacing: 0.8, fontWeight: FontWeight.w600)),
          EarningsAdjustmentsSection(
            adjustments: rec.adjustments,
            clock: widget.clock,
            onDispute: (a, m) async {
              final res = await _repo.dispute(
                  a.rideId.isNotEmpty ? a.rideId : rec.rideId, a.adjustmentId,
                  message: m);
              if (res.outcome != DisputeOutcome.failed) unawaited(_load());
              return res;
            },
            onOpenTicket: EarningsRecordsNav.openTicket == null
                ? null
                : (id) {
                    final open = EarningsRecordsNav.openTicket;
                    // Back to Home, where the complaint sheet lives.
                    Navigator.of(context).popUntil((route) => route.isFirst);
                    open?.call(id);
                  },
          ),
        ],
      ],
    );
  }
}

/// The adjustments on one ride, each in plain words, with Dispute → confirm
/// → POST → "We've opened a ticket" (+ View ticket) while the window is open.
class EarningsAdjustmentsSection extends StatefulWidget {
  const EarningsAdjustmentsSection({
    super.key,
    required this.adjustments,
    required this.onDispute,
    this.onOpenTicket,
    this.clock = DateTime.now,
  });

  final List<EarningsAdjustment> adjustments;
  final Future<DisputeResult> Function(EarningsAdjustment adj, String? message) onDispute;

  /// Null hides "View ticket" (no Home screen to open it on).
  final void Function(String complaintId)? onOpenTicket;
  final DateTime Function() clock;

  @override
  State<EarningsAdjustmentsSection> createState() => _EarningsAdjustmentsSectionState();
}

class _EarningsAdjustmentsSectionState extends State<EarningsAdjustmentsSection> {
  late List<EarningsAdjustment> _items = widget.adjustments;
  final Set<String> _closed = {};
  String? _busy;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant EarningsAdjustmentsSection old) {
    super.didUpdateWidget(old);
    if (!identical(old.adjustments, widget.adjustments)) _items = widget.adjustments;
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _replace(EarningsAdjustment a) => setState(() {
        _items = [for (final x in _items) x.adjustmentId == a.adjustmentId ? a : x];
      });

  Future<void> _dispute(EarningsAdjustment adj) async {
    final message = await showDialog<String>(
      context: context,
      builder: (_) => EarningsDisputeDialog(description: adj.description),
    );
    if (message == null || !mounted) return;
    setState(() => _busy = adj.adjustmentId);
    final result = await widget.onDispute(adj, message);
    if (!mounted) return;
    setState(() => _busy = null);
    switch (result.outcome) {
      case DisputeOutcome.opened:
        _replace(adj.withDispute(adj.dispute.opened(
            complaintId: result.complaintId, complaintNumber: result.complaintNumber)));
      case DisputeOutcome.alreadyDisputed:
        _replace(adj.withDispute(adj.dispute.opened()));
      case DisputeOutcome.windowClosed:
        setState(() => _closed.add(adj.adjustmentId));
      case DisputeOutcome.notFound:
      case DisputeOutcome.failed:
        break;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(result.outcome == DisputeOutcome.opened
            ? "We've opened a ticket"
            : result.outcome == DisputeOutcome.failed
                ? 'Something went wrong'
                : 'Dispute not opened'),
        content: Text(result.message),
        actions: [
          if (result.outcome == DisputeOutcome.opened &&
              result.complaintId != null &&
              widget.onOpenTicket != null)
            TextButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                widget.onOpenTicket!(result.complaintId!);
              },
              child: const Text('View ticket'),
            ),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('OK')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.clock();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final a in _items) _tile(a, now)],
    );
  }

  Widget _tile(EarningsAdjustment a, DateTime now) {
    final left = _closed.contains(a.adjustmentId) ? null : a.timeLeft(now);
    final d = a.dispute;
    final status = switch (d.status) {
      'open' => 'Dispute open${d.complaintNumber != null ? ' · ticket ${d.complaintNumber}' : ''}',
      'resolved' => 'Dispute resolved',
      'rejected' => 'Dispute reviewed — not upheld',
      _ => null,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(a.description,
              style: AppTypography.label(_fg(context))),
          Text(a.payoutNote, style: AppTypography.caption(_muted(context))),
          if (status != null)
            Row(children: [
              Expanded(
                child: Text(status,
                    style: AppTypography.caption(_muted(context))
                        .copyWith(fontWeight: FontWeight.w600)),
              ),
              if (d.complaintId != null && widget.onOpenTicket != null)
                TextButton(
                  onPressed: () => widget.onOpenTicket!(d.complaintId!),
                  child: const Text('View ticket'),
                ),
            ])
          else if (left != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(children: [
                Expanded(
                  child: Text("Doesn't look right? ${disputeCountdown(left)} to dispute.",
                      style: AppTypography.caption(_muted(context))),
                ),
                OutlinedButton(
                  onPressed: _busy == null ? () => _dispute(a) : null,
                  child: _busy == a.adjustmentId
                      ? const SizedBox(
                          width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Dispute'),
                ),
              ]),
            )
          else if (d.isNone && d.windowEndsAt != null)
            Text('Dispute window closed', style: AppTypography.caption(_muted(context))),
        ],
      ),
    );
  }
}

/// "Dispute this adjustment?" with an optional message; pops the message
/// (possibly empty) on confirm, null on cancel.
class EarningsDisputeDialog extends StatefulWidget {
  const EarningsDisputeDialog({super.key, required this.description});

  final String description;

  @override
  State<EarningsDisputeDialog> createState() => _EarningsDisputeDialogState();
}

class _EarningsDisputeDialogState extends State<EarningsDisputeDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Dispute this adjustment?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("${widget.description}. We'll open a support ticket with the details "
                "filled in, and hold this trip on your payout until it's settled."),
            const SizedBox(height: 12),
            TextField(
              key: const Key('dispute-message'),
              controller: _controller,
              maxLength: 2000,
              maxLines: 3,
              minLines: 1,
              decoration: const InputDecoration(hintText: 'Tell us what looks wrong (optional)'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.of(context).pop(_controller.text),
            child: const Text('Open dispute')),
      ],
    );
  }
}
