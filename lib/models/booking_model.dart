import 'package:riden_driver_app/models/dropoff_spot.dart';
import 'package:riden_driver_app/models/driver_offer.dart';
import 'package:riden_driver_app/models/driver_vehicle.dart';
import 'package:riden_driver_app/models/offer_risk.dart';
import 'package:riden_driver_app/models/passenger_ride_prefs.dart';
import 'package:riden_driver_app/models/pickup_spot.dart';
import 'package:riden_driver_app/models/pickup_stop_check.dart';
import 'package:riden_driver_app/models/scheduled_pickup.dart';
import 'package:riden_driver_app/utils/app_currency.dart';
import 'package:riden_driver_app/utils/market_currency.dart';
import 'package:riden_driver_app/utils/money_format.dart';
import 'package:riden_driver_app/Config/constants.dart';

/// An extra stop on the ride, with the driver's progress through it.
///
/// Statuses: `pending` → `arrived` → `departed` (older servers say
/// `completed`), or `skipped`. Newer servers give every stop an [id] (the
/// id-based stop routes use it); older ones address stops by index only.
class RideStopModel {
  final String? id;
  final double lat;
  final double lng;
  final String address;
  final String status;

  /// Why the stop was skipped (`skip_reason`), when it was.
  final String? skipReason;

  const RideStopModel({
    this.id,
    required this.lat,
    required this.lng,
    required this.address,
    this.status = 'pending',
    this.skipReason,
  });

  bool get isSkipped => status == 'skipped';

  /// The driver left it (`departed`, or the older `completed`).
  bool get isDeparted => status == 'departed' || status == 'completed';

  /// Nothing left to do there: left or skipped.
  bool get isDone => isDeparted || isSkipped;
  bool get isCurrent => status == 'arrived';
  bool get isPending => !isDone && !isCurrent;

  /// Short status word for lists ("Done", "Here", "Skipped", "Pending").
  String get statusLabel => isSkipped
      ? 'Skipped'
      : isDeparted
      ? 'Done'
      : isCurrent
      ? 'Here'
      : 'Pending';

  /// Reads a stop from a ride payload (`lat`/`lng`), an offer frame
  /// (`latitude`/`longitude`) or a `location` object.
  factory RideStopModel.fromJson(Map<dynamic, dynamic> j) {
    final loc = j['location'] is Map ? j['location'] as Map : const {};
    double num0(Object? a, Object? b, Object? c) {
      for (final v in [a, b, c]) {
        if (v is num) return v.toDouble();
        if (v is String) {
          final d = double.tryParse(v);
          if (d != null) return d;
        }
      }
      return 0;
    }

    String? text(Object? v) {
      final s = v?.toString().trim() ?? '';
      return s.isEmpty || s == 'null' ? null : s;
    }

    return RideStopModel(
      id: text(j['id']) ?? text(j['stop_id']),
      lat: num0(j['lat'], j['latitude'], loc['lat'] ?? loc['latitude']),
      lng: num0(j['lng'], j['longitude'], loc['lng'] ?? loc['longitude']),
      address: j['address']?.toString() ?? '',
      status: text(j['status']) ?? 'pending',
      skipReason: text(j['skip_reason']),
    );
  }

  /// Every stop in [raw] (a list of maps); empty for anything else.
  static List<RideStopModel> listFrom(Object? raw) => raw is List
      ? raw.whereType<Map>().map(RideStopModel.fromJson).toList()
      : <RideStopModel>[];
}

class BookingModel {
  final int id;
  double pickupLat;
  double pickupLng;
  double dropoffLat;
  double dropoffLng;
  String pickupAddress;
  String destinationAddress;
  String pickupTitle;
  String destinationTitle;

  /// The rider's precise pickup (place name, street / back lane, venue
  /// spot, note) and `driver_note`; [PickupSpot.none] from an older
  /// server. Mutable: an offer's frame or an earlier payload can fill it in.
  PickupSpot pickupSpot;

  /// The server's "can a car stop here?" check of the rider's booked pickup
  /// (`pickup_hazards`, `pickup_safe_point`); [PickupStopCheck.none] when it
  /// sent none. Kept after the driver's arrival moves the point (the server
  /// still allows the no-fault UNSAFE_PICKUP cancel on it).
  PickupStopCheck pickupStopCheck;

  /// The drop-off curb at an airport / busy venue (`dropoff_venue_name`,
  /// `dropoff_spot_*`); [DropoffSpot.none] when the drop-off is not at a
  /// venue or the server is older. The drop-off point itself is already the
  /// curb. Mutable: an offer frame or a route change can fill it in.
  DropoffSpot dropoffSpot;

  /// The stop check to warn about: none once the rider agreed to meet at
  /// the driver's spot (`pickup_kind` "moved").
  PickupStopCheck get pickupStopWarning => pickupSpot.kind == PickupKind.moved
      ? PickupStopCheck.none
      : pickupStopCheck;
  final double estimatedDistance;
  final String estimatedTime;
  final String pickupTime;

  /// The driver's net pay for the trip as currently quoted
  /// (`driver_earning_estimate`, else the offer's
  /// `driver_offer.estimated_driver_earning`). Live rides only; null once
  /// settled, or when the server has no commission rule for the ride.
  /// Mutable: `ride_offer_updated` / `ride_route_updated` re-quote it.
  ///
  /// The driver never sees the passenger's fare (Amendment 3): no fare key
  /// (`fare`, `estimated_fare`, `final_fare`, `new_total`, …) is read for
  /// display anywhere in this model, even when an older server sends one.
  double? driverEarningEstimate;

