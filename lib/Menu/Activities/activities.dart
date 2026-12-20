import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/widgets/glass_container.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';

enum ActivityTab { all, active, completed, cancelled }

class ActivitiesSheet extends StatefulWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  final String currentActionText;
  final VoidCallback onActionPressed;
  final void Function(BookingModel booking) onRideDetailPressed;
  final ActivityTab initialTab;

  const ActivitiesSheet({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.currentActionText,
    required this.onActionPressed,
    required this.onRideDetailPressed,
    this.initialTab = ActivityTab.all,
  });

  @override
  State<ActivitiesSheet> createState() => _ActivitiesSheetState();
}

class _ActivitiesSheetState extends State<ActivitiesSheet> {
  late final PageController _pageController;
  late ActivityTab _selectedTab;
  final BookingController _bookingController = Get.find<BookingController>();

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTab;
    _pageController = PageController(initialPage: _selectedTab.index);
    // Refresh so a ride just completed shows up immediately.
    _bookingController.fetchBookingHistory();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _onTabTapped(ActivityTab tab) {
    if (_selectedTab == tab) return;
    setState(() => _selectedTab = tab);
    _pageController.animateToPage(
      tab.index,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOut,
    );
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
                    SizedBox(height: 4.h),
                    Text(
                      'Activities',
                      style: AppTypography.h2(
                        Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black,
                      ),
                    ),
                    SizedBox(height: 12.h),
                    _buildTabs(),
                    SizedBox(height: 12.h),

                    Flexible(
                      child: Obx(() => PageView(
                        controller: _pageController,
                        onPageChanged: (index) {
                          setState(() =>
                              _selectedTab = ActivityTab.values[index]);
                        },
                        children: ActivityTab.values.map((tab) {
                          return _ActivityTabContent(
                            bookings: _filterForTab(tab),
                            onCardTap: widget.onRideDetailPressed,
                          );
                        }).toList(),
                      )),
                    ),
                  ],
                ),
              ),
            )),
          ),
        ),
      ],
    );
  }

  List<BookingModel> _filterForTab(ActivityTab tab) {
    final all = _bookingController.bookingHistory;
    if (tab == ActivityTab.all) return all;
    return all.where((b) {
      switch (tab) {
        case ActivityTab.completed:
          return b.isCompletedTrip;
        case ActivityTab.cancelled:
          return b.isCancelledTrip;
        case ActivityTab.active:
          return !b.isCompletedTrip && !b.isCancelledTrip;
        case ActivityTab.all:
          return true;
      }
    }).toList();
  }

  Widget _buildTabs() {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 12.w),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: ActivityTab.values.map((tab) {
          final bool isSelected = _selectedTab == tab;
          return Flexible(
            child: GestureDetector(
              onTap: () => _onTabTapped(tab),
              child: Container(
                padding: EdgeInsets.symmetric(
                    horizontal: 4, vertical: 4),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: isSelected
                          ? RidenColors.primaryBlue
                          : Colors.transparent,
                      width: 2,
                    ),
                  ),
                ),
                child: Text(
                  _labelForTab(tab),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.label(
                    isSelected
                        ? const Color(0xFF8DC6FF)
                        : (Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black),
                  ).copyWith(
                    fontWeight: isSelected
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  String _labelForTab(ActivityTab tab) {
    switch (tab) {
      case ActivityTab.all:
        return 'All Rides';
      case ActivityTab.active:
        return 'Active';
      case ActivityTab.completed:
        return 'Completed';
      case ActivityTab.cancelled:
        return 'Canceled';
    }
  }
}

// -- Tab Content --------------------------------------------------------------

class _ActivityTabContent extends StatelessWidget {
  const _ActivityTabContent({
    required this.bookings,
    required this.onCardTap,
  });

  final List<BookingModel> bookings;
  final void Function(BookingModel booking) onCardTap;

  @override
  Widget build(BuildContext context) {
    if (bookings.isEmpty) {
      return Center(
        child: Text(
          'No rides here yet',
          style: AppTypography.bodyMedium(
            Theme.of(context).brightness == Brightness.dark ? Colors.white54 : Colors.black45,
          ),
        ),
      );
    }
    return ListView.separated(
      padding: EdgeInsets.fromLTRB(16, 4, 16, 20),
      itemCount: bookings.length,
      separatorBuilder: (_, _) => SizedBox(height: 14.h),
      itemBuilder: (context, i) {
        final b = bookings[i];
        return RideActivityCard(
          booking: b,
          onActionTap: () => onCardTap(b),
        );
      },
    );
  }
}

// -- Ride Card ----------------------------------------------------------------

class RideActivityCard extends StatelessWidget {
  const RideActivityCard({
    super.key,
    required this.booking,
    required this.onActionTap,
  });

  final BookingModel booking;
  final VoidCallback onActionTap;

  String get _status {
    if (booking.isCancelledTrip) return 'Canceled';
    if (booking.isCompletedTrip) return 'Completed';
    return 'Active';
  }

  Color get _statusColor {
    switch (_status) {
      case 'Canceled':
        return RidenColors.brandRed;
      case 'Active':
        return RidenColors.primaryBlue;
      default:
        return RidenColors.indicatorGreen;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: onActionTap,
      child: GlassContainer(
        radius: 18.r,
        backgroundColor: RidenColors.containerGray.withValues(alpha: 0.4),
        child: Padding(
          padding: EdgeInsets.all(14),
          child: IntrinsicHeight(
            child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Dot (pickup) → dotted line → arrow (destination) connector.
              Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isDark ? Colors.white : Colors.black,
                    ),
                  ),
                  ...List.generate(
                    3,
                    (_) => Container(
                      width: 2,
                      height: 4,
                      margin: EdgeInsets.symmetric(vertical: 2.h),
                      color: isDark ? Colors.white30 : Colors.black26,
                    ),
                  ),
                  Icon(Icons.near_me, color: RidenColors.primaryBlue, size: 18.sp),
                ],
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Pickup first, destination second.
                    Text(
                      booking.pickupAddress.isNotEmpty
                          ? booking.pickupAddress
                          : booking.pickupTitle,
                      // 2 lines rather than 1: this is a compact history list, so
                      // rows must stay even. Full untruncated address lives on the
                      // request card, ride sheets and the ride detail screen.
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyLarge(isDark ? Colors.white : Colors.black)
                          .copyWith(fontWeight: FontWeight.w600),
                    ),
                    SizedBox(height: 4.h),
                    Text(
                      booking.destinationAddress.isNotEmpty
                          ? booking.destinationAddress
                          : booking.destinationTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodySmall(
                          isDark ? Colors.white60 : Colors.black54),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 10.w),
              // What the driver made (earning + tip; the estimate while
              // live) + status on the right, opposite the destination text.
              // Never the rider's fare (Amendment 3).
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    booking.driverAmountLabel,
                    style: AppTypography.priceMedium(isDark ? Colors.white : Colors.black),
                  ),
                  if (booking.tipLabel != null && booking.totalEarned != null)
                    Text(
                      'incl. ${booking.tipLabel} tip',
                      style: AppTypography.caption(
                          isDark ? Colors.white60 : Colors.black54),
                    ),
                  SizedBox(height: 6.h),
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: _statusColor,
                      borderRadius: BorderRadius.circular(4.r),
                    ),
                    child: Text(
                      _status,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.caption(Colors.white),
                    ),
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
