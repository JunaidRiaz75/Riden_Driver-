import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/Ride/ride_detail_cards.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/models/pickup_move.dart';
import 'package:riden_driver_app/models/pickup_stop_check.dart';
import 'package:riden_driver_app/services/pickup_move_api.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/main_action_button.dart';
import 'package:riden_driver_app/widgets/pickup_hazard_box.dart';
import 'package:riden_driver_app/widgets/pickup_move_map.dart';

/// "Ask rider to move": the driver picks a nearby point where the car can
/// stop (the server's safer spot is pre-selected when it has one; a tap on
/// the map picks another, never more than 150 m from the current pickup), a
/// reason and an optional note, then sends it. Pops with the send result
/// (null when closed without sending).
class PickupMoveSheet extends StatefulWidget {
  const PickupMoveSheet({
    super.key,
    required this.pickupLat,
    required this.pickupLng,
    required this.loadSuggestion,
    required this.onSend,
    this.hazards = const [],
    this.mapBuilder,
  });

  static const sheetKey = ValueKey('pickup-move-sheet');
  static const mapKey = ValueKey('pickup-move-map');
  static const pointKey = ValueKey('pickup-move-point');
  static const tooFarKey = ValueKey('pickup-move-too-far');
  static const noteKey = ValueKey('pickup-move-note');
  static const sendKey = ValueKey('pickup-move-send');
  static const errorKey = ValueKey('pickup-move-error');
  static ValueKey<String> reasonKey(PickupMoveReason r) =>
      ValueKey('pickup-move-reason-${r.wire}');

  final double pickupLat;
  final double pickupLng;

  /// The ride's known hazards (picks the default reason).
  final List<PickupHazard> hazards;
  final Future<PickupMoveSuggestResult> Function() loadSuggestion;
  final Future<PickupMoveSendResult> Function(PickupMoveDraft draft) onSend;

  /// Null: the real Mapbox map.
  final PickupMoveMapBuilder? mapBuilder;

  static Future<PickupMoveSendResult?> show(
    BuildContext context, {
    required double pickupLat,
    required double pickupLng,
    required Future<PickupMoveSuggestResult> Function() loadSuggestion,
    required Future<PickupMoveSendResult> Function(PickupMoveDraft) onSend,
    List<PickupHazard> hazards = const [],
    PickupMoveMapBuilder? mapBuilder,
  }) => showModalBottomSheet<PickupMoveSendResult>(
    context: context,
    isScrollControlled: true,
    // The map takes drags; the sheet closes from its X or a tap outside.
    enableDrag: false,
    backgroundColor: Colors.transparent,
    builder: (_) => PickupMoveSheet(
      pickupLat: pickupLat,
      pickupLng: pickupLng,
      loadSuggestion: loadSuggestion,
      onSend: onSend,
      hazards: hazards,
      mapBuilder: mapBuilder,
    ),
  );

  @override
  State<PickupMoveSheet> createState() => _PickupMoveSheetState();
}

class _PickupMoveSheetState extends State<PickupMoveSheet> {
  final _note = TextEditingController();
  bool _loading = true;
  bool _sending = false;
  bool _tooFar = false;
  bool _reasonTouched = false;
  String? _error;
  LatLng? _chosen;
  String? _road;
  PickupSafePoint? _suggested;
  late PickupMoveReason _reason = PickupMoveReason.defaultFor(widget.hazards);

  // The server's current pickup once the suggestion says where it is (the
  // 150 m rule is measured from it); until then the ride's own point.
  late double _pickupLat = widget.pickupLat;
  late double _pickupLng = widget.pickupLng;

  LatLng get _pickup => LatLng(_pickupLat, _pickupLng);

