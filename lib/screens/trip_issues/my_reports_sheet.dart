import 'package:flutter/material.dart';
import 'package:riden_driver_app/models/trip_issue.dart';
import 'package:riden_driver_app/services/trip_issue_push.dart';
import 'package:riden_driver_app/services/trip_issue_repository.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';

/// "My reports": the driver's trip-issue reports and where each one is
/// (`GET /trip-issues/mine`). Re-reads when a report update arrives.
class MyReportsSheet extends StatefulWidget {
  final TripIssueRepository? repository;

  static Future<void> show(
    BuildContext context, {
    TripIssueRepository? repository,
    VoidCallback? onDismiss,
  }) async {
    final returnedToPreviousSheet = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) =>
          TabletSheetWidth(child: MyReportsSheet(repository: repository)),
    );
    if (!context.mounted) return;
    if (returnedToPreviousSheet != true) onDismiss?.call();
  }

  const MyReportsSheet({super.key, this.repository});

  @override
  State<MyReportsSheet> createState() => _MyReportsSheetState();
}

class _MyReportsSheetState extends State<MyReportsSheet> {
  late final TripIssueRepository _repo =
      widget.repository ?? TripIssueRepository();
  List<TripIssue>? _items;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    TripIssuePush.changes.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    TripIssuePush.changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final items = await _repo.mine();
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? Colors.white : AppColors.textDark;
    final soft = dark ? RidenColors.textSecondary : AppColors.textLight;
    final items = _items;
    Widget body;
    if (_loading) {
      body = Padding(
        padding: EdgeInsets.symmetric(vertical: 32.h),
        child: const Center(child: CircularProgressIndicator()),
      );
    } else if (items == null) {
      body = _message("Couldn't load your reports. Try again later.", soft);
    } else if (items.isEmpty) {
      body = _message("You haven't reported any trips.", soft);
    } else {
      body = Column(
        children: [for (final issue in items) _row(issue, ink, soft, dark)],
      );
    }
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.8,
      ),
      decoration: BoxDecoration(
        color: context.sheetBackground,
        borderRadius: BorderRadius.vertical(top: Radius.circular(30.r)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 20.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RidenDragHandle(
                key: const Key('my-reports-drag-handle'),
                onDismiss: () => Navigator.of(context).pop(),
              ),
              Row(
                children: [
                  IconButton(
                    key: const Key('my-reports-back'),
                    tooltip: 'Back to Support',
                    onPressed: () => Navigator.of(context).pop(true),
                    icon: Icon(Icons.arrow_back, color: ink),
                  ),
                  Expanded(
                    child: Center(
                      child: Text('My reports', style: AppTypography.h2(ink)),
                    ),
                  ),
                  const SizedBox(width: 48),
                ],
              ),
              SizedBox(height: 12.h),
              body,
            ],
          ),
        ),
      ),
    );
  }

  Widget _message(String text, Color soft) => Padding(
    padding: EdgeInsets.symmetric(vertical: 28.h),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: AppTypography.bodyMedium(soft),
    ),
  );

  Widget _row(TripIssue issue, Color ink, Color soft, bool dark) {
    final color = issue.isResolved
        ? RidenColors.successGreen
        : issue.status == 'acknowledged'
        ? RidenColors.accentCyan
        : RidenColors.warningGold;
    final when = issue.createdAt?.toLocal();
    final date = when == null
        ? ''
        : '${when.year}-${when.month.toString().padLeft(2, '0')}-'
              '${when.day.toString().padLeft(2, '0')}';
    return Container(
      margin: EdgeInsets.only(bottom: 10.h),
      padding: EdgeInsets.all(14.r),
      decoration: BoxDecoration(
        color: dark
            ? RidenColors.containerGray.withValues(alpha: 0.4)
            : const Color(0xFFF3F5F9),
        borderRadius: BorderRadius.circular(16.r),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  issue.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.label(
                    ink,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 3.h),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8.r),
                ),
                child: Text(
                  issue.statusLabel,
                  style: AppTypography.caption(
                    color,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          SizedBox(height: 4.h),
          Text(
            [
              issue.issueNumber,
              date,
            ].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
            style: AppTypography.caption(soft),
          ),
          if ((issue.resolutionMessage ?? '').isNotEmpty) ...[
            SizedBox(height: 6.h),
            Text(issue.resolutionMessage!, style: AppTypography.bodySmall(ink)),
          ],
        ],
      ),
    );
  }
}