  /// How much the last route change moved [driverEarningEstimate]
  /// (`driver_earning_estimate_delta`, or the difference between two
  /// estimates for an open offer). Null when unknown.
  double? driverEarningEstimateDelta;
  final String paymentMethod;
  final String carType;
  final String mainCategory;
  final String capacity;
  final String carImage;
  final String status;

  /// What the driver actually earned on this ride (`driver_earning`), and the
  /// measured trip duration / distance. Null on payloads that don't carry them
  /// (live offers, older endpoints) — callers fall back to the estimates.
  final double? driverEarning;

  /// The rider's tip (`tip`, else the legacy `tip_amount`): 100% the
  /// driver's. Null when the payload doesn't carry one.
  final double? tip;

  /// The tolls already inside [driverEarning] / [driverEarningEstimate]
  /// (`tolls`, a 100% driver reimbursement): shown as "incl. C$X tolls",
  /// never added on top. Null on an older server or a cancelled ride.
  final double? tolls;
  final double? actualDurationMin;
  final double? actualDistanceKm;
  final String currencySymbol;

  /// Extra stops in visiting order. Empty on most rides. Mutable: a
  /// `ride_offer` / `ride_offer_updated` frame can carry the stops of an
  /// offer before `/driver-rides/available` does.
  List<RideStopModel> stops;

  /// `stop_count` as the server sent it (offer frames may send the count
  /// alone); 0 when absent. [stopCount] is what the UI shows.
  final int stopCountHint;

  /// Route edits since booking (`route_change_count`, stops and destination)
  /// and destination edits alone (`destination_change_count`). Null when the
  /// payload didn't say — never compared then.
  final int? routeChangeCount;
  final int? destinationChangeCount;

  /// When the ride ended (`completed_at`, else `early_ended_at`), for the
  /// 24 h report window. Null while live or when the payload doesn't say.
  final DateTime? endedAt;

  /// When the ride was cancelled (`cancelled_at`, else `updated_at`), for the
  /// 24 h report window on a cancelled ride. Null when the payload doesn't say.
  final DateTime? cancelledAt;

  /// The pickup time the rider booked ahead for (`scheduled_at`, UTC).
  /// Null on an on-demand ride, and when the value is missing or unreadable.
  /// Mutable: a `ride_offer` frame / push can carry it before `/available`
  /// does, and the controller keeps it across payloads that omit it.
  DateTime? scheduledAt;

  /// The rider booked this ride ahead.
  bool get isScheduled => scheduledAt != null;

  /// "Scheduled · Pickup 3:40 PM" for the offer card; null when on-demand.
  String? get scheduledOfferBadge =>
      scheduledAt == null ? null : ScheduledPickup.offerBadge(scheduledAt!);

  /// "Scheduled pickup 3:40 PM" for the ride sheets; null when on-demand.
  String? get scheduledPickupLine =>
      scheduledAt == null ? null : ScheduledPickup.sheetLine(scheduledAt!);

  /// Number of extra stops: the list when there is one, else `stop_count`.
  int get stopCount => stops.isNotEmpty ? stops.length : stopCountHint;

  /// The passenger's ride preferences: comfort choices on any payload that
  /// carries them, and the accessibility needs only on the ride this driver
  /// holds (see [PassengerRidePrefs]). [PassengerRidePrefs.none] when the
  /// server sent neither (an older server, or nothing was set).
  final PassengerRidePrefs ridePrefs;

  /// The risk engine's verdict on this offer (`risk_action` / `risk_reason`):
  /// [OfferRisk.none] unless the server sent one.
  final OfferRisk risk;

  /// The driver-specific side of an offer (`driver_offer`): distance and time
  /// to the pickup, and the driver's estimated earning. Only
  /// `/driver-rides/available` sends it, so it is mutable: the accept
  /// response doesn't carry it and the controller copies it across.
  DriverOfferInfo? driverOffer;

  /// The ride itself (`RideResponse.is_class_upgrade`, API #211): this
  /// driver's vehicle was assigned above the booked class. False when absent.
  final bool rideIsClassUpgrade;

  /// The pickup-PIN decision stored on the ride at assignment
  /// (`pickup_pin_required`). Null when the server did not send the field
  /// (an older API), so callers can tell "no" from "unknown". The PIN itself
  /// is never sent to drivers.
  final bool? pickupPinRequired;

  /// This ride was moved between drivers by a wrong-car swap (`swapped`).
  /// False when absent. Display only.
  final bool swapped;

  /// Why the ride needs a PIN (`pickup_pin_reason`: passenger, driver or
  /// market). Null when absent or the ride has none.
  final String? pickupPinReason;

  /// The serving vehicle's class (`matched_category`), for labels only.
  final String? matchedCategory;

  /// The booked product's name (`product_name`) and class (`vehicle_category`)
  /// exactly as sent — null when absent, unlike [carType], which falls back
  /// to a placeholder.
  final String? productName;
  final String? requestedCategory;

  /// The rider booked a smaller class than this driver's vehicle: the offer
  /// (`driver_offer.is_class_upgrade`) or the assigned ride says so.
  bool get isClassUpgrade =>
      (driverOffer?.isClassUpgrade ?? false) || rideIsClassUpgrade;

  /// What the rider booked, for the upgrade label: the offer's
  /// `requested_product_name`, else the ride's `product_name`, else the
  /// requested class's display name. Null when none is known.
  String? get bookedClassName =>
      driverOffer?.requestedProductName ??
      productName ??
      vehicleCategoryDisplayName(
        driverOffer?.requestedCategory ?? requestedCategory,
      );

