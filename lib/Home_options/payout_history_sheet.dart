import 'dart:convert';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:get/get.dart';
import 'package:flutter/material.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/models/payout.dart';
import 'package:riden_driver_app/utils/authed_http.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/glass_container.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';

class PayoutHistorySheet extends StatefulWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  final VoidCallback onActionPressed;
  final String currentActionText;
  final Function(String payoutId, String amount, String period, Color color) onPayoutPressed;
  final String title;
  final String? initialStatus;
  final bool lockStatusFilter;

  /// A held payout's "Fix Issue" button: the API's `action.type`.
  final void Function(String actionType)? onPayoutAction;

  const PayoutHistorySheet({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.onActionPressed,
    required this.currentActionText,
    required this.onPayoutPressed,
    this.title = 'Payout History',
    this.initialStatus,
    this.lockStatusFilter = false,
    this.onPayoutAction,
  });

  @override
  State<PayoutHistorySheet> createState() => _PayoutHistorySheetState();
}

class _PayoutHistorySheetState extends State<PayoutHistorySheet> {
  static const int _pageSize = 20;

  bool _loading = true;
  bool _loadingMore = false;
  List<Map<String, dynamic>> _payouts = [];
  int _total = 0;
  int _page = 1;

  /// Page 1 of the current filters failed: an error + retry, never the
  /// previous filter's payouts under the new chip.
  bool _failed = false;

  /// A later page failed: the list stays, with a retry at its end.
  bool _moreFailed = false;

  // The filters, sent as the endpoint's own query params.
  String _sort = 'latest_to_old';
  DateTimeRange? _range;
  String? _status;

  /// Bumped on every new filter, so a slow response for an old filter is
  /// dropped instead of overwriting the current list.
  int _epoch = 0;
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _status = widget.initialStatus;
    _scroll.addListener(_onScroll);
    _fetch();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool get _hasMore => _payouts.length < _total;

