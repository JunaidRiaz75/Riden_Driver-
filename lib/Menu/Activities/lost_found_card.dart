import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:riden_driver_app/chat/call_sheet.dart';
import 'package:riden_driver_app/chat/chat_sheet.dart';
import 'package:riden_driver_app/services/lost_found_service.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:riden_driver_app/widgets/glass_container.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/widgets/riden_submit_button.dart';

/// Lost & found on a past trip, driver side: "Found something?" until the
/// driver reports, then where the case stands — in review, connected
/// (message / call the passenger right here), returned or closed with
/// support's reason. Renders nothing for a trip that can't be reported and
/// has no case.
class LostFoundCard extends StatefulWidget {
  const LostFoundCard({
    super.key,
    required this.rideId,
    required this.passengerName,
  });

  final String rideId;
  final String passengerName;

  @override
  State<LostFoundCard> createState() => _LostFoundCardState();
}

class _LostFoundCardState extends State<LostFoundCard> {
  static const Color _blue = RidenColors.primaryBlue;
  static const Color _green = RidenColors.successGreen;
  static const Color _gold = Color(0xFFF5A623);
  final _svc = LostFoundService();
  LostFoundTrip? _trip;
  StreamSubscription<int>? _sub;
  Timer? _tick;

  String get _first {
    final n = widget.passengerName.trim();
    return n.isEmpty ? 'the passenger' : n.split(' ').first;
  }

