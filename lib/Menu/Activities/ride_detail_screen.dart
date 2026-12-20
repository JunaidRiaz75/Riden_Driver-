import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:flutter/material.dart';
import 'package:riden_driver_app/map/riden_map.dart';
import 'package:riden_driver_app/utils/map_markers.dart';
import 'package:riden_driver_app/utils/route_gradient.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/glass_container.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/Menu/Activities/lost_found_card.dart';
import 'package:riden_driver_app/screens/lost_item/lost_item_chat_entry.dart';
import 'package:riden_driver_app/screens/drive_report/drive_report_entry.dart';
import 'package:riden_driver_app/screens/trip_issues/trip_issue_entry.dart';
import 'package:riden_driver_app/services/road_routes.dart';

/// Past-ride summary: exactly what a driver needs to confirm about a
/// completed trip — the route on a map, what they made, and how long it
/// took, plus lost & found for anything left in the car. Nothing else (no
/// receipts, no editable ratings, no fabricated tip/review text).
class ActivityRideDetailSheet extends StatelessWidget {
  final BookingModel booking;
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  final String currentActionText;
  final VoidCallback onActionPressed;

  const ActivityRideDetailSheet({
    super.key,
    required this.booking,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.currentActionText,
    required this.onActionPressed,
  });

  bool _isDark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;

