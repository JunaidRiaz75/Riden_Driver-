import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/widgets/driver_avatar.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/glass_container.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/chat/call_service.dart';
import 'package:riden_driver_app/chat/call_audio_service.dart';

class CallSheet extends StatefulWidget {
  /// Ride id for the call. Empty disables backend call signaling. Ignored
  /// when [callId] is already set (an incoming call we just accepted).
  final String rideId;

  /// Set when this sheet is opening for a call that's already ringing/
  /// accepted (we answered an incoming call) — skips POST /calls/start and
  /// joins the audio channel immediately instead.
  final String? callId;
  final String passengerName;
  final String? passengerAvatar;
  final VoidCallback onEndCall;
  final VoidCallback onBackPressed;
  final VoidCallback? onDismiss;

  /// False when the caller opened this via showModalBottomSheet with
  /// isDismissible/enableDrag already false (an accepted call must not be
  /// swiped away by accident) — without this, the handle's own independent
  /// gesture detector called onBackPressed regardless, silently bypassing
  /// that protection. Defaults true to match every other caller unchanged.
  final bool swipeDismissible;

  const CallSheet({
    super.key,
    this.rideId = '',
    this.callId,
    required this.passengerName,
    this.passengerAvatar,
    required this.onEndCall,
    required this.onBackPressed,
    this.onDismiss,
    this.swipeDismissible = true,
  });

  @override
  State<CallSheet> createState() => _CallSheetState();
}

class _CallSheetState extends State<CallSheet> {
  final CallService _svc = CallService();
  final CallAudioService _audio = CallAudioService.instance;
  String? _callId;
  bool _connected = false;
  bool _muted = false;
  bool _speakerOn = true;
  String? _audioError;
  bool _ended = false;

  @override
  void initState() {
    super.initState();
    _audio
      ..onRemoteJoined = () {
        if (mounted) setState(() => _connected = true);
      }
      ..onRemoteLeft = () {
        if (mounted) _end(remoteEnded: true);
      }
      ..onJoinFailed = (reason) {
        if (mounted) setState(() => _audioError = reason);
      };

    if (widget.callId != null && widget.callId!.isNotEmpty) {
      _callId = widget.callId;
      _audio.join(_callId!);
    } else if (widget.rideId.isNotEmpty) {
      _svc.startCall(widget.rideId).then((id) {
        if (id != null && !mounted) {
          // Sheet closed before the call was created: dispose() ran with
          // _callId still null, so nothing else will ever end this call —
          // the passenger would stay "on another call" (409) forever.
          _svc.endCall(id, rideId: widget.rideId);
          return;
        }
        _callId = id;
        if (id != null && mounted) _audio.join(id);
      });
    }
  }

  @override
  void dispose() {
    // Dismissing the sheet (swipe-down, back button, navigating away) must still
    // close the call on the server. Without this the record keeps ended_at:null
    // and the other party stays "on another call" forever — which is exactly the
    // 409 that blocked outgoing calls.
    if (!_ended && _callId != null) {
      _svc.endCall(_callId!, rideId: widget.rideId);
    }
    _audio.leave();
    super.dispose();
  }

  void _end({bool remoteEnded = false}) {
    if (_callId != null && !remoteEnded) {
      _svc.endCall(_callId!, rideId: widget.rideId);
    }
    _ended = true; // stops dispose() from ending it a second time
    _audio.leave();
    widget.onEndCall();
  }

  void _toggleMute() {
    setState(() => _muted = !_muted);
    _audio.setMuted(_muted);
  }