  String get _full =>
      widget.passengerName.trim().isEmpty ? 'Passenger' : widget.passengerName;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = LostFoundService.changes.listen((_) => _load());
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_trip?.kase?.isActive ?? false) _load();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (widget.rideId.isEmpty) return;
    try {
      final t = await _svc.forTrip(widget.rideId);
      if (mounted) setState(() => _trip = t);
    } catch (_) {
      // Offline, or an API without lost & found yet: keep what we showed.
    }
  }

  Future<void> _report({bool more = false}) async {
    final kase = await showModalBottomSheet<LostFoundCase>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => TabletSheetWidth(
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: _FoundItemSheet(
            rideId: widget.rideId,
            passengerFirstName: _first,
            addingMore: more,
          ),
        ),
      ),
    );
    if (kase != null) _load();
  }

  void _openChat(LostFoundCase c) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(ctx).viewInsets.bottom,
        ),
        child: ChatSheet(
          rideId: widget.rideId,
          passengerName: _full,
          onCallPressed: () {
            Navigator.pop(ctx);
            _openCall();
          },
          onBackPressed: () => Navigator.pop(ctx),
        ),
      ),
    );
  }

  void _openCall() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (ctx) => CallSheet(
        rideId: widget.rideId,
        passengerName: _full,
        onEndCall: () => Navigator.pop(ctx),
        onBackPressed: () => Navigator.pop(ctx),
        swipeDismissible: false,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _trip;
    if (t == null) return const SizedBox.shrink();
    final c = t.kase;
    if (c == null) {
      return t.canReport ? _prompt(context) : const SizedBox.shrink();
    }
    return _status(context, c);
  }

  Widget _icon(IconData i, Color c) => Container(
    padding: EdgeInsets.all(8.r),
    decoration: BoxDecoration(
      color: c.withValues(alpha: 0.16),
      shape: BoxShape.circle,
    ),
    child: Icon(i, color: c, size: 20.sp),
  );

  Widget _prompt(BuildContext context) {
    return GestureDetector(
      onTap: _report,
      child: GlassContainer(
        radius: 16.r,
        backgroundColor: RidenColors.containerGray.withValues(alpha: 0.4),
        child: Padding(
          padding: EdgeInsets.all(14.r),
          child: Row(
            children: [
              _icon(Icons.backpack_outlined, RidenColors.accentCyan),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Found something in your car?',
                      style: AppTypography.label(
                        context.textPrimary,
                      ).copyWith(fontWeight: FontWeight.w600),
                    ),
                    SizedBox(height: 2.h),
                    Text(
                      'Report it and we\'ll get it back to $_first.',
                      style: AppTypography.caption(context.textSecondary),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                color: context.textSecondary,
                size: 20.sp,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _status(BuildContext context, LostFoundCase c) {
    final (
      IconData icon,
      Color color,
      String chip,
      String title,
      String body,
    ) = switch (c.status) {
      'connected' when c.chatOpen => (
        Icons.forum_outlined,
        RidenColors.accentCyan,
        'Connected',
        'You\'re connected with $_first',
        'Message or call to arrange the return. Open until ${_when(c.connectedUntil)}. '
            'Your number stays private.',
      ),
      'connected' => (
        Icons.forum_outlined,
        context.textSecondary,
        'Chat closed',
        'Found item report',
        'The chat with $_first has closed. Riden support will follow up if anything else is needed.',
      ),
      'returned' => (
        Icons.check_circle_outline,
        _green,
        'Returned',
        'Item returned',
        'Thanks for getting it back to $_first. This case is closed.',
      ),
      'rejected' || 'closed' => (
        Icons.info_outline,
        context.textSecondary,
        'Closed',
        'Found item report',
        (c.note?.trim().isNotEmpty ?? false)
            ? c.note!.trim()
            : 'Riden support closed this case.',
      ),
      _ => (
        Icons.hourglass_top_rounded,
        _gold,
        'In review',
        'Found item report sent',
        c.otherPartyReported
            ? '$_first reported losing something on this trip too. Riden support is '
                  'matching the two and will connect you here.'
            : 'Riden support is checking with $_first. If it\'s theirs, you\'ll be able '
                  'to message or call them right here. Keep the item safe until then.',
      ),
    };
    final mine = c.myMessages.isNotEmpty ? c.myMessages.last : '';
    return GlassContainer(
      radius: 16.r,
      backgroundColor: RidenColors.containerGray.withValues(alpha: 0.4),
      child: Padding(
        padding: EdgeInsets.all(14.r),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _icon(icon, color),
                SizedBox(width: 12.w),
                Expanded(
                  child: Text(
                    title,
                    style: AppTypography.label(
                      context.textPrimary,
                    ).copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 9.w, vertical: 4.h),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8.r),
                  ),
                  child: Text(
                    chip,
                    style: AppTypography.caption(
                      color,
                    ).copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            SizedBox(height: 10.h),
            Text(
              body,
              style: AppTypography.caption(
                context.textSecondary,
              ).copyWith(height: 1.4),
            ),
            if (mine.isNotEmpty) ...[
              SizedBox(height: 10.h),
              Container(
                width: double.infinity,
                padding: EdgeInsets.all(10.r),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(10.r),
                ),
                child: Text(
                  '“$mine”',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.caption(context.textPrimary),
                ),
              ),
            ],
            if (c.status == 'connected' && c.chatOpen) ...[
              SizedBox(height: 12.h),
              Row(
                children: [
                  Expanded(
                    child: _action(
                      context,
                      Icons.chat_bubble_outline,
                      'Message',
                      () => _openChat(c),
                    ),
                  ),
                  SizedBox(width: 10.w),
                  Expanded(
                    child: _action(
                      context,
                      Icons.phone_outlined,
                      'Call',
                      _openCall,
                    ),
                  ),
                ],
              ),
            ],
            SizedBox(height: 10.h),
            Row(
              children: [
                Text(
                  c.caseNumber,
                  style: AppTypography.caption(RidenColors.textHint),
                ),
                const Spacer(),
                if (c.canAddReport && c.status == 'open')
                  GestureDetector(
                    onTap: () => _report(more: true),
                    child: Text(
                      'Add more detail',
                      style: AppTypography.caption(
                        RidenColors.accentCyan,
                      ).copyWith(fontWeight: FontWeight.w600),
                    ),
                  )
                // A closed case doesn't end it: they can report again.
                else if (!c.isActive && (_trip?.canReport ?? false))
                  GestureDetector(
                    onTap: _report,
                    child: Text(
                      'Report again',
                      style: AppTypography.caption(
                        RidenColors.accentCyan,
                      ).copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _action(
    BuildContext context,
    IconData icon,
    String label,
    VoidCallback onTap,
  ) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 12.h),
        decoration: BoxDecoration(
          color: _blue.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(12.r),
          border: Border.all(color: _blue.withValues(alpha: 0.55)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18.sp, color: Colors.white),
            SizedBox(width: 8.w),
            Text(
              label,
              style: AppTypography.label(
                Colors.white,
              ).copyWith(fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }

  /// "Thu 1 Oct, 9:02 PM" — no intl dependency in this app.
  static String _when(DateTime? d) {
    if (d == null) return 'support closes it';
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final m = d.minute.toString().padLeft(2, '0');
    return '${days[d.weekday - 1]} ${d.day} ${months[d.month - 1]}, $h:$m ${d.hour < 12 ? 'AM' : 'PM'}';
  }
}

/// "Report a found item": what it is plus an optional photo.
class _FoundItemSheet extends StatefulWidget {
  const _FoundItemSheet({
    required this.rideId,
    required this.passengerFirstName,
    required this.addingMore,
  });

  final String rideId;
  final String passengerFirstName;
  final bool addingMore;

  @override
  State<_FoundItemSheet> createState() => _FoundItemSheetState();
}

class _FoundItemSheetState extends State<_FoundItemSheet> {
  static const _min = 5, _max = 1000;
  final _svc = LostFoundService();
  final _text = TextEditingController();
  File? _photo;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    XFile? x;
    try {
      x = await ImagePicker().pickImage(
        source: ImageSource.camera,
        maxWidth: 1600,
        imageQuality: 80,
      );
    } catch (_) {
      // No camera (or access denied): pick an existing photo instead.
      try {
        x = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 1600,
          imageQuality: 80,
        );
      } catch (_) {
        RidenSnackbar.error(
          title: 'Photo unavailable',
          message: 'Allow camera or photo access to attach a picture.',
        );
      }
    }
    if (x != null && mounted) setState(() => _photo = File(x!.path));
  }

  Future<void> _submit() async {
    final msg = _text.text.trim();
    if (msg.length < _min || _sending) return;
    setState(() => _sending = true);
    try {
      var kase = await _svc.report(widget.rideId, msg);
      if (_photo != null) {
        try {
          kase = await _svc.addPhoto(widget.rideId, _photo!);
        } catch (_) {
          RidenSnackbar.warning(
            title: 'Report sent without the photo',
            message:
                'The photo didn\'t upload, but support has your description.',
          );
        }
      }
      if (!mounted) return;
      Navigator.pop(context, kase);
      RidenSnackbar.success(
        title: 'Report sent',
        message: 'Riden support will review it and get back to you.',
      );
    } catch (e) {
      if (mounted) setState(() => _sending = false);
      RidenSnackbar.error(
        title: 'Couldn\'t send report',
        message: e.toString(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final len = _text.text.trim().length;
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.9,
      ),
      decoration: BoxDecoration(
        color: context.sheetBackground,
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(30.r),
          topRight: Radius.circular(30.r),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Sibling of the scroll view, not inside it — see the matching
          // fix note in riden_drag_handle.dart's other callers this pass.
          RidenDragHandle(onDismiss: () => Navigator.pop(context)),
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                20.w,
                0,
                20.w,
                20.h + MediaQuery.of(context).padding.bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: 10.h),
                  Center(
                    child: Container(
                      padding: EdgeInsets.all(14.r),
                      decoration: BoxDecoration(
                        color: RidenColors.accentCyan.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.backpack_outlined,
                        color: RidenColors.accentCyan,
                        size: 28.sp,
                      ),
                    ),
                  ),
                  SizedBox(height: 14.h),
                  Text(
                    widget.addingMore
                        ? 'Add more detail'
                        : 'Report a found item',
                    textAlign: TextAlign.center,
                    style: AppTypography.h2(context.textPrimary),
                  ),
                  SizedBox(height: 8.h),
                  Text(
                    widget.addingMore
                        ? 'Anything that helps identify it — colour, brand, where you found it.'
                        : 'Tell us what you found after this trip. We\'ll check with '
                              '${widget.passengerFirstName} and connect you in the app to return it.',
                    textAlign: TextAlign.center,
                    style: AppTypography.bodyMedium(context.textSecondary),
                  ),
                  SizedBox(height: 20.h),
                  Text(
                    'What did you find?',
                    style: AppTypography.label(context.textSecondary),
                  ),
                  SizedBox(height: 8.h),
                  TextField(
                    controller: _text,
                    maxLines: 5,
                    minLines: 4,
                    maxLength: _max,
                    textCapitalization: TextCapitalization.sentences,
                    style: AppTypography.bodyMedium(context.textPrimary),
                    decoration: InputDecoration(
                      hintText:
                          'e.g. Black backpack on the back seat, behind the passenger side',
                      hintStyle: AppTypography.bodyMedium(RidenColors.textHint),
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.06),
                      counterText: len > _max - 100 ? '$len/$_max' : '',
                      contentPadding: EdgeInsets.all(14.r),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14.r),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  SizedBox(height: 6.h),
                  if (_photo == null)
                    GestureDetector(
                      onTap: _pickPhoto,
                      child: Container(
                        padding: EdgeInsets.symmetric(vertical: 13.h),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12.r),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.18),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.add_a_photo_outlined,
                              size: 18.sp,
                              color: RidenColors.accentCyan,
                            ),
                            SizedBox(width: 8.w),
                            Text(
                              'Take a photo (optional)',
                              style: AppTypography.label(
                                RidenColors.accentCyan,
                              ).copyWith(fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10.r),
                          child: Image.file(
                            _photo!,
                            width: 64,
                            height: 64,
                            fit: BoxFit.cover,
                          ),
                        ),
                        SizedBox(width: 12.w),
                        Expanded(
                          child: Text(
                            'Photo attached',
                            style: AppTypography.bodyMedium(
                              context.textPrimary,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => setState(() => _photo = null),
                          child: Text(
                            'Remove',
                            style: AppTypography.bodyMedium(
                              RidenColors.brandRed,
                            ),
                          ),
                        ),
                      ],
                    ),
                  SizedBox(height: 20.h),
                  RidenSubmitButton(
                    text: widget.addingMore ? 'Send' : 'Send report',
                    isLoading: _sending,
                    isDisabled: len < _min,
                    onTap: _submit,
                  ),
                  SizedBox(height: 12.h),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.lock_outline,
                        size: 13.sp,
                        color: RidenColors.textHint,
                      ),
                      SizedBox(width: 6.w),
                      Flexible(
                        child: Text(
                          'Your phone number is never shared.',
                          style: AppTypography.caption(RidenColors.textHint),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