  /// "Upgrade · Rider booked Riden Standard" on an upgrade (just "Upgrade"
  /// when the booked class is unknown), so the driver knows the fare is the
  /// booked class's. Null on every other ride, and on servers that don't send
  /// the fields.
  String? get classUpgradeLabel {
    if (!isClassUpgrade) return null;
    final booked = bookedClassName;
    return booked == null ? 'Upgrade' : 'Upgrade · Rider booked $booked';
  }

  /// Index of the next stop the driver has not left yet, or -1.
  int get nextStopIndex => stops.indexWhere((s) => !s.isDone);

  /// The backend's `RideStatus` enum (see the API's /openapi.json) is:
  /// requested, driver_assigned, driver_arrived, started, completed,
  /// cancelled, ended_early, expired.
  ///
  /// The app previously gated on 'accepted' / 'ongoing' / 'active', which the
  /// API never sends — so every "is this ride live?" check silently evaluated
  /// false. Those legacy values are still accepted here because the older
  /// /bookings endpoints do emit them.
  static const Set<String> activeStatuses = <String>{
    'driver_assigned',
    'driver_arrived',
    'started',
    'accepted', // legacy
    'ongoing', // legacy
    'active', // legacy
  };

  static const Set<String> finishedStatuses = <String>{
    'completed',
    'cancelled',
    'ended_early',
    'expired',
    'no_show',
    'rejected',
  };

  /// The driver has this ride: accepted, arrived, or driving it.
  bool get isActiveRide => activeStatuses.contains(status);

  /// Finished for good — completed or cancelled/expired.
  bool get isFinished => finishedStatuses.contains(status);

  /// Still just an offer on the table, not yet accepted by this driver.
  bool get isOpenRequest => !isActiveRide && !isFinished;

  /// The passenger cancelled it.
  bool get isCancelled => status == 'cancelled';

  /// Same buckets as the backend's Activities filter (core/ride_activity.py):
  /// an ended-early ride is money-complete, and expired / no-show / rejected
  /// rides count as cancelled.
  bool get isCompletedTrip => status == 'completed' || status == 'ended_early';
  bool get isCancelledTrip =>
      const {'cancelled', 'no_show', 'expired', 'rejected'}.contains(status);

  /// [v] as money in this ride's currency, e.g. "C$12.40".
  String money(double v) => '$currencySymbol${v.toStringAsFixed(2)}';

  /// The driver's own take for a finished ride (`driver_earning`), e.g.
  /// "C$12.40". Null until the backend has settled it.
  String? get earningLabel =>
      driverEarning == null ? null : money(driverEarning!);

  /// The tip when there is one (> 0), e.g. "C$2.00".
  String? get tipLabel => (tip ?? 0) > 0 ? money(tip!) : null;

  /// What the driver made on a settled ride: earning + tip. Null until the
  /// earning is settled.
  double? get totalEarned =>
      driverEarning == null ? null : driverEarning! + (tip ?? 0);

  /// The current net estimate, e.g. "C$12.40"; null when the server sent
  /// none. Never derived from a fare.
  String? get estimateLabel {
    final e = driverEarningEstimate ?? driverOffer?.estimatedDriverEarning;
    if (e == null) return null;
    final sym = _symbolForCode(driverOffer?.currency) ?? currencySymbol;
    return '$sym${e.toStringAsFixed(2)}';
  }

  /// "+C$2.10" / "−C$1.40" for [driverEarningEstimateDelta]; null when
  /// unknown or zero.
  String? get estimateDeltaLabel {
    final d = driverEarningEstimateDelta;
    if (d == null || d.abs() < 0.005) return null;
    return '${d > 0 ? '+' : '−'}${money(d.abs())}';
  }

  /// The active ride's "Est. earnings" value: the estimate, else "—".
  String get activeEarningLabel => estimateLabel ?? '—';

  /// Amount for history / ride detail: a settled ride shows what the driver
  /// made (earning + tip); a live ride its estimate; otherwise "—". Never
  /// the passenger's fare.
  String get driverAmountLabel {
    final total = totalEarned;
    if (total != null) return money(total);
    if (!isFinished) return estimateLabel ?? '—';
    return '—';
  }

  /// Caption for [driverAmountLabel]: "You made" once settled, "Est.
  /// earnings" while the ride is live.
  String get driverAmountCaption =>
      totalEarned == null && !isFinished ? 'Est. earnings' : 'You made';

  /// The tolls inside the earning when there are any (> 0), e.g. "C$2.50".
  String? get tollsLabel => (tolls ?? 0) > 0 ? money(tolls!) : null;

  /// "Earnings C$12.40 + tip C$2.00" on a settled ride with a tip, with
  /// " · incl. C$2.50 tolls" when the earning carries tolls; null when there
  /// is neither. Only the driver's own money (owner decision 2026-10-26).
  String? get earningBreakdown {
    final e = earningLabel;
    if (e == null) return null;
    final t = tipLabel;
    final tl = tollsLabel;
    if (t == null && tl == null) return null;
    final head = t == null ? 'Earnings $e' : 'Earnings $e + tip $t';
    return tl == null ? head : '$head · incl. $tl tolls';
  }

  /// Measured duration / distance once the ride has finished, else estimates.
  String get tripDurationLabel => actualDurationMin != null
      ? _formatTime(actualDurationMin!.round().toString())
      : destinationTime;
  String get tripDistanceLabel => actualDistanceKm != null
      ? '${actualDistanceKm!.toStringAsFixed(1)} km'
      : destinationDistance;
  final String? pickupDistanceStr;
  final String? destinationDistanceStr;

  /// Passenger's reported live position, when shared separately from pickup.
  double? passengerCurrentLat;
  double? passengerCurrentLng;