  @override
  Widget build(BuildContext context) {
    final isDark = _isDark(context);
    final textPrimary = isDark ? Colors.white : AppColors.textDark;
    final textSecondary = isDark
        ? RidenColors.textSecondary
        : AppColors.textLight;

    return Stack(
      children: [
        Positioned(
          top: 30,
          left: 0,
          right: 0,
          child: SafeArea(child: RidenTopBar(onBack: onBackPressed)),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.85,
              // Tablets: the same phone-width column as the rest of the app.
              maxWidth: TabletLayout.sheetMaxWidth(context),
            ),
            child: MediaQuery.removePadding(
              context: context,
              removeLeft: true,
              removeRight: true,
              child: CustomPaint(
                painter: ConicBorderPainter(
                  radius: 30,
                  onlyTop: true,
                  lightMode: !isDark,
                ),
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
                      RidenDragHandle(onDismiss: onHomePressed),
                      SizedBox(height: 16.h),
                      Flexible(
                        child: SingleChildScrollView(
                          padding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 24.h),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // The route, from pickup to destination.
                              ClipRRect(
                                borderRadius: BorderRadius.circular(20.r),
                                child: SizedBox(
                                  height: 220.h,
                                  child: _StaticRouteMap(booking: booking),
                                ),
                              ),
                              SizedBox(height: 16.h),

                              // What they made / how long it took.
                              _statsRow(textPrimary, textSecondary),
                              if (booking.earningBreakdown != null) ...[
                                SizedBox(height: 8.h),
                                Text(
                                  booking.earningBreakdown!,
                                  style: AppTypography.bodySmall(textSecondary),
                                ),
                              ],
                              SizedBox(height: 16.h),

                              // Where from, where to.
                              _routeAddresses(textPrimary, textSecondary),

                              // Report an issue within 24 h of the trip (hides
                              // itself otherwise, or on an older server).
                              SizedBox(height: 8.h),
                              TripIssueEntry(booking: booking),

                              // The in-app chat about a lost item, when the
                              // backend says this completed trip has one.
                              if ((booking.stringId ?? '').isNotEmpty)
                                LostItemChatEntry(
                                  rideId: booking.stringId!,
                                  tripCompleted: booking.isCompletedTrip,
                                ),

                              // Found something a passenger left behind? Hides
                              // itself for trips that can't be reported.
                              if ((booking.stringId ?? '').isNotEmpty) ...[
                                SizedBox(height: 16.h),
                                LostFoundCard(
                                  rideId: booking.stringId!,
                                  passengerName: booking.passenger.name,
                                ),
                              ],

                              // How the drive went (safety score, coaching) — a
                              // quiet way back to a report that was not ready
                              // when the ride ended. Ships dark
                              // (FeatureFlags.driveReport).
                              if (DriveReportEntry.shouldShow(
                                isCompletedTrip: booking.isCompletedTrip,
                                rideId: booking.stringId,
                              )) ...[
                                SizedBox(height: 16.h),
                                DriveReportEntry(rideId: booking.stringId!),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _statsRow(Color textPrimary, Color textSecondary) {
    return GlassContainer(
      radius: 16.r,
      backgroundColor: RidenColors.containerGray.withValues(alpha: 0.4),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 18.h, horizontal: 10.w),
        child: Row(
          children: [
            Expanded(
              child: _stat(
                booking.driverAmountCaption,
                booking.driverAmountLabel,
                textPrimary,
                textSecondary,
                RidenColors.indicatorGreen,
              ),
            ),
            _statDivider(),
            Expanded(
              child: _stat(
                'Duration',
                booking.tripDurationLabel,
                textPrimary,
                textSecondary,
                null,
              ),
            ),
            _statDivider(),
            Expanded(
              child: _stat(
                'Distance',
                booking.tripDistanceLabel,
                textPrimary,
                textSecondary,
                null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statDivider() => Container(
    width: 1,
    height: 36,
    color: Colors.white.withValues(alpha: 0.1),
  );

  Widget _stat(
    String label,
    String value,
    Color textPrimary,
    Color textSecondary,
    Color? valueColor,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.priceMedium(valueColor ?? textPrimary),
        ),
        SizedBox(height: 4.h),
        Text(label, style: AppTypography.caption(textSecondary)),
      ],
    );
  }

  Widget _routeAddresses(Color textPrimary, Color textSecondary) {
    return GlassContainer(
      radius: 16.r,
      backgroundColor: RidenColors.containerGray.withValues(alpha: 0.4),
      child: Padding(
        padding: EdgeInsets.all(16.r),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: textPrimary,
                    ),
                  ),
                  SizedBox(height: 4.h),
                  ...List.generate(
                    4,
                    (_) => Container(
                      width: 2,
                      height: 4,
                      margin: EdgeInsets.symmetric(vertical: 2.h),
                      color: textSecondary,
                    ),
                  ),
                  Icon(
                    Icons.near_me,
                    color: RidenColors.primaryBlue,
                    size: 16.sp,
                  ),
                ],
              ),
              SizedBox(width: 14.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      booking.pickupTitle,
                      style: AppTypography.label(textPrimary),
                    ),
                    Text(
                      booking.pickupAddress,
                      // Detail screen: show the whole address, no ellipsis.
                      softWrap: true,
                      style: AppTypography.caption(textSecondary),
                    ),
                    // The rider's stops, with what happened at each.
                    for (var i = 0; i < booking.stops.length; i++) ...[
                      Padding(
                        padding: EdgeInsets.symmetric(vertical: 10.h),
                        child: Divider(
                          color: Colors.white.withValues(alpha: 0.12),
                          height: 1,
                        ),
                      ),
                      Text(
                        'Stop ${i + 1} · ${booking.stops[i].statusLabel}',
                        key: Key('trip-stop-$i'),
                        style: AppTypography.label(textPrimary),
                      ),
                      Text(
                        booking.stops[i].address,
                        softWrap: true,
                        style: AppTypography.caption(textSecondary),
                      ),
                    ],
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 10.h),
                      child: Divider(
                        color: Colors.white.withValues(alpha: 0.12),
                        height: 1,
                      ),
                    ),
                    Text(
                      booking.destinationTitle,
                      style: AppTypography.label(textPrimary),
                    ),
                    Text(
                      booking.destinationAddress,
                      softWrap: true,
                      style: AppTypography.caption(textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A plain, read-only map for one past ride — pickup pin, destination pin,
/// and the route between them. Independent of MapCacheService/live tracking
/// (this isn't the driver's current position, just a historical route).
class _StaticRouteMap extends StatefulWidget {
  const _StaticRouteMap({required this.booking});
  final BookingModel booking;

  @override
  State<_StaticRouteMap> createState() => _StaticRouteMapState();
}

class _StaticRouteMapState extends State<_StaticRouteMap> {
  RidenMapController? _controller;
  List<LatLng> _routePoints = [];

  LatLng get _pickup =>
      LatLng(widget.booking.pickupLat, widget.booking.pickupLng);
  LatLng get _dropoff =>
      LatLng(widget.booking.dropoffLat, widget.booking.dropoffLng);

  @override
  void initState() {
    super.initState();
    _fetchRoute();
  }

  Future<void> _fetchRoute() async {
    final points = (await RoadRoutes.fetch(
      origin: _pickup,
      destination: _dropoff,
      smart: false,
    ))?.fastest.points;
    if (!mounted) return;
    if (points != null) {
      setState(() => _routePoints = points);
      _fitBounds(points);
      return;
    }
    // No road route: show the pickup and drop-off pins only. A straight
    // line between them would cut across buildings and look like the route.
    _fitBounds([_pickup, _dropoff]);
  }

  void _fitBounds(List<LatLng> points) {
    if (_controller == null || points.isEmpty) return;
    double minLat = points.first.latitude, maxLat = points.first.latitude;
    double minLng = points.first.longitude, maxLng = points.first.longitude;
    for (final p in points) {
      minLat = p.latitude < minLat ? p.latitude : minLat;
      maxLat = p.latitude > maxLat ? p.latitude : maxLat;
      minLng = p.longitude < minLng ? p.longitude : minLng;
      maxLng = p.longitude > maxLng ? p.longitude : maxLng;
    }
    _controller!.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat, minLng),
          northeast: LatLng(maxLat, maxLng),
        ),
        80,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return RidenMap(
      initialCameraPosition: CameraPosition(target: _pickup, zoom: 10),
      onMapCreated: (c) {
        _controller = c;
        // No route (lookup failed or still pending): frame the two pins.
        _fitBounds(
          _routePoints.isNotEmpty ? _routePoints : [_pickup, _dropoff],
        );
      },
      // This map sits inside a SingleChildScrollView (see the parent
      // sheet's build()) — the map is a native platform view that
      // otherwise captures pan/drag touches for its own panning, so a
      // scroll starting on the map never reaches the ScrollView, making
      // everything below it (the stats row, addresses) unreachable. The
      // map already auto-fits the route via _fitBounds(), so it doesn't
      // need to be interactively pannable/zoomable — disabling its own
      // gestures lets touches fall through to the scroll view instead.
      scrollGesturesEnabled: false,
      zoomGesturesEnabled: false,
      rotateGesturesEnabled: false,
      tiltGesturesEnabled: false,
      markers: {
        Marker(
          markerId: const MarkerId('pickup'),
          position: _pickup,
          icon:
              MapMarkers.cachedPassenger ??
              MapIcon.defaultMarkerWithHue(MapIcon.hueAzure),
          anchor: MapMarkers.cachedPassenger != null
              ? const Offset(0.5, 0.5)
              : const Offset(0.5, 1),
        ),
        Marker(
          markerId: const MarkerId('dropoff'),
          position: _dropoff,
          icon:
              MapMarkers.cachedDestination ??
              MapIcon.defaultMarkerWithHue(MapIcon.hueOrange),
          anchor: MapMarkers.cachedDestination != null
              ? MapMarkers.destinationAnchor
              : const Offset(0.5, 1),
        ),
      },
      polylines: _routePoints.length < 2
          ? {}
          : RouteGradient.build('trip', _routePoints),
    );
  }
}
