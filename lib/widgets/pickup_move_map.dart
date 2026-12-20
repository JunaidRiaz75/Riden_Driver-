import 'package:flutter/material.dart';
import 'package:riden_driver_app/map/riden_map.dart';
import 'package:riden_driver_app/models/pickup_move.dart';
import 'package:riden_driver_app/widgets/pickup_hazard_box.dart';

/// What the "Ask rider to move" map shows: the current pickup, the 150 m
/// reach around it, the server's suggestion and the point chosen so far.
class PickupMoveMapSpec {
  const PickupMoveMapSpec({
    required this.pickup,
    required this.onTap,
    this.chosen,
    this.suggested,
  });

  final LatLng pickup;
  final LatLng? chosen;
  final LatLng? suggested;
  final ValueChanged<LatLng> onTap;
}

typedef PickupMoveMapBuilder =
    Widget Function(BuildContext context, PickupMoveMapSpec spec);

/// The real map (Mapbox). Widget tests pass their own builder instead —
/// there is no Mapbox token under test.
class PickupMoveMap extends StatelessWidget {
  const PickupMoveMap({super.key, required this.spec});

  final PickupMoveMapSpec spec;

  static Widget builder(BuildContext context, PickupMoveMapSpec spec) =>
      PickupMoveMap(spec: spec);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final chosen = spec.chosen;
    final suggested = spec.suggested;
    return RidenMap(
      initialCameraPosition: CameraPosition(target: spec.pickup, zoom: 17.2),
      night: dark,
      rotateGesturesEnabled: false,
      tiltGesturesEnabled: false,
      onTap: spec.onTap,
      onLongPress: spec.onTap,
      circles: {
        Circle(
          circleId: const CircleId('pickup-move-reach'),
          center: spec.pickup,
          radius: PickupMoveRules.maxDistanceM,
          fillColor: pickupWarningAmber.withValues(alpha: 0.08),
          strokeColor: pickupWarningAmber.withValues(alpha: 0.7),
          strokeWidth: 2,
        ),
      },
      markers: {
        Marker(
          markerId: const MarkerId('pickup-move-current'),
          position: spec.pickup,
          icon: MapIcon.defaultMarkerWithHue(MapIcon.hueAzure),
          infoWindow: const InfoWindow(title: 'Current pickup'),
        ),
        if (suggested != null && suggested != chosen)
          Marker(
            markerId: const MarkerId('pickup-move-suggested'),
            position: suggested,
            icon: MapIcon.defaultMarkerWithHue(MapIcon.hueGreen),
            alpha: 0.7,
            onTap: () => spec.onTap(suggested),
          ),
        if (chosen != null)
          Marker(
            markerId: const MarkerId('pickup-move-chosen'),
            position: chosen,
            icon: MapIcon.defaultMarkerWithHue(MapIcon.hueOrange),
            zIndexInt: 2,
            infoWindow: const InfoWindow(title: 'Meet here'),
          ),
      },
    );
  }
}