  double _distanceTo(LatLng p) => PickupMoveRules.distanceM(
    _pickupLat,
    _pickupLng,
    p.latitude,
    p.longitude,
  );

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    PickupMoveSuggestResult? r;
    try {
      r = await widget.loadSuggestion();
    } catch (_) {}
    if (!mounted) return;
    if (r != null && r.notSupported) {
      // An older server: no "ask to move" for this ride.
      Navigator.of(context).pop(
        const PickupMoveSendResult(
          PickupMoveSendStatus.notSupported,
          message: "Asking the rider to move isn't available for this ride.",
        ),
      );
      return;
    }
    final s = r?.suggestion;
    setState(() {
      _loading = false;
      final pLat = s?.pickupLat;
      final pLng = s?.pickupLng;
      if (pLat != null && pLng != null && _chosen == null) {
        _pickupLat = pLat;
        _pickupLng = pLng;
      }
      final safe = s?.safePoint;
      if (safe != null &&
          PickupMoveRules.withinReach(
            _pickupLat,
            _pickupLng,
            safe.lat,
            safe.lng,
          )) {
        _suggested = safe;
        if (_chosen == null) {
          _chosen = LatLng(safe.lat, safe.lng);
          _road = safe.road;
        }
      }
      if (!_reasonTouched && s != null && s.hazards.isNotEmpty) {
        _reason = PickupMoveReason.defaultFor(s.hazards);
      }
    });
  }

  void _onMapTap(LatLng p) {
    setState(() {
      _error = null;
      if (_distanceTo(p) > PickupMoveRules.maxDistanceM) {
        _tooFar = true;
        return;
      }
      _tooFar = false;
      _chosen = p;
      final s = _suggested;
      _road = s != null && s.lat == p.latitude && s.lng == p.longitude
          ? s.road
          : null;
    });
  }

  Future<void> _send() async {
    final p = _chosen;
    if (p == null || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    final draft = PickupMoveDraft(
      lat: p.latitude,
      lng: p.longitude,
      road: _road,
      reason: _reason,
      note: _note.text,
    );
    PickupMoveSendResult r;
    try {
      r = await widget.onSend(draft);
    } catch (_) {
      r = const PickupMoveSendResult(
        PickupMoveSendStatus.failed,
        message: "Couldn't send. Try again.",
      );
    }
    if (!mounted) return;
    if (r.status == PickupMoveSendStatus.sent ||
        r.status == PickupMoveSendStatus.notSupported) {
      Navigator.of(context).pop(r);
      return;
    }
    setState(() {
      _sending = false;
      _error = r.message;
      if (r.status == PickupMoveSendStatus.tooFar) _tooFar = true;
    });
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = RideCardPalette(context);
    final inset = MediaQuery.of(context).viewInsets.bottom;
    final maxH = MediaQuery.of(context).size.height * 0.92;
    final suggested = _suggested;
    final spec = PickupMoveMapSpec(
      pickup: _pickup,
      chosen: _chosen,
      suggested: suggested == null
          ? null
          : LatLng(suggested.lat, suggested.lng),
      onTap: _onMapTap,
    );
    final map = (widget.mapBuilder ?? PickupMoveMap.builder)(context, spec);
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: Container(
        key: PickupMoveSheet.sheetKey,
        constraints: BoxConstraints(maxHeight: maxH),
        decoration: BoxDecoration(
          color: context.sheetBackground,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28.r)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20.w, 16.h, 20.w, 16.h),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(p),
                SizedBox(height: 12.h),
                ClipRRect(
                  borderRadius: BorderRadius.circular(16.r),
                  child: SizedBox(
                    key: PickupMoveSheet.mapKey,
                    height: 240.h,
                    child: map,
                  ),
                ),
                SizedBox(height: 10.h),
                _pointLine(p),
                SizedBox(height: 14.h),
                _label(p, 'Reason'),
                SizedBox(height: 8.h),
                _reasons(p),
                SizedBox(height: 14.h),
                TextField(
                  key: PickupMoveSheet.noteKey,
                  controller: _note,
                  maxLength: PickupMoveRules.maxNoteChars,
                  maxLines: 2,
                  minLines: 1,
                  style: GoogleFonts.poppins(
                    color: p.textPrimary,
                    fontSize: 13.5.sp,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Note for the rider (optional)',
                    hintStyle: GoogleFonts.poppins(
                      color: p.textSecondary,
                      fontSize: 13.sp,
                    ),
                    filled: true,
                    fillColor: p.cardAlt,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12.r),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                if (_error != null) ...[
                  SizedBox(height: 4.h),
                  Text(
                    _error!,
                    key: PickupMoveSheet.errorKey,
                    style: GoogleFonts.poppins(
                      color: RideCardPalette.red,
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
                SizedBox(height: 12.h),
                MainActionButton(
                  key: PickupMoveSheet.sendKey,
                  text: 'Send to rider',
                  onTap: _send,
                  isEnabled: _chosen != null && !_sending,
                  isLoading: _sending,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(RideCardPalette p) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Ask rider to move',
              style: GoogleFonts.poppins(
                color: p.textPrimary,
                fontSize: 17.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(height: 2.h),
            Text(
              'Tap the map where your car can stop '
              '(within ${PickupMoveRules.maxDistanceM.round()} m).',
              style: GoogleFonts.poppins(
                color: p.textSecondary,
                fontSize: 12.5.sp,
              ),
            ),
          ],
        ),
      ),
      IconButton(
        tooltip: 'Close',
        onPressed: () => Navigator.of(context).pop(),
        icon: Icon(Icons.close_rounded, color: p.textSecondary),
      ),
    ],
  );

  Widget _label(RideCardPalette p, String text) => Text(
    text.toUpperCase(),
    style: GoogleFonts.poppins(
      color: p.textSecondary,
      fontSize: 10.sp,
      letterSpacing: 1.4,
      fontWeight: FontWeight.w600,
    ),
  );

  Widget _pointLine(RideCardPalette p) {
    final ink = p.dark ? pickupWarningAmber : pickupWarningInkLight;
    if (_tooFar) {
      return Text(
        'Too far: pick a spot within '
        '${PickupMoveRules.maxDistanceM.round()} m of the pickup',
        key: PickupMoveSheet.tooFarKey,
        style: GoogleFonts.poppins(
          color: ink,
          fontSize: 13.sp,
          fontWeight: FontWeight.w600,
        ),
      );
    }
    final c = _chosen;
    final String text;
    if (c == null) {
      text = _loading
          ? 'Finding a safer spot nearby…'
          : 'Tap the map to choose where to meet';
    } else {
      final m = _distanceTo(c).round();
      final road = _road;
      text = road == null
          ? 'Meet here · $m m from the pickup'
          : 'Meet at $road · $m m from the pickup';
    }
    return Row(
      children: [
        Icon(
          c == null ? Icons.touch_app_outlined : Icons.place_rounded,
          size: 18,
          color: c == null ? p.textSecondary : ink,
        ),
        SizedBox(width: 6.w),
        Expanded(
          child: Text(
            text,
            key: PickupMoveSheet.pointKey,
            style: GoogleFonts.poppins(
              color: c == null ? p.textSecondary : p.textPrimary,
              fontSize: 13.5.sp,
              fontWeight: c == null ? FontWeight.w400 : FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  Widget _reasons(RideCardPalette p) => Wrap(
    spacing: 8.w,
    runSpacing: 8.h,
    children: [
      for (final r in PickupMoveReason.values)
        ChoiceChip(
          key: PickupMoveSheet.reasonKey(r),
          label: Text(r.label),
          selected: _reason == r,
          showCheckmark: false,
          labelStyle: GoogleFonts.poppins(
            color: _reason == r ? Colors.white : p.textPrimary,
            fontSize: 12.5.sp,
            fontWeight: FontWeight.w600,
          ),
          selectedColor: RideCardPalette.blueSoft,
          backgroundColor: p.cardAlt,
          side: BorderSide(
            color: _reason == r ? RideCardPalette.blueSoft : p.border,
          ),
          onSelected: (_) => setState(() {
            _reason = r;
            _reasonTouched = true;
          }),
        ),
    ],
  );
}
