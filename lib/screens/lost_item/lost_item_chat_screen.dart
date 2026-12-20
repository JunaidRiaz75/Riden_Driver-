import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/models/lost_item.dart';
import 'package:riden_driver_app/screens/lost_item/lost_item_chat_controller.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';

/// The driver's chat with a passenger about something left in the car.
///
/// A pinned card shows what was reported; messages are bubbles (the driver's
/// on the right in blue, the passenger's on the left in grey). Sending goes
/// through REST and incoming messages arrive over Firebase (or a poll) — all
/// of that lives in [LostItemChatController]. When the case is resolved or
/// expires, a "Case closed" banner replaces the live input.
class LostItemChatScreen extends StatefulWidget {
  const LostItemChatScreen({super.key, required this.rideId, this.controller});

  final String rideId;

  /// Supplied only by tests (with fakes); the screen otherwise creates its own.
  @visibleForTesting
  final LostItemChatController? controller;

  @override
  State<LostItemChatScreen> createState() => _LostItemChatScreenState();
}

class _LostItemChatScreenState extends State<LostItemChatScreen> {
  static const Color _blue = RidenColors.primaryBlue;
  static const Color _green = RidenColors.successGreen;

  late final LostItemChatController _c;
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  Worker? _messagesWorker;
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    // Get.put runs onInit now and onReady after the first frame, which loads
    // history and starts listening.
    _c =
        widget.controller ??
        Get.put(
          LostItemChatController(rideId: widget.rideId),
          tag: widget.rideId,
        );
    _messagesWorker = ever(_c.messages, (_) => _scrollToBottom());
    _input.addListener(() {
      final has = _input.text.trim().isNotEmpty;
      if (has != _hasText) setState(() => _hasText = has);
    });
  }

  @override
  void dispose() {
    _messagesWorker?.dispose();
    _input.dispose();
    _scroll.dispose();
    // Stops the listener and the poll; GetX would also do this when the route
    // is removed, but not before a second chat for the same ride could open.
    if (widget.controller == null) {
      Get.delete<LostItemChatController>(tag: widget.rideId);
    }
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send() async {
    final text = _input.text;
    if (text.trim().isEmpty || !_c.canSend) return;
    final ok = await _c.send(text);
    // On failure the text stays in the box so nothing typed is lost.
    if (ok && mounted && _input.text == text) _input.clear();
  }

  Future<void> _confirmResolve() async {
    if (_c.chatClosed || _c.resolving.value) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: RidenColors.sheetBackground,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20.r),
        ),
        title: Text('Mark as resolved?', style: AppTypography.h3(Colors.white)),
        content: Text(
          'This closes the chat for you and the passenger. Do it once the '
          'item is handed back or you have agreed it is settled.',
          style: AppTypography.bodySmall(
            RidenColors.textSecondary,
          ).copyWith(height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'Not yet',
              style: AppTypography.label(RidenColors.textSecondary),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'Mark resolved',
              style: AppTypography.label(
                RidenColors.accentCyan,
              ).copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
    if (yes == true) await _c.resolve();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          children: [
            _header(context, isDark),
            Expanded(
              child: Obx(() {
                if (_c.loading.value) {
                  return const Center(child: CircularProgressIndicator());
                }
                final err = _c.loadError.value;
                if (err != null) return _loadFailed(context, err);
                return Column(
                  children: [
                    _itemCard(context, isDark),
                    if (_c.offline.value) _offlineNote(context),
                    Expanded(child: _messageList(context, isDark)),
                    _bottom(context, isDark),
                  ],
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  // ───────────────────────── header ─────────────────────────

  Widget _header(BuildContext context, bool isDark) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 8.h),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => Get.back(),
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.1)
                    : const Color(0xFFF0F0F0).withValues(alpha: 0.7),
                shape: BoxShape.circle,
                border: Border.all(
                  color: isDark
                      ? Colors.white12
                      : Colors.black.withValues(alpha: 0.08),
                ),
              ),
              child: Icon(
                Icons.arrow_back,
                color: context.textPrimary,
                size: 20.sp,
              ),
            ),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Lost item', style: AppTypography.h3(context.textPrimary)),
                Obx(() {
                  final n = _c.caseNumber.value;
                  return n.isEmpty
                      ? const SizedBox.shrink()
                      : Text(
                          'Case $n',
                          style: AppTypography.caption(context.textSecondary),
                        );
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ───────────────────────── pinned item card ─────────────────────────

  Widget _itemCard(BuildContext context, bool isDark) {
    final closed = _c.chatClosed;
    final status = _c.status.value;
    final (String chip, Color chipColor) = closed
        ? (status == 'resolved'
              ? ('Resolved', _green)
              : ('Expired', context.textSecondary))
        : ('Open', RidenColors.accentCyan);
    final desc = _c.description.value.trim();
    final exp = _c.expiresAt.value;
    // With the keyboard up there is little room for the thread: shrink the
    // card to the item itself.
    final compact = MediaQuery.of(context).viewInsets.bottom > 0;
    return Container(
      width: double.infinity,
      margin: EdgeInsets.fromLTRB(16.w, 0, 16.w, 8.h),
      padding: EdgeInsets.all(14.r),
      decoration: BoxDecoration(
        color: isDark
            ? RidenColors.containerGray.withValues(alpha: 0.4)
            : const Color(0xFFF0F0F0).withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(16.r),
        border: Border.all(color: isDark ? Colors.white12 : Colors.white),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: EdgeInsets.all(7.r),
                decoration: BoxDecoration(
                  color: RidenColors.accentCyan.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.backpack_outlined,
                  color: RidenColors.accentCyan,
                  size: 18.sp,
                ),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: Text(
                  'What the passenger lost',
                  style: AppTypography.label(
                    context.textPrimary,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 9.w, vertical: 4.h),
                decoration: BoxDecoration(
                  color: chipColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8.r),
                ),
                child: Text(
                  chip,
                  style: AppTypography.caption(
                    chipColor,
                  ).copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          SizedBox(height: 10.h),
          Text(
            desc.isEmpty ? 'No description was given.' : desc,
            maxLines: compact ? 2 : 4,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.bodySmall(
              context.textPrimary,
            ).copyWith(height: 1.45),
          ),
          if (!closed && !compact && exp != null) ...[
            SizedBox(height: 8.h),
            Text(
              'Chat stays open until ${_dayAndTime(exp.toLocal())}. '
              'Phone numbers stay private.',
              style: AppTypography.caption(context.textSecondary),
            ),
          ],
          if (!closed && !compact) ...[
            SizedBox(height: 10.h),
            Align(
              alignment: Alignment.centerLeft,
              child: Obx(
                () => GestureDetector(
                  onTap: _c.resolving.value ? null : _confirmResolve,
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 12.w,
                      vertical: 7.h,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20.r),
                      border: Border.all(color: _green.withValues(alpha: 0.6)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _c.resolving.value
                            ? SizedBox(
                                width: 14.r,
                                height: 14.r,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: _green,
                                ),
                              )
                            : Icon(
                                Icons.check_circle_outline,
                                color: _green,
                                size: 16.sp,
                              ),
                        SizedBox(width: 6.w),
                        Text(
                          'Mark as resolved',
                          style: AppTypography.caption(
                            _green,
                          ).copyWith(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _offlineNote(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: 6.h),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          Icons.cloud_off_outlined,
          size: 14.sp,
          color: context.textSecondary,
        ),
        SizedBox(width: 6.w),
        Text(
          'Can\'t reach Riden. Retrying…',
          style: AppTypography.caption(context.textSecondary),
        ),
      ],
    ),
  );

  Widget _loadFailed(BuildContext context, String message) => Center(
    child: Padding(
      padding: EdgeInsets.all(28.r),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline, color: context.textSecondary, size: 36.sp),
          SizedBox(height: 12.h),
          Text(
            message,
            textAlign: TextAlign.center,
            style: AppTypography.bodyMedium(context.textPrimary),
          ),
          SizedBox(height: 16.h),
          TextButton(
            onPressed: () {
              _c.loading.value = true;
              _c.reload();
            },
            child: Text(
              'Try again',
              style: AppTypography.label(
                RidenColors.accentCyan,
              ).copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    ),
  );

  // ───────────────────────── messages ─────────────────────────

  Widget _messageList(BuildContext context, bool isDark) {
    final msgs = _c.messages;
    if (msgs.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 32.w),
          child: Text(
            _c.chatClosed
                ? 'There were no messages in this chat.'
                : 'No messages yet. Say hello and arrange how to return the item.',
            textAlign: TextAlign.center,
            style: AppTypography.bodySmall(context.textSecondary),
          ),
        ),
      );
    }
    return ListView.builder(
      controller: _scroll,
      padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 8.h),
      itemCount: msgs.length,
      itemBuilder: (_, i) => _bubble(context, msgs[i], isDark),
    );
  }

  Widget _bubble(BuildContext context, LostItemMessage m, bool isDark) {
    final mine = m.isDriver;
    final maxWidth = MediaQuery.of(context).size.width * 0.74;
    final Color bg = mine
        ? (isDark
              ? const Color(0xFF4A54E5)
              : RidenColors.primaryBlue.withValues(alpha: 0.14))
        : (isDark ? const Color(0xFF3A3F48) : const Color(0xFFE6E8EB));
    final Color fg = mine
        ? (isDark ? Colors.white : RidenColors.primaryBlue)
        : context.textPrimary;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: EdgeInsets.only(bottom: 10.h),
        padding: EdgeInsets.fromLTRB(14.w, 10.h, 14.w, 8.h),
        constraints: BoxConstraints(maxWidth: maxWidth),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(16.r).copyWith(
            bottomRight: Radius.circular(mine ? 4.r : 16.r),
            bottomLeft: Radius.circular(mine ? 16.r : 4.r),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Text(m.text, style: AppTypography.bodyMedium(fg)),
            ),
            SizedBox(height: 3.h),
            Text(
              _clock(m.timestamp.toLocal()),
              style: AppTypography.caption(
                fg.withValues(alpha: 0.65),
              ).copyWith(fontSize: 10.sp),
            ),
          ],
        ),
      ),
    );
  }

  // ───────────────────────── input / closed banner ─────────────────────────

  Widget _bottom(BuildContext context, bool isDark) {
    final closed = _c.chatClosed;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (closed) _closedBanner(context, isDark),
        _inputBar(context, isDark, enabled: !closed),
      ],
    );
  }

  Widget _closedBanner(BuildContext context, bool isDark) {
    final resolved = _c.status.value == 'resolved';
    return Container(
      width: double.infinity,
      margin: EdgeInsets.fromLTRB(16.w, 4.h, 16.w, 8.h),
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
      decoration: BoxDecoration(
        color: (resolved ? _green : context.textSecondary).withValues(
          alpha: 0.14,
        ),
        borderRadius: BorderRadius.circular(14.r),
      ),
      child: Row(
        children: [
          Icon(
            resolved ? Icons.check_circle_outline : Icons.lock_clock_outlined,
            color: resolved ? _green : context.textSecondary,
            size: 20.sp,
          ),
          SizedBox(width: 10.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Case closed',
                  style: AppTypography.label(
                    context.textPrimary,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  resolved
                      ? 'This case was marked as resolved.'
                      : 'This chat has expired.',
                  style: AppTypography.caption(context.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _inputBar(BuildContext context, bool isDark, {required bool enabled}) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16.w, 6.h, 16.w, 12.h),
      child: Container(
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withValues(alpha: enabled ? 0.1 : 0.05)
              : const Color(0xFFF0F0F0).withValues(alpha: enabled ? 0.6 : 0.3),
          borderRadius: BorderRadius.circular(28.r),
          border: Border.all(color: isDark ? Colors.white12 : Colors.white),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            SizedBox(width: 18.w),
            Expanded(
              child: Obx(
                () => TextField(
                  controller: _input,
                  enabled: enabled,
                  // Keep the text while a send is in flight: a failed send
                  // must leave it exactly as typed.
                  readOnly: _c.sending.value,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: LostItemChatController.maxMessageLength,
                  maxLengthEnforcement: MaxLengthEnforcement.enforced,
                  textInputAction: TextInputAction.newline,
                  keyboardType: TextInputType.multiline,
                  textCapitalization: TextCapitalization.sentences,
                  style: AppTypography.bodyMedium(context.textPrimary),
                  decoration: InputDecoration(
                    hintText: enabled
                        ? 'Type your message'
                        : 'This chat is closed',
                    hintStyle: AppTypography.caption(
                      isDark ? Colors.white54 : Colors.black38,
                    ),
                    border: InputBorder.none,
                    counterText: '',
                    contentPadding: EdgeInsets.symmetric(vertical: 16.h),
                  ),
                ),
              ),
            ),
            SizedBox(width: 6.w),
            Padding(
              padding: EdgeInsets.only(bottom: 6.h, right: 6.w),
              child: Obx(() {
                final busy = _c.sending.value;
                final active = enabled && _hasText && !busy;
                return GestureDetector(
                  onTap: active ? _send : null,
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: active ? _blue : _blue.withValues(alpha: 0.35),
                      shape: BoxShape.circle,
                    ),
                    child: busy
                        ? Padding(
                            padding: EdgeInsets.all(11.r),
                            child: const CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Icon(
                            Icons.send_rounded,
                            color: Colors.white,
                            size: 18.sp,
                          ),
                  ),
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  // ───────────────────────── formatting ─────────────────────────

  static String _clock(DateTime t) {
    var h = t.hour;
    final period = h >= 12 ? 'pm' : 'am';
    if (h == 0) {
      h = 12;
    } else if (h > 12) {
      h -= 12;
    }
    return '$h:${t.minute.toString().padLeft(2, '0')} $period';
  }

  static String _dayAndTime(DateTime t) {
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
    return '${months[t.month - 1]} ${t.day}, ${_clock(t)}';
  }
}