  /// The ride's vehicle id as the server sent it (a Mongo ObjectId string;
  /// parsing it as an int made every one 0). Null when absent.
  final String? vehicleId;
  final String? stringId;

  /// Mutable: the accept/list responses carry no passenger block, so the
  /// real name/phone/photo are filled in later from the live snapshot.
  PassengerModel passenger;

  BookingModel({
    required this.id,
    required this.pickupLat,
    required this.pickupLng,
    required this.dropoffLat,
    required this.dropoffLng,
    this.pickupAddress = '',
    this.destinationAddress = '',
    this.pickupTitle = 'Pickup',
    this.destinationTitle = 'Destination',
    this.pickupSpot = PickupSpot.none,
    this.pickupStopCheck = PickupStopCheck.none,
    this.dropoffSpot = DropoffSpot.none,
    required this.estimatedDistance,
    required this.estimatedTime,
    required this.pickupTime,
    this.driverEarningEstimate,
    this.driverEarningEstimateDelta,
    required this.paymentMethod,
    required this.carType,
    this.mainCategory = '',
    this.capacity = '',
    this.carImage = '',
    required this.status,
    this.driverEarning,
    this.tip,
    this.tolls,
    this.actualDurationMin,
    this.actualDistanceKm,
    String? currencySymbol,
    this.stops = const [],
    this.stopCountHint = 0,
    this.routeChangeCount,
    this.destinationChangeCount,
    this.endedAt,
    this.cancelledAt,
    this.scheduledAt,
    this.ridePrefs = PassengerRidePrefs.none,
    this.risk = OfferRisk.none,
    this.pickupDistanceStr,
    this.destinationDistanceStr,
    this.passengerCurrentLat,
    this.passengerCurrentLng,
    this.driverOffer,
    this.rideIsClassUpgrade = false,
    this.pickupPinRequired,
    this.swapped = false,
    this.pickupPinReason,
    this.matchedCategory,
    this.productName,
    this.requestedCategory,
    this.vehicleId,
    this.stringId,
    required this.passenger,
  }) : currencySymbol = currencySymbol ?? moneySymbol(null);

  void updatePickupLocation({
    required double latitude,
    required double longitude,
    required String title,
    required String address,
  }) {
    // The place name / back lane / note describe the old point.
    if (latitude != pickupLat || longitude != pickupLng) {
      pickupSpot = pickupSpot.withoutPlace();
    }
    pickupLat = latitude;
    pickupLng = longitude;
    pickupTitle = title;
    pickupAddress = address;
  }

  /// Keeps [previous]'s pickup details when this payload has none for the
  /// same pickup point (an older endpoint, or a frame that carried them).
  void keepPickupSpotFrom(BookingModel previous) {
    if (pickupLat != previous.pickupLat || pickupLng != previous.pickupLng) {
      return;
    }
    pickupSpot = pickupSpot.withFallback(previous.pickupSpot);
    if (!pickupStopCheck.hasHazards && pickupStopCheck.safePoint == null) {
      pickupStopCheck = previous.pickupStopCheck;
    }
  }

  /// Keeps [previous]'s drop-off curb when this payload has none for the
  /// same drop-off point (an older endpoint, or a frame that carried it).
  void keepDropoffSpotFrom(BookingModel previous) {
    if (dropoffLat != previous.dropoffLat ||
        dropoffLng != previous.dropoffLng) {
      return;
    }
    dropoffSpot = dropoffSpot.withFallback(previous.dropoffSpot);
  }

  void updateDestinationLocation({
    required double latitude,
    required double longitude,
    required String title,
    required String address,
  }) {
    // The curb's name describes the old point.
    if (latitude != dropoffLat || longitude != dropoffLng) {
      dropoffSpot = DropoffSpot.none;
    }
    dropoffLat = latitude;
    dropoffLng = longitude;
    destinationTitle = title;
    destinationAddress = address;
  }

  /// Flattens the response envelopes used by the driver live-ride endpoint.
  /// Ride data may be under `data`, `live`, or `ride`, while passenger and ETA
  /// details are siblings of the ride object.
  static Map<String, dynamic> normalizeLiveRidePayload(
    Map<dynamic, dynamic> response,
  ) {
    final layers = <Map<dynamic, dynamic>>[response];
    var body = response;
    for (var i = 0; i < 2; i++) {
      final nested = body['data'] is Map
          ? body['data']
          : body['live'] is Map
          ? body['live']
          : null;
      if (nested is! Map) break;
      body = nested;
      layers.add(body);
    }

    final ride = body['ride'];
    final normalized = ride is Map
        ? Map<String, dynamic>.from(ride)
        : Map<String, dynamic>.from(body);
    for (final layer in layers) {
      for (final key in [
        'passenger',
        'booked_for',
        'booking_for',
        'booked_for_passenger',
        'other_passenger',
        'someone_else_passenger',
        'third_party_passenger',
        'passenger_for',
        'ride_for',
        'recipient',
        'passenger_name',
        'passenger_phone',
        'passenger_phone_number',
        'rider_name',
        'rider_phone',
        'rider_phone_number',
        'booked_for_name',
        'booked_for_phone',
        'booking_for_name',
        'booking_for_phone',
        'other_name',
        'other_phone',
        'someone_else_name',
        'someone_else_phone',
        'third_party_name',
        'third_party_phone',
        'recipient_name',
        'recipient_phone',
        'vehicle',
        'eta',
        'driver_position',
        'passenger_current_location',
        'passenger_live_location',
        'passenger_location',
        'passenger_position',
        'current_passenger_location',
        'passenger_latitude',
        'passenger_longitude',
        'passenger_lat',
        'passenger_lng',
        'passenger_current_latitude',
        'passenger_current_longitude',
      ]) {
        if (layer[key] != null) normalized[key] = layer[key];
      }
    }
    return normalized;
  }