  List<Map<String, dynamic>> get _visiblePayouts {
    final status = widget.initialStatus;
    if (!widget.lockStatusFilter || status == null) return _payouts;
    return _payouts
        .where(
          (payout) =>
              payout['status']?.toString().toLowerCase() ==
              status.toLowerCase(),
        )
        .toList();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.extentAfter < 200 && !_moreFailed) _loadMore();
  }

  /// Page 1 for the current filters (replaces the list). The old list is
  /// cleared up front, so a failure can't leave it under the new filter.
  Future<void> _fetch() async {
    final epoch = ++_epoch;
    setState(() {
      _loading = true;
      _loadingMore = false;
      _failed = false;
      _moreFailed = false;
      _payouts = [];
      _total = 0;
      _page = 1;
    });
    final page = await _fetchPage(1);
    if (!mounted || epoch != _epoch) return;
    setState(() {
      if (page != null) {
        _payouts = page.items;
        _total = page.total;
      } else {
        _failed = true;
      }
      _loading = false;
    });
  }

  /// The next page, appended, when the driver nears the end of the list.
  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    final epoch = _epoch;
    final next = _page + 1;
    setState(() {
      _loadingMore = true;
      _moreFailed = false;
    });
    final page = await _fetchPage(next);
    if (!mounted || epoch != _epoch) return;
    setState(() {
      if (page != null) {
        _payouts = [..._payouts, ...page.items];
        _total = page.total;
        _page = next;
      } else {
        _moreFailed = true;
      }
      _loadingMore = false;
    });
  }

  Future<({List<Map<String, dynamic>> items, int total})?> _fetchPage(int page) async {
    try {
      final res = await authedGet(
        payoutHistoryUri(
          ApiConstants.driverPayoutsBaseUrl,
          sort: _sort,
          startDate: _range?.start,
          endDate: _range?.end,
          status: _status,
          page: page,
          limit: _pageSize,
        ),
        timeout: const Duration(seconds: 10),
      );
      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        final items = ((data is Map ? data['items'] : data) as List? ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        final total = data is Map ? (data['total'] as num?)?.toInt() : null;
        return (items: items, total: total ?? items.length);
      }
    } catch (_) {}
    return null;
  }

  void _setSort(String sort) {
    if (sort == _sort) return;
    _sort = sort;
    _fetch();
  }

  void _setStatus(String? status) {
    if (widget.lockStatusFilter) return;
    if (status == _status) return;
    _status = status;
    _fetch();
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 3),
      lastDate: DateTime(now.year + 1),
      initialDateRange: _range,
    );
    if (picked == null) return;
    _range = picked;
    _fetch();
  }

  void _clearRange() {
    if (_range == null) return;
    _range = null;
    _fetch();
  }

  String _rangeLabel(DateTimeRange r) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    String d(DateTime x) => '${months[x.month - 1]} ${x.day}';
    return '${d(r.start)} – ${d(r.end)}';
  }

  /// Item colour: the API's `accent`, else derived from status.
  Color _colorOf(Map<String, dynamic> p) {
    final argb = payoutAccentArgb(p['accent']?.toString());
    return argb != null ? Color(argb) : _payoutColorFor(p['status']?.toString() ?? '');
  }

  /// The backend doesn't send an accent colour for payout items, so it's
  /// derived from status the same way the design always distinguished them.
  Color _payoutColorFor(String status) {
    final s = status.toLowerCase();
    if (s.contains('paid')) return Colors.green;
    if (s.contains('hold')) return Colors.orange;
    return Colors.blue; // scheduled / default
  }

  Widget _buildRetry(String message, VoidCallback onRetry) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 12.h),
      child: Column(
        children: [
          Text(message,
              textAlign: TextAlign.center,
              style: AppTypography.bodyMedium(dark ? Colors.white70 : Colors.black87)),
          TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }

  String _humanizeStatus(String status) => status
      .split(RegExp('[_-]'))
      .where((w) => w.isNotEmpty)
      .map((w) => w[0].toUpperCase() + w.substring(1))
      .join(' ');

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
                      child: SingleChildScrollView(
                        controller: _scroll,
                        padding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 20.h),
                        child: Column(
                          children: [
                            Center(
                              child: Text(
                                widget.title,
                                style: AppTypography.h1(
                                  Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black,
                                ),
                              ),
                            ),
                            SizedBox(height: 30.h),

                            // Filter Controls
                            Row(
                              children: [
                                Expanded(
                                  child: _buildDropdownFilter(payoutSortLabels[_sort] ?? "Latest To Old"),
                                ),
                                SizedBox(width: 16.w),
                                Expanded(
                                  child: _buildCalendarFilter(_range == null ? "Choose Your Own" : _rangeLabel(_range!)),
                                ),
                              ],
                            ),
                            SizedBox(height: 12.h),
                            if (!widget.lockStatusFilter) ...[
                              _buildStatusChips(),
                              SizedBox(height: 24.h),
                            ],

                            // Payout List
                            if (_loading)
                              const Padding(
                                padding: EdgeInsets.all(24),
                                child: Center(child: CircularProgressIndicator()),
                              )
                            else if (_failed)
                              _buildRetry("Couldn't load your payouts.", _fetch)
                            else if (_payouts.isEmpty)
                              Padding(
                                padding: EdgeInsets.symmetric(vertical: 12.h),
                                child: Text(
                                  (_status == null && _range == null) ? "No payouts yet." : "No payouts match these filters.",
                                  style: AppTypography.bodyMedium(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white70 : Colors.black87),
                                ),
                              )
                            else
                              for (final p in _visiblePayouts)
                                _buildPayoutItem(
                                  // PayoutListItem's key is payout_id, not id.
                                  (p['payout_id'] ?? p['id'])?.toString() ?? '',
                                  p['status_badge']?.toString() ?? _humanizeStatus(p['status']?.toString() ?? ''),
                                  payoutMoney(p['amount'], p['currency']?.toString()),
                                  p['title']?.toString() ?? '',
                                  p['subtitle']?.toString() ?? '',
                                  _colorOf(p),
                                  action: PayoutAction.fromJson(p['action']),
                                ),
                            if (_moreFailed && !_loading)
                              _buildRetry("Couldn't load more payouts.", _loadMore),
                            if (_loadingMore)
                              const Padding(
                                padding: EdgeInsets.all(16),
                                child: Center(child: CircularProgressIndicator()),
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
      ],
    );
  }

  Widget _buildDropdownFilter(String text) {
    return PopupMenuButton<String>(
      key: const Key('payout_sort'),
      onSelected: _setSort,
      itemBuilder: (_) => [
        for (final e in payoutSortLabels.entries)
          CheckedPopupMenuItem<String>(
            value: e.key,
            checked: e.key == _sort,
            child: Text(e.value),
          ),
      ],
      child: GlassContainer(
      radius: 12,
      backgroundColor: Colors.white.withValues(alpha: 0.05),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTypography.bodySmall(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black))),
            Icon(Icons.arrow_drop_down, color: RidenColors.primaryBlue),
          ],
        ),
      ),
      ),
    );
  }

  Widget _buildCalendarFilter(String text) {
    return GestureDetector(
      key: const Key('payout_range'),
      behavior: HitTestBehavior.opaque,
      onTap: _pickRange,
      child: GlassContainer(
      radius: 12,
      backgroundColor: Colors.white.withValues(alpha: 0.05),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
        child: Row(
          children: [
            Icon(Icons.calendar_today_outlined, color: RidenColors.primaryBlue, size: 18.sp),
            SizedBox(width: 10.w),
            Expanded(child: Text(text, style: AppTypography.bodySmall(_range == null ? Colors.white54 : (Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black)), overflow: TextOverflow.ellipsis)),
            if (_range != null)
              GestureDetector(
                onTap: _clearRange,
                child: Icon(Icons.close_rounded, color: RidenColors.primaryBlue, size: 18.sp),
              ),
          ],
        ),
      ),
      ),
    );
  }

  /// Status filter (the endpoint's `status`); "All" sends none.
  Widget _buildStatusChips() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      key: const Key('payout-status-filters'),
      height: 32.h,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final e in payoutStatusLabels.entries)
            Padding(
              padding: EdgeInsets.only(right: 8.w),
              child: GestureDetector(
                onTap: () => _setStatus(e.key),
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 12.w),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: e.key == _status
                        ? RidenColors.primaryBlue.withValues(alpha: 0.2)
                        : Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(8.r),
                    border: Border.all(
                      color: e.key == _status
                          ? RidenColors.primaryBlue.withValues(alpha: 0.6)
                          : Colors.white.withValues(alpha: 0.1),
                    ),
                  ),
                  child: Text(
                    e.value,
                    style: AppTypography.label(
                      e.key == _status
                          ? RidenColors.primaryBlue
                          : (dark ? Colors.white70 : Colors.black87),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPayoutItem(String id, String status, String amount, String subtext, String period, Color statusColor, {PayoutAction? action}) {
    return Padding(
      padding: EdgeInsets.only(bottom: 12.h),
      child: GestureDetector(
        onTap: () => widget.onPayoutPressed(id, amount, period, statusColor),
        child: GlassContainer(
          radius: 16,
          backgroundColor: Colors.white.withValues(alpha: 0.05),
          child: Padding(
            padding: EdgeInsets.all(16.r),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.h),
                      decoration: BoxDecoration(color: statusColor.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(6.r), border: Border.all(color: statusColor.withValues(alpha: 0.5))),
                      child: Text(status, style: AppTypography.label(statusColor)),
                    ),
                    Text(amount, style: AppTypography.priceLarge(RidenColors.primaryBlue)),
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
                          Text(subtext, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTypography.bodyLarge(statusColor)),
                          Text(period, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTypography.caption(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white38 : Colors.black54)),
                        ],
                      ),
                    ),
                    Row(
                      children: [
                        // Held payout: the API's action ("Fix Issue" / "Add
                        // Bank" / "Contact Support") opens the right screen.
                        if (action != null) GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: widget.onPayoutAction == null
                              ? null
                              : () => widget.onPayoutAction!(action.type),
                          child: Padding(
                            padding: EdgeInsets.only(right: 8.w),
                            child: Text(action.label, style: AppTypography.label(statusColor)),
                          ),
                        ),
                        Container(
                          padding: EdgeInsets.all(6.r),
                          decoration: BoxDecoration(color: statusColor, borderRadius: BorderRadius.circular(6.r)),
                          child: Icon(Icons.chevron_right_rounded, color: Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black, size: 18.sp),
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