  void _toggleSpeaker() {
    setState(() => _speakerOn = !_speakerOn);
    _audio.setSpeaker(_speakerOn);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final passengerName = widget.passengerName;
    final passengerAvatar = widget.passengerAvatar;
    final onBackPressed = widget.onBackPressed;

    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.9,
          // Tablets: the same phone-width column as the rest of the app.
          maxWidth: TabletLayout.sheetMaxWidth(context),
        ),
        child: MediaQuery.removePadding(context: context, removeLeft: true, removeRight: true, child: Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: context.sheetBackground,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(30.r),
              topRight: Radius.circular(30.r),
            ),
          ),
          child: CustomPaint(
            painter: ConicBorderPainter(
              radius: 30,
              onlyTop: true,
              lightMode: Theme.of(context).brightness != Brightness.dark,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Drag Handle (also swipe-to-dismiss, when allowed)
                RidenDragHandle(
                  onDismiss: widget.swipeDismissible
                      ? widget.onDismiss ?? onBackPressed
                      : null,
                ),

                Flexible(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.symmetric(vertical: 20.h),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Back button row
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 20.w),
                          child: Row(
                            children: [
                              GestureDetector(
                                onTap: onBackPressed,
                                child: Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.1)
                                        : const Color(
                                            0xFFF0F0F0,
                                          ).withValues(alpha: 0.7),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: isDark
                                          ? Colors.white12
                                          : Colors.white,
                                    ),
                                  ),
                                  child: Icon(
                                    Icons.arrow_back,
                                    color: context.textPrimary,
                                    size: 20.sp,
                                  ),
                                ),
                              ),
                              const Spacer(),
                            ],
                          ),
                        ),
                        SizedBox(height: 30.h),

                        // Passenger Avatar
                        DriverAvatar(
                          radius: 80,
                          borderColor: RidenColors.primaryBlue,
                          borderWidth: 2,
                          imageUrl: passengerAvatar,
                        ),
                        SizedBox(height: 30.h),

                        // Passenger Name
                        Text(
                          passengerName,
                          style: AppTypography.h2(context.textPrimary),
                        ),
                        SizedBox(height: 10.h),

                        // Status
                        Text(
                          _audioError != null
                              ? 'Call connected — audio unavailable'
                              : (_connected
                                    ? 'Connected'
                                    : (widget.callId != null
                                          ? 'Connecting…'
                                          : 'Calling.....')),
                          style: AppTypography.bodyLarge(
                            _audioError != null
                                ? RidenColors.primaryBlue.withValues(alpha: 0.8)
                                : context.textSecondary,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        SizedBox(height: 50.h),

                        // Call Controls
                        GlassContainer(
                          radius: 20.r,
                          backgroundColor: RidenColors.containerGray.withValues(
                            alpha: 0.4,
                          ),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 20.w,
                              vertical: 15.h,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceAround,
                              children: [
                                _buildCallAction(
                                  _speakerOn
                                      ? Icons.volume_up
                                      : Icons.volume_off,
                                  context,
                                  onTap: _toggleSpeaker,
                                ),
                                _buildCallAction(
                                  Icons.videocam_outlined,
                                  context,
                                ),
                                _buildCallAction(
                                  _muted
                                      ? Icons.mic_off
                                      : Icons.mic_off_outlined,
                                  context,
                                  onTap: _toggleMute,
                                  active: _muted,
                                ),
                                // End Call button — always red
                                GestureDetector(
                                  onTap: _end,
                                  child: Container(
                                    width: 45,
                                    height: 45,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFFFF161F),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      Icons.call_end,
                                      color: Colors.white,
                                      size: 24.sp,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ).wrapWithPadding(horizontal: 40.w),
                        SizedBox(height: 40.h),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        )),
      ),
    );
  }

  Widget _buildCallAction(
    IconData icon,
    BuildContext context, {
    VoidCallback? onTap,
    bool active = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 45,
        height: 45,
        decoration: BoxDecoration(
          color: active
              ? RidenColors.primaryBlue
              : (isDark
                    ? Colors.white.withValues(alpha: 0.15)
                    : const Color(0xFFF0F0F0).withValues(alpha: 0.7)),
          shape: BoxShape.circle,
          border: Border.all(color: isDark ? Colors.white12 : Colors.white),
        ),
        child: Icon(
          icon,
          color: active ? Colors.white : context.textPrimary,
          size: 24.sp,
        ),
      ),
    );
  }
}

extension _GlassWrap on GlassContainer {
  Widget wrapWithPadding({double horizontal = 0, double vertical = 0}) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: horizontal, vertical: vertical),
      child: this,
    );
  }
}