  /// Builds the identity the driver should show for a ride.
  ///
  /// Some bookings are made for another person. Their details may be nested
  /// under fields such as `booked_for` or returned directly alongside the
  /// account owner's `passenger` object. Prefer explicit third-party fields
  /// while retaining the account passenger as the fallback.
  static Map<String, dynamic> displayPassengerJson(Map<dynamic, dynamic> ride) {
    final result = <String, dynamic>{};
    final passenger = ride['passenger'] is Map
        ? Map<dynamic, dynamic>.from(ride['passenger'] as Map)
        : const <dynamic, dynamic>{};
    String? value(Map<dynamic, dynamic> source, List<String> keys) {
      for (final key in keys) {
        Object? v = source[key];
        if (v == null) {
          final wanted = key.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
          for (final entry in source.entries) {
            final normalized = entry.key.toString().toLowerCase().replaceAll(
              RegExp(r'[^a-z0-9]'),
              '',
            );
            if (normalized == wanted) {
              v = entry.value;
              break;
            }
          }
        }
        if (v != null &&
            v.toString().trim().isNotEmpty &&
            v.toString().trim() != 'null') {
          return v.toString().trim();
        }
      }
      return null;
    }

    for (final entry in passenger.entries) {
      result[entry.key.toString()] = entry.value;
    }

    Map<dynamic, dynamic>? other;
    for (final entry in ride.entries) {
      final normalized = entry.key.toString().toLowerCase().replaceAll(
        RegExp(r'[^a-z0-9]'),
        '',
      );
      if (const {
            'bookedfor',
            'bookingfor',
            'bookedforpassenger',
            'otherpassenger',
            'someoneelsepassenger',
            'thirdpartypassenger',
            'passengerfor',
            'ridefor',
            'recipient',
          }.contains(normalized) &&
          entry.value is Map) {
        other = Map<dynamic, dynamic>.from(entry.value as Map);
        break;
      }
    }

    final sources = <Map<dynamic, dynamic>>[?other, ride, passenger];
    final nameKeys = const [
      'rider_name',
      'passenger_name',
      'booked_for_name',
      'booking_for_name',
      'other_name',
      'someone_else_name',
      'someone_name',
      'other_passenger_name',
      'third_party_name',
      'recipient_name',
      'name',
      'full_name',
    ];
    final phoneKeys = const [
      'rider_phone',
      'rider_phone_number',
      'passenger_phone',
      'passenger_phone_number',
      'booked_for_phone',
      'booking_for_phone',
      'other_phone',
      'someone_else_phone',
      'someone_phone',
      'other_passenger_phone',
      'third_party_phone',
      'recipient_phone',
      'phone',
      'phone_number',
      'mobile',
      'mobile_number',
      'contact_phone',
    ];

    String? name;
    String? phone;
    for (final source in sources) {
      name ??= value(source, nameKeys);
      phone ??= value(source, phoneKeys);
    }
    if (name != null) result['name'] = name;
    if (phone != null) result['phone'] = phone;
    final riderName = value(ride, const ['rider_name']);
    final riderPhone = value(ride, const ['rider_phone', 'rider_phone_number']);
    result['_is_third_party'] =
        (riderName != null || riderPhone != null) || other != null;
    return result;
  }

  /// Reads the passenger's live coordinates from ride snapshots or offers.
  /// GeoJSON coordinate arrays use [longitude, latitude] order.
  static (double, double)? passengerCurrentCoordinates(
    Map<dynamic, dynamic> ride,
  ) {
    final passenger = ride['passenger'] is Map
        ? ride['passenger'] as Map
        : const <dynamic, dynamic>{};

    double? number(Object? value) {
      if (value is num) return value.toDouble();
      if (value is String) return double.tryParse(value.trim());
      return null;
    }

    (double, double)? valid(double? lat, double? lng) {
      if (lat == null ||
          lng == null ||
          !lat.isFinite ||
          !lng.isFinite ||
          lat < -90 ||
          lat > 90 ||
          lng < -180 ||
          lng > 180) {
        return null;
      }
      return (lat, lng);
    }

    (double, double)? fromMap(Map value, {int depth = 0}) {
      final lat = number(
        value['latitude'] ??
            value['lat'] ??
            value['current_latitude'] ??
            value['current_lat'],
      );
      final lng = number(
        value['longitude'] ??
            value['lng'] ??
            value['lon'] ??
            value['current_longitude'] ??
            value['current_lng'],
      );
      final direct = valid(lat, lng);
      if (direct != null || depth >= 2) return direct;

      for (final key in [
        'coordinates',
        'location',
        'position',
        'current_location',
        'live_location',
      ]) {
        final nested = value[key];
        if (nested is List && nested.length >= 2 && key == 'coordinates') {
          final geoJson = valid(number(nested[1]), number(nested[0]));
          if (geoJson != null) return geoJson;
        } else if (nested is Map) {
          final coords = fromMap(nested, depth: depth + 1);
          if (coords != null) return coords;
        }
      }
      return null;
    }

    for (final value in [
      ride['passenger_current_location'],
      ride['passenger_live_location'],
      ride['passenger_location'],
      ride['passenger_position'],
      ride['current_passenger_location'],
      passenger['current_location'],
      passenger['currentLocation'],
      passenger['live_location'],
      passenger['liveLocation'],
      passenger['location'],
      passenger['position'],
    ]) {
      if (value is Map) {
        final coords = fromMap(value);
        if (coords != null) return coords;
      }
    }
    final passengerDirect = fromMap(passenger);
    if (passengerDirect != null) return passengerDirect;

    return valid(
      number(
        ride['passenger_latitude'] ??
            ride['passenger_lat'] ??
            ride['passenger_current_latitude'],
      ),
      number(
        ride['passenger_longitude'] ??
            ride['passenger_lng'] ??
            ride['passenger_current_longitude'],
      ),
    );
  }

