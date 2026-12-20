import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/glass_container.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/controllers/complaint_controller.dart';
import 'package:riden_driver_app/models/support_ticket_model.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';

class ComplaintsTicketSheet extends StatefulWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  final VoidCallback onActionPressed;
  final String currentActionText;
  final Function(String) onTicketTap;

  const ComplaintsTicketSheet({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.onActionPressed,
    required this.currentActionText,
    required this.onTicketTap,
  });

  @override
  State<ComplaintsTicketSheet> createState() => _ComplaintsTicketSheetState();
}

class _ComplaintsTicketSheetState extends State<ComplaintsTicketSheet> {
  final ComplaintController _complaintController =
      Get.put(ComplaintController());

  @override
  void initState() {
    super.initState();
    _complaintController.fetchSupportTickets();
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
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Drag Handle
                    RidenDragHandle(onDismiss: widget.onHomePressed),

                    Flexible(
                      child: Obx(() {
                        if (_complaintController.isFetchingTickets.value) {
                          return _buildLoadingState();
                        }

                        if (_complaintController.fetchError.value.isNotEmpty) {
                          return _buildErrorState(
                              _complaintController.fetchError.value);
                        }

                        if (_complaintController.tickets.isEmpty) {
                          return _buildEmptyState();
                        }

                        return _buildTicketsList();
                      }),
                    ),

                    // Fixed Bottom Section
                    /*  PersistentBottomSection(
                      onHomePressed: onHomePressed,
                      onMenuPressed: onMenuPressed,
                      onActionPressed: onActionPressed,
                      actionText: 'You are online now',
                      isMenuActive: true,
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

  Widget _buildLoadingState() {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(40.r),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 40,
              height: 40,
              child: CircularProgressIndicator(
                color: RidenColors.primaryBlue,
                strokeWidth: 3,
              ),
            ),
            SizedBox(height: 16.h),
            Text(
              "Loading tickets...",
              style: AppTypography.bodyMedium(
                Theme.of(context).brightness == Brightness.dark ? Colors.white70 : Colors.black87,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState(String error) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(40.r),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, color: Colors.redAccent, size: 48.sp),
            SizedBox(height: 16.h),
            Text(
              error,
              textAlign: TextAlign.center,
              style: AppTypography.bodyMedium(
                Theme.of(context).brightness == Brightness.dark ? Colors.white70 : Colors.black87,
              ),
            ),
            SizedBox(height: 20.h),
            GestureDetector(
              onTap: () => _complaintController.fetchSupportTickets(),
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 10.h),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [RidenColors.primaryBlue, Color(0xFF3A2DB5)],
                  ),
                  borderRadius: BorderRadius.circular(12.r),
                ),
                child: Text(
                  "Retry",
                  style: AppTypography.button(
                    Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(40.r),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.inbox_outlined,
                color: Theme.of(context).brightness == Brightness.dark ? Colors.white38 : Colors.black54, size: 56.sp),
            SizedBox(height: 16.h),
            Text(
              "No Complaints Yet",
              style: AppTypography.h3(
                Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black,
              ),
            ),
            SizedBox(height: 8.h),
            Text(
              "Your submitted complaint tickets\nwill appear here.",
              textAlign: TextAlign.center,
              style: AppTypography.caption(
                Theme.of(context).brightness == Brightness.dark ? Colors.white38 : Colors.black54,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTicketsList() {
    final todayTickets =
        _complaintController.tickets.where((t) => t.isToday).toList();
    final previousTickets =
        _complaintController.tickets.where((t) => !t.isToday).toList();

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "Complaint Tickets",
            style: AppTypography.h1(
              Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black,
            ),
          ),
          SizedBox(height: 25.h),

          // Today's tickets
          if (todayTickets.isNotEmpty) ...[
            _buildSectionHeader("Today"),
            ...todayTickets.map((ticket) => _buildComplaintCard(
                  context,
                  ticket: ticket,
                )),
          ],

          // Previous tickets
          if (previousTickets.isNotEmpty) ...[
            _buildSectionHeader("Previous"),
            ...previousTickets.map((ticket) => _buildComplaintCard(
                  context,
                  ticket: ticket,
                )),
          ],

          SizedBox(height: 20.h),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: EdgeInsets.only(bottom: 15.h, top: 10.h),
      child: Text(
        title,
        style: AppTypography.h3(
          Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black,
        ),
      ),
    );
  }

  Widget _buildComplaintCard(
    BuildContext context, {
    required SupportTicketModel ticket,
  }) {
    return Container(
      margin: EdgeInsets.only(bottom: 20.h),
      child: GlassContainer(
        radius: 24,
        backgroundColor: Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white.withValues(alpha: 0.05) : const Color(0xFFF0F0F0),
        child: Padding(
          padding: EdgeInsets.all(20.r),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      ticket.subject.isNotEmpty
                          ? ticket.subject
                          : ticket.complaintType,
                      style: AppTypography.bodyLarge(
                        Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  SizedBox(width: 8.w),
                  _buildStatusBadge(ticket.status),
                ],
              ),
              SizedBox(height: 15.h),
              Text(
                ticket.description,
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.bodySmall(
                  Theme.of(context).brightness == Brightness.dark ? Colors.white70 : Colors.black87,
                ).copyWith(height: 1.5),
              ),
              SizedBox(height: 10.h),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    ticket.formattedDate,
                    style: AppTypography.caption(
                      Theme.of(context).brightness == Brightness.dark ? Colors.white38 : Colors.black54,
                    ),
                  ),
                  GestureDetector(
                    onTap: () => widget.onTicketTap(ticket.id.toString()),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            RidenColors.primaryBlue,
                            Color(0xFF3A2DB5)
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(8.r),
                        boxShadow: [
                          BoxShadow(
                            color:
                                RidenColors.primaryBlue.withValues(alpha: 0.3),
                            blurRadius: 8.r,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Icon(
                        Icons.chevron_right,
                        color: Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black,
                        size: 24.sp,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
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
}




