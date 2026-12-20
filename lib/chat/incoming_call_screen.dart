import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/chat/call_service.dart';
import 'package:riden_driver_app/chat/call_sheet.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

/// Full-screen incoming-call UI for the driver: rings (call sound + vibration)
/// until the driver accepts or declines. Accept → POST /calls/accept, Decline →
/// POST /calls/reject.
class IncomingCallScreen extends StatefulWidget {
  final String callId;
  final String callerName;

  /// Needed because /calls/accept and /calls/reject expect ride_id alongside
  /// call_id. Comes straight off the /calls/incoming payload.
  final String rideId;

  const IncomingCallScreen({
    super.key,
    required this.callId,
    this.callerName = 'Passenger',
    this.rideId = '',
  });

  /// The call id of the ringing screen currently shown, if any. The same
  /// call reaches the app through the 2 s poll, the driver socket AND an
  /// FCM push, each of which used to stack its own ringing screen — and
  /// popping a leftover one then rejectCall'd the live call. One shared
  /// gate: before pushing this screen, check [isShowing].
  static String? activeCallId;

  static bool isShowing(String callId) =>
      activeCallId != null && (callId.isEmpty || activeCallId == callId);

  static final StreamController<String> _endedCalls =
      StreamController<String>.broadcast();

  /// The server ended [callId] before the driver answered: the rider hung
  /// up (`call_ended`) or the ring window ran out (`call_timeout`). Closes
  /// the ringing screen for that call, if it is up.
  static void callEndedRemotely(String callId) {
    if (callId.isEmpty) return;
    _endedCalls.add(callId);
  }

  /// Safety net when no end frame arrives (socket down): the server gives
  /// up on an unanswered call after 45 s, so a ring past this is a dead call.
  static const Duration ringLimit = Duration(seconds: 60);

  @override
  State<IncomingCallScreen> createState() => _IncomingCallScreenState();
}

class _IncomingCallScreenState extends State<IncomingCallScreen> {
  final _svc = CallService();
  Timer? _ring;
  Timer? _ringLimit;
  StreamSubscription<String>? _endSub;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    IncomingCallScreen.activeCallId = widget.callId;
    RidenSnackbar.startCallSound();
    _ring = Timer.periodic(const Duration(milliseconds: 1500), (_) {
      HapticFeedback.mediumImpact();
    });
    _endSub = IncomingCallScreen._endedCalls.stream.listen((id) {
      if (id == widget.callId) _endedElsewhere();
    });
    _ringLimit = Timer(IncomingCallScreen.ringLimit, _endedElsewhere);
  }

  void _stopRing() {
    _ring?.cancel();
    _ring = null;
    _ringLimit?.cancel();
    _ringLimit = null;
    RidenSnackbar.stopCallSound();
  }

  /// The call is over on the server (rider hung up, or it timed out): stop
  /// ringing, keep it as a missed call and close this screen. No reject is
  /// sent — there is nothing left to reject. Removes this route wherever it
  /// is in the stack (Get.back() would close a toast on top instead).
  void _endedElsewhere() {
    if (_busy) return;
    _busy = true;
    _stopRing();
    _recordMissedCall();
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) {
      Navigator.of(context).removeRoute(route);
    }
  }

  Future<void> _accept() async {
    if (_busy) return;
    _busy = true;
    _stopRing();
    await _svc.acceptCall(widget.callId, rideId: widget.rideId);
    if (!mounted) return;
    Get.back();
    // Open the real in-call screen instead of just closing the ringing UI —
    // accepting used to silently drop the call (nothing kept it on screen).
    showModalBottomSheet(
      context: Get.context!,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      isDismissible: false,
      enableDrag: false,
      builder: (ctx) => CallSheet(
        callId: widget.callId,
        // Must carry rideId through: /calls/end expects it, so without this the
        // answered call could never be closed and would block the next one.
        rideId: widget.rideId,
        passengerName: widget.callerName,
        onEndCall: () => Navigator.pop(ctx),
        onBackPressed: () => Navigator.pop(ctx),
        swipeDismissible: false,
      ),
    );
  }

  Future<void> _reject() async {
    if (_busy) return;
    _busy = true;
    _stopRing();
    _recordMissedCall();
    await _svc.rejectCall(widget.callId, rideId: widget.rideId);
    if (mounted) Get.back();
  }

  void _recordMissedCall() {
    if (Get.isRegistered<BookingController>()) {
      Get.find<BookingController>().recordMissedIncomingCall(
        widget.rideId,
        widget.callId,
      );
    }
  }

  @override
  void dispose() {
    _endSub?.cancel();
    if (IncomingCallScreen.activeCallId == widget.callId) {
      IncomingCallScreen.activeCallId = null;
    }
    _stopRing();
    // Dismissed without answering (back gesture, route popped elsewhere). Tell
    // the server, or the call sits at "ringing" forever and the next call to
    // this passenger is refused with 409. _busy is already true if accept or
    // reject ran, so this only fires for a genuinely unhandled dismissal.
    if (!_busy && widget.callId.isNotEmpty) {
      _recordMissedCall();
      _svc.rejectCall(widget.callId, rideId: widget.rideId);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: isDark
          ? const Color(0xFF100D30)
          : const Color(0xFFE7EFFC),
      body: SafeArea(
        child: Column(
          children: [
            const Spacer(flex: 2),
            CircleAvatar(
              radius: 60,
              backgroundColor: Colors.white,
              child: Icon(Icons.person, size: 64, color: Colors.black45),
            ),
            SizedBox(height: 24.h),
            Text(
              widget.callerName,
              style: AppTypography.h1(isDark ? Colors.white : Colors.black),
            ),
            SizedBox(height: 8.h),
            Text(
              'Incoming call…',
              style: AppTypography.bodyMedium(
                isDark ? Colors.white70 : Colors.black54,
              ),
            ),
            const Spacer(flex: 3),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 50.w),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _btn(
                    Icons.call_end,
                    const Color(0xFFEA4242),
                    'Decline',
                    _reject,
                  ),
                  _btn(Icons.call, const Color(0xFF26A766), 'Accept', _accept),
                ],
              ),
            ),
            const Spacer(flex: 1),
          ],
        ),
      ),
    );
  }

  Widget _btn(IconData icon, Color color, String label, VoidCallback onTap) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: onTap,
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            child: Icon(icon, color: Colors.white, size: 32.sp),
          ),
        ),
        SizedBox(height: 10.h),
        Text(
          label,
          style: AppTypography.label(isDark ? Colors.white : Colors.black),
        ),
      ],
    );
  }
}