  String _formatDistance(String? distStr, double fallbackDist) {
    if (distStr != null && distStr.isNotEmpty) {
      if (distStr.toLowerCase().contains('km')) {
        return distStr;
      }
      return '$distStr km';
    }
    return '${fallbackDist.toStringAsFixed(1)} km';
  }

  // Compatibility getters for existing UI
  /// Distance from the driver to the pickup: `driver_offer` first, then a
  /// legacy `distance_from_pickup`. Empty when unknown — never the trip
  /// distance, which used to be shown here as if it were the pickup leg.
  String get pickupDistance {
    final km = driverOffer?.driverToPickupDistanceKm;
    if (km != null) return '${km.toStringAsFixed(1)} km';
    final legacy = pickupDistanceStr;
    if (legacy != null && legacy.trim().isNotEmpty) {
      return _formatDistance(legacy, 0);
    }
    return '';
  }

  String get destinationDistance =>
      _formatDistance(destinationDistanceStr, estimatedDistance);

  /// Time from the driver to the pickup: `driver_offer` first, then the
  /// legacy `time_from_pickup` / `pickup_time`. Empty when unknown.
  String get pickupEtaLabel {
    final min = driverOffer?.driverToPickupDurationMin;
    if (min != null) return _formatTime(min.toStringAsFixed(1));
    return formattedPickupTime;
  }

  /// The amount on the offer card: the driver's estimated net earning, or
  /// "—" when the server sent none. Never the rider's fare.
  String get offerAmountLabel => estimateLabel ?? '—';

  /// Caption under [offerAmountLabel]. Without an estimate the card says
  /// when the driver will see their pay instead of showing an amount.
  String get offerAmountCaption =>
      estimateLabel != null ? 'Your est. earning' : 'Earnings shown after trip';

  /// Offer-card trip distance, preferring the driver-offer trip estimate when
  /// available and otherwise using the ride's own estimate.
  String get offerDistanceLine {
    final tripKm = driverOffer?.pickupToDestinationDistanceKm;
    final distance = tripKm == null
        ? destinationDistance
        : '${tripKm.toStringAsFixed(1)} km';
    return '$distance trip';
  }

  /// Offer-card trip duration, never the driver's ETA to the pickup.
  String get offerTimeLine {
    final tripMinutes = driverOffer?.pickupToDestinationDurationMin;
    final time = tripMinutes == null
        ? destinationTime
        : _formatTime(tripMinutes.toStringAsFixed(1));
    return '$time trip';
  }

  String _formatTime(String timeStr) {
    int totalMinutes = 0;

    if (timeStr.contains(':')) {
      final parts = timeStr.split(':');
      if (parts.length >= 2) {
        final hours = int.tryParse(parts[0]) ?? 0;
        final mins = int.tryParse(parts[1]) ?? 0;
        totalMinutes = (hours * 60) + mins;
      }
    } else if (timeStr.toLowerCase().contains('hr') ||
        timeStr.toLowerCase().contains('hour')) {
      final hourMatch = RegExp(
        r'([0-9]+)\s*(?:hr|hour)',
        caseSensitive: false,
      ).firstMatch(timeStr);
      final minMatch = RegExp(
        r'([0-9]+)\s*min',
        caseSensitive: false,
      ).firstMatch(timeStr);
      final hours = hourMatch != null
          ? int.tryParse(hourMatch.group(1) ?? '0') ?? 0
          : 0;
      final mins = minMatch != null
          ? int.tryParse(minMatch.group(1) ?? '0') ?? 0
          : 0;

      if (hours == 0 && mins == 0) {
        final numMatch = RegExp(r'([0-9.]+)').firstMatch(timeStr);
        if (numMatch != null) {
          totalMinutes =
              double.tryParse(numMatch.group(1) ?? '0')?.round() ?? 0;
        } else {
          return timeStr;
        }
      } else {
        totalMinutes = (hours * 60) + mins;
      }
    } else {
      final numMatch = RegExp(r'([0-9.]+)').firstMatch(timeStr);
      if (numMatch != null) {
        totalMinutes = double.tryParse(numMatch.group(1) ?? '0')?.round() ?? 0;
      } else {
        return timeStr;
      }
    }

    if (totalMinutes < 1) return '1 min';
    if (totalMinutes <= 60) return '$totalMinutes mins';

    final int h = totalMinutes ~/ 60;
    final int m = totalMinutes % 60;
    if (m == 0) {
      return '$h hr';
    }
    return '$h hr $m mins';
  }

  String get destinationTime => _formatTime(estimatedTime);
  String get formattedPickupTime =>
      pickupTime.trim().isEmpty ? '' : _formatTime(pickupTime);

  String get formattedEstimatedTime => destinationTime;

  /// Currency symbol for the driver's amounts, following the money's
  /// market: a backend `currency_symbol` / `currency` first, else the
  /// driver's market currency, else (market not known yet) the ride's
  /// pickup location. CAD ("C$") only ever for a Canadian market.
  static String _currencySymbol(Map<String, dynamic> json) {
    final sym = json['currency_symbol']?.toString();
    if (sym != null && sym.isNotEmpty) return sym.endsWith(' ') ? sym : '$sym ';
    final known = _symbolForCode(
      (json['currency'] ?? json['currency_code'])?.toString(),
    );
    if (known != null) return known;
    final market = MarketCurrency.code;
    if (market != null) return symbolForCurrencyCode(market);
    return AppCurrency.symbolForCoords(
      _toDouble(json['pickup_lat']),
      _toDouble(json['pickup_lng']),
    );
  }

