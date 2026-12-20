import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/glass_container.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/controllers/complaint_controller.dart';
import 'package:riden_driver_app/controllers/complaint_thread_controller.dart';
import 'package:riden_driver_app/models/support_ticket_model.dart';
import 'package:riden_driver_app/theme/app_typography.dart';

class ComplaintDetailSheet extends StatefulWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  final VoidCallback onActionPressed;
  final String currentActionText;
  final String ticketId;

  const ComplaintDetailSheet({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.onActionPressed,
    required this.currentActionText,
    required this.ticketId,
  });

  @override
  State<ComplaintDetailSheet> createState() => _ComplaintDetailSheetState();
}

class _ComplaintDetailSheetState extends State<ComplaintDetailSheet> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final ComplaintController _complaintController = Get.find<ComplaintController>();
  late final ComplaintThreadController _thread;
  Worker? _threadWorker;

  SupportTicketModel? get _ticket {
    final tickets = _complaintController.tickets;
    for (var t in tickets) {
      if (t.id == widget.ticketId) return t;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    // The real conversation with support: read on open, then kept fresh by a
    // light poll (and a socket nudge) while this sheet is showing.
    _thread = ComplaintThreadController(
      complaintId: widget.ticketId,
      api: _complaintController,
    );
    _threadWorker = ever(_thread.messages, (_) => _scrollToEnd());
    _thread.start();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send() async {
    final text = _messageController.text;
    if (text.trim().isEmpty) return;
    if (await _thread.send(text) && mounted) _messageController.clear();
  }

  @override
  void dispose() {
    _threadWorker?.dispose();
    _thread.shutdown();
    _scroll.dispose();
    _messageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Map Top Bar
        Positioned(
          top: 30,
          left: 0,
          right: 0,
          child: SafeArea(
            child: RidenTopBar(
              onBack: widget.onBackPressed,
            ),
          ),
        ),

        // Draggable Sheet
        // Standardized Responsive Sheet Overlay
        Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.85,
              // Tablets: the same phone-width column as the rest of the app.
              maxWidth: TabletLayout.sheetMaxWidth(context),
            ),
            child: MediaQuery.removePadding(context: context, removeLeft: true, removeRight: true, child: CustomPaint(
              painter: ConicBorderPainter(radius: 30, onlyTop: true, lightMode: Theme.of(context).brightness != Brightness.dark),
              child: Container(
                decoration: BoxDecoration(
                  color: context.sheetBackground,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(30.r),
                    topRight: Radius.circular(30.r),
                  ),
                ),
                child: Obx(() {
                  // Re-read ticket reactively in case data refreshes
                  final ticket = _ticket;

                  if (ticket == null) {
                    // Not in the cached list (e.g. opened from a notice):
                    // the open-time read adds it.
                    if (_thread.loading.value) return _buildLoadingState();
                    return _buildNotFoundState();
                  }
                  final dark = Theme.of(context).brightness == Brightness.dark;
                  final textColor = dark ? Colors.white : Colors.black;

                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Drag Handle (also swipe-down-to-dismiss)
                      RidenDragHandle(onDismiss: widget.onHomePressed),

                      // Title & Status Row
                      Padding(
                        padding: EdgeInsets.fromLTRB(24.w, 20.h, 24.w, 0),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                ticket.subject.isNotEmpty
                                    ? ticket.subject
                                    : ticket.complaintType,
                                style: AppTypography.h1(
                                  Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black,
                                ),
                              ),
                            ),
                            SizedBox(width: 12.w),
                            _buildStatusBadge(ticket.status),
                          ],
                        ),
                      ),

                      // Metadata Row (Type, ticket number, Date)
                      Padding(
                        padding: EdgeInsets.fromLTRB(24.w, 10.h, 24.w, 0),
                        child: Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            _buildMetaChip(
                              icon: Icons.category_outlined,
                              label: ticket.complaintType,
                            ),
                            if (ticket.complaintNumber.isNotEmpty)
                              _buildMetaChip(
                                icon: Icons.confirmation_number_outlined,
                                label: ticket.complaintNumber,
                              ),
                            _buildMetaChip(
                              icon: Icons.calendar_today_outlined,
                              label: ticket.formattedDate,
                            ),
                          ],
                        ),
                      ),

                      SizedBox(height: 10.h),

                      Flexible(
                        child: RefreshIndicator(
                          onRefresh: _thread.reload,
                          child: ListView(
                            controller: _scroll,
                            padding: EdgeInsets.fromLTRB(24.w, 10.h, 24.w, 20.h),
                            shrinkWrap: true,
                            physics: const AlwaysScrollableScrollPhysics(
                              parent: BouncingScrollPhysics(),
                            ),
                            children: [
                              // The complaint itself opens the thread.
                              _buildSenderLabel("You"),
                              _buildMessageBubble(
                                child: Text(
                                  ticket.description,
                                  style: AppTypography.bodySmall(textColor)
                                      .copyWith(height: 1.5),
                                ),
                              ),
                              for (final m in _thread.thread) ...[
                                SizedBox(height: 20.h),
                                _buildSenderLabel(m.fromDriver ? "You" : "Support"),
                                _buildMessageBubble(
                                  child: Text(
                                    m.text,
                                    style: AppTypography.bodySmall(textColor)
                                        .copyWith(height: 1.5),
                                  ),
                                ),
                              ],
                              if (_thread.loading.value)
                                Padding(
                                  padding: EdgeInsets.only(top: 20.h),
                                  child: const Center(
                                    child: SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    ),
                                  ),
                                )
                              else if (_thread.loadError.value != null)
                                Padding(
                                  padding: EdgeInsets.only(top: 20.h),
                                  child: Text(
                                    "${_thread.loadError.value} Pull down to retry.",
                                    textAlign: TextAlign.center,
                                    style: AppTypography.caption(
                                      dark ? Colors.white54 : Colors.black54,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),

                      // Input Field
                      Padding(
                        padding: EdgeInsets.fromLTRB(24.w, 0, 24.w, 12.h),
                        child: GlassContainer(
                          radius: 16,
                          backgroundColor: Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white.withValues(alpha: 0.05) : const Color(0xFFF0F0F0),
                          child: Padding(
                            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
                            child: Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _messageController,
                                    minLines: 1,
                                    maxLines: 4,
                                    maxLength: ComplaintThreadController.maxMessageLength,
                                    textInputAction: TextInputAction.send,
                                    onSubmitted: (_) => _send(),
                                    style: AppTypography.bodyMedium(textColor),
                                    decoration: InputDecoration(
                                      hintText: "Type your message",
                                      hintStyle: AppTypography.caption(Colors.white54),
                                      border: InputBorder.none,
                                      counterText: '',
                                    ),
                                  ),
                                ),
                                if (_thread.sending.value)
                                  const SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                else
                                  GestureDetector(
                                    key: const Key('complaint_send'),
                                    behavior: HitTestBehavior.opaque,
                                    onTap: _send,
                                    child: Icon(Icons.send_rounded, color: RidenColors.primaryBlue, size: 24.sp),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      // Fixed Bottom Section
                      /* PersistentBottomSection(
                        onHomePressed: widget.onHomePressed,
                        onMenuPressed: widget.onMenuPressed,
                        onActionPressed: widget.onActionPressed,
                        actionText: 'You are online now',
                        isMenuActive: true,
                      ), */
                    ],
                  );
                }),
              ),
            )),
          ),
        ),

      ],
    );
  }

  Widget _buildLoadingState() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        RidenDragHandle(onDismiss: widget.onHomePressed),
        Padding(
          padding: EdgeInsets.all(40.r),
          child: const Center(child: CircularProgressIndicator()),
        ),
      ],
    );
  }

  Widget _buildNotFoundState() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        RidenDragHandle(onDismiss: widget.onHomePressed),
        Padding(
          padding: EdgeInsets.all(40.r),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.search_off, color: Theme.of(context).brightness == Brightness.dark ? Colors.white38 : Colors.black54, size: 48.sp),
              SizedBox(height: 16.h),
              Text(
                "Ticket not found",
                style: AppTypography.h3(
                  Theme.of(context).brightness == Brightness.dark ? Colors.white70 : Colors.black87,
                ),
              ),
              SizedBox(height: 8.h),
              Text(
                "This complaint ticket could not be loaded.",
                textAlign: TextAlign.center,
                style: AppTypography.bodySmall(
                  Theme.of(context).brightness == Brightness.dark ? Colors.white38 : Colors.black54,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMetaChip({required IconData icon, required String label}) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(8.r),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: RidenColors.primaryBlue, size: 14.sp),
          SizedBox(width: 6.w),
          Text(
            label,
            style: AppTypography.label(
              Theme.of(context).brightness == Brightness.dark ? Colors.white70 : Colors.black87,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBadge(String status) {
    Color badgeColor;
    String label = status.capitalizeFirst ?? status;

    switch (status.toLowerCase()) {
      case 'open':
      case 'pending':
        badgeColor = Colors.orangeAccent;
        break;
      case 'in_progress':
      case 'in progress':
        badgeColor = RidenColors.primaryBlue;
        label = 'In Progress';
        break;
      case 'resolved':
        badgeColor = Colors.greenAccent;
        break;
      // Neutral outcomes, kept apart from "Resolved": staff closed it without
      // a fix, or didn't uphold it.
      case 'closed':
        badgeColor = Colors.grey;
        label = 'Closed';
        break;
      case 'rejected':
        badgeColor = Colors.grey;
        label = 'Not upheld';
        break;
      default:
        badgeColor = Colors.white54;
    }

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: badgeColor.withValues(alpha: 0.15),
        border: Border.all(color: badgeColor.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(8.r),
      ),
      child: Text(
        label,
        style: AppTypography.label(badgeColor),
      ),
    );
  }

  Widget _buildSenderLabel(String label) {
    return Padding(
      padding: EdgeInsets.only(bottom: 8.h),
      child: Align(
        alignment: label == "You" ? Alignment.centerRight : Alignment.centerLeft,
        child: Text(
          label,
          style: AppTypography.label(Colors.white54),
        ),
      ),
    );
  }

  Widget _buildMessageBubble({required Widget child}) {
    return GlassContainer(
      radius: 16,
      backgroundColor: Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white.withValues(alpha: 0.05) : const Color(0xFFF0F0F0),
      child: Padding(
        padding: EdgeInsets.all(16.r),
        child: child,
      ),
    );
  }
}