  /// The symbol for an explicit ISO [code]; null when there is none.
  static String? _symbolForCode(String? code) {
    final c = (code ?? '').trim();
    if (c.isEmpty || c.toLowerCase() == 'null') return null;
    return symbolForCurrencyCode(c);
  }

  /// A number from [v] (num or numeric string); null otherwise.
  static double? _num(Object? v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v.trim());
    return null;
  }

  /// `driver_earning_estimate`, else the offer's
  /// `driver_offer.estimated_driver_earning` (the same number).
  static double? _estimate(Map<String, dynamic> json) {
    final direct = _num(json['driver_earning_estimate']);
    if (direct != null) return direct;
    final offer = json['driver_offer'];
    return offer is Map ? _num(offer['estimated_driver_earning']) : null;
  }

  factory BookingModel.fromJson(Map<String, dynamic> json) {
    final passengerCoordinates = passengerCurrentCoordinates(json);
    return BookingModel(
      // Endpoints are inconsistent about the ride's identifier key: some return
      // `id`, others `_id`, `ride_id` or `booking_id`. Only checking `id` and
      // `booking_id` left stringId null on those payloads, and callers then fell
      // back to the legacy int id -- which is 0 for a Mongo ObjectId. That's how
      // "ride_id=0" reached /calls/start and produced a 500.
      id: json['id'] is int
          ? json['id']
          : int.tryParse(_firstId(json) ?? '') ?? 0,
      stringId: _firstId(json),
      pickupLat: _toDouble(json['pickup_lat']),
      pickupLng: _toDouble(json['pickup_lng']),
      dropoffLat: _toDouble(json['dropoff_lat']),
      dropoffLng: _toDouble(json['dropoff_lng']),
      pickupAddress: json['pickup_address']?.toString() ?? '',
      destinationAddress:
          json['dropoff_address']?.toString() ??
          json['destination_address']?.toString() ??
          '',
      pickupTitle:
          json['pickup_title']?.toString() ??
          json['pickup_address']?.toString() ??
          'Pickup',
      pickupSpot: PickupSpot.fromRideJson(json),
      pickupStopCheck: PickupStopCheck.fromRideJson(json),
      dropoffSpot: DropoffSpot.fromRideJson(json),
      destinationTitle:
          json['destination_title']?.toString() ??
          json['dropoff_address']?.toString() ??
          json['destination_address']?.toString() ??
          'Destination',
      estimatedDistance: _toDouble(
        json['estimated_distance_km'] ??
            json['total_distance']?.toString().replaceAll(
              RegExp(r'[^0-9.]'),
              '',
            ) ??
            json['estimated_distance'],
      ),
      estimatedTime:
          json['estimated_duration_min']?.toString() ??
          json['total_time']?.toString() ??
          json['estimated_time']?.toString() ??
          '0',
      // No fabricated ETA: absent means unknown, and the UI hides it.
      pickupTime:
          json['time_from_pickup']?.toString() ??
          json['pickup_time']?.toString() ??
          '',
      driverEarningEstimate: _estimate(json),
      driverEarningEstimateDelta: _num(json['driver_earning_estimate_delta']),
      // Absent payment method stays empty (the ride cards hide it) rather
      // than claiming 'Wallet'.
      paymentMethod: json['payment_method']?.toString() ?? '',
      // Real field the backend now returns on the ride object itself — the
      // passenger's actual selected product (e.g. "Riden SUV"), not a
      // driver's own static vehicle. product_name/vehicle_category are
      // authoritative; the req_vehicle*/car_type guesses below are legacy
      // fallbacks kept in case an older backend response lacks them.
      carType:
          json['product_name']?.toString() ??
          json['car_type']?.toString() ??
          json['vehicle_category']?.toString() ??
          json['req_vehicle_category']?.toString() ??
          (json['req_vehicle'] != null
              ? json['req_vehicle']['category']?.toString()
              : null) ??
          (json['req_vehicle_type'] != null
              ? json['req_vehicle_type']['category']?.toString()
              : null) ??
          (json['requested_vehicle_type'] != null
              ? json['requested_vehicle_type']['category']?.toString()
              : null) ??
          'Standard Car',
      mainCategory:
          (json['req_vehicle'] != null
              ? json['req_vehicle']['main_category']?.toString()
              : null) ??
          (json['req_vehicle_type'] != null
              ? json['req_vehicle_type']['main_category']?.toString()
              : null) ??
          (json['requested_vehicle_type'] != null
              ? json['requested_vehicle_type']['main_category']?.toString()
              : null) ??
          // No class sent (the current API never sends one): empty,
          // so the route card hides the chip instead of inventing
          // a "Standard" class next to the real product.
          '',
      capacity:
          (json['req_vehicle'] != null
              ? json['req_vehicle']['capacity']?.toString()
              : null) ??
          (json['req_vehicle_type'] != null
              ? json['req_vehicle_type']['capacity']?.toString()
              : null) ??
          (json['requested_vehicle_type'] != null
              ? json['requested_vehicle_type']['capacity']?.toString()
              : null) ??
          '',
      carImage: _formatImageUrl(
        json['product_icon_url']?.toString() ??
            json['req_vehicle_image']?.toString() ??
            (json['req_vehicle'] != null
                ? json['req_vehicle']['image_path']?.toString()
                : null) ??
            (json['req_vehicle_type'] != null
                ? json['req_vehicle_type']['image_path']?.toString()
                : null) ??
            (json['requested_vehicle_type'] != null
                ? json['requested_vehicle_type']['image']?.toString()
                : null) ??
            '',
      ),
      status: json['status']?.toString() ?? 'pending',
      driverEarning: _num(json['driver_earning']),
      tip: _num(json['tip']) ?? _num(json['tip_amount']),
      tolls: _num(json['tolls']),
      actualDurationMin: json['actual_duration_min'] == null
          ? null
          : _toDouble(json['actual_duration_min']),
      actualDistanceKm: json['actual_distance_km'] == null
          ? null
          : _toDouble(json['actual_distance_km']),
      currencySymbol: _currencySymbol(json),
      stops: RideStopModel.listFrom(json['stops']),
      stopCountHint: _int(json['stop_count']) ?? 0,
      routeChangeCount: _int(json['route_change_count']),
      destinationChangeCount: _int(json['destination_change_count']),
      endedAt:
          _date(json['completed_at']) ??
          _date(json['early_ended_at']) ??
          _date(json['ended_at']),
      cancelledAt: _date(json['cancelled_at']) ?? _date(json['updated_at']),
      scheduledAt: ScheduledPickup.parse(json['scheduled_at']),
      ridePrefs: PassengerRidePrefs.fromRideJson(json),
      risk: OfferRisk.fromJson(json),
      driverOffer: DriverOfferInfo.fromJson(json['driver_offer']),
      rideIsClassUpgrade: json['is_class_upgrade'] == true,
      pickupPinRequired: json['pickup_pin_required'] is bool
          ? json['pickup_pin_required'] as bool
          : null,
      swapped: json['swapped'] == true,
      pickupPinReason: _text(json['pickup_pin_reason']),
      matchedCategory: _text(json['matched_category']),
      productName: _text(json['product_name']),
      requestedCategory: _text(json['vehicle_category']),
      pickupDistanceStr: json['distance_from_pickup']?.toString(),
      destinationDistanceStr: json['total_distance']?.toString(),
      passengerCurrentLat: passengerCoordinates?.$1,
      passengerCurrentLng: passengerCoordinates?.$2,
      vehicleId: _parseVehicleId(json),
      passenger: PassengerModel.fromJson(displayPassengerJson(json)),
    );
  }

  /// First usable ride identifier across the key names the API actually uses.
  /// Returns null only when the payload carries no identifier at all.
  static String? _firstId(Map<String, dynamic> json) {
    for (final key in ['id', '_id', 'ride_id', 'booking_id']) {
      final v = json[key];
      if (v == null) continue;
      final s = v.toString().trim();
      // '0' is the legacy int-id sentinel, not a real ride.
      if (s.isEmpty || s == '0' || s == 'null') continue;
      return s;
    }
    return null;
  }

  static String? _text(Object? v) {
    final s = v?.toString().trim() ?? '';
    return s.isEmpty || s == 'null' ? null : s;
  }

  static int? _int(Object? v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim());
    return null;
  }

  /// The API writes UTC; a timestamp without a zone is read as UTC.
  static DateTime? _date(Object? v) {
    final s = _text(v);
    if (s == null) return null;
    final zoned = RegExp(r'(Z|[+-]\d\d:?\d\d)$').hasMatch(s);
    return DateTime.tryParse(zoned || !s.contains('T') ? s : '${s}Z');
  }

  static double _toDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0.0;
    return 0.0;
  }

  static String _formatImageUrl(String url) {
    if (url.isEmpty) return url;
    if (url.startsWith('http://') || url.startsWith('https://')) return url;
    // Relative paths resolve against our own API, not the legacy
    // api.itimium.com.pk host (a foreign server this app predates).
    final root = ApiConstants.baseUrl.replaceAll('/auth', '');
    return url.startsWith('/') ? '$root$url' : '$root/$url';
  }

  /// `vehicle_id` (else the legacy `vehicle_id_candidate`) kept as a string.
  static String? _parseVehicleId(Map<String, dynamic> json) {
    for (final key in ['vehicle_id', 'vehicle_id_candidate']) {
      final s = json[key]?.toString().trim();
      if (s == null || s.isEmpty || s == '0' || s == 'null') continue;
      return s;
    }
    return null;
  }
}

class PassengerModel {
  final int id;
  final String name;
  final String email;
  final String phone;
  final String profilePicture;
  final double rating;
  final bool isThirdParty;

  String get avatarUrl => profilePicture;

  // Switched to positional parameters to resolve constructor matching issues
  PassengerModel(
    this.id,
    this.name,
    this.email,
    this.phone,
    this.profilePicture,
    this.rating,
    this.isThirdParty,
  );

  factory PassengerModel.fromJson(Map<String, dynamic> json) {
    return PassengerModel(
      json['id'] is int
          ? json['id']
          : int.tryParse(json['id']?.toString() ?? '0') ?? 0,
      json['name']?.toString() ??
          ((json['first_name'] != null || json['last_name'] != null)
              ? "${json['first_name'] ?? ''} ${json['last_name'] ?? ''}".trim()
              : 'Passenger'),
      json['email']?.toString() ?? '',
      json['phone']?.toString() ?? '',
      json['profile_picture']?.toString() ??
          json['avatar_url']?.toString() ??
          '',
      // 0 = no rating yet; the cards hide it. A fabricated 4.2 looked real.
      _toDouble(json['rating'], 0.0),
      json['_is_third_party'] == true,
    );
  }

  static double _toDouble(dynamic value, [double defaultValue = 0.0]) {
    if (value == null) return defaultValue;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? defaultValue;
    return defaultValue;
  }
}
