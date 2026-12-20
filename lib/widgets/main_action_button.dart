import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import 'gradient_glow_border.dart';

class MainActionButton extends StatelessWidget {
  final String text;
  final VoidCallback onTap;
  final bool isOffline;
  final bool isRequesting;
  final bool isOnline;
  final bool isMoving;
  // iOS-recording-indicator style pulsing dot — signals "this bar is live
  // and updating", not a static label. Used for the online/moving status
  // pill and the active-ride nav bar.
  final bool showLiveDot;
  // When false, renders dimmed and ignores taps — used while the driver
  // hasn't yet reached the proximity gate for Arrive/Drop Off.
  final bool isEnabled;
  // Shows a small spinner in place of the label and ignores taps — used
  // while an action (e.g. accepting a ride request) is awaiting the
  // backend, so the driver can't fire a second tap mid-request.
  final bool isLoading;

  const MainActionButton({
    super.key,
    required this.text,
    required this.onTap,
    this.isOffline = false,
    this.isRequesting = false,
    this.isOnline = false,
    this.isMoving = false,
    this.showLiveDot = false,
    this.isEnabled = true,
    this.isLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color buttonBg = isOffline
        ? Colors.transparent
        : (isRequesting
              ? RidenColors.buttonBlueActive
              : RidenColors.buttonBlueBg);

    // Immediate tap feedback for this screen's main action — Go
    // Online/Offline, Accept, Arrive, Start Ride, Complete/Drop Off all
    // route through this one widget. Separate from (and earlier than) any
    // outcome sound's own haptic, which only fires once the action's
    // result is back from the backend.
    void onTapWithFeedback() {
      HapticFeedback.mediumImpact();
      onTap();
    }

    return GestureDetector(
      onTap: (isEnabled && !isLoading) ? onTapWithFeedback : null,
      child: Opacity(
        opacity: isEnabled ? 1.0 : 0.45,
        child: Container(
          height: 48,
          decoration: BoxDecoration(), // Shadows handled by GradientGlowBorder
          child: _buildBody(buttonBg, isDark),
        ),
      ),
    );
  }

  Widget _buildBody(Color buttonBg, bool isDark) {
    // "You're Online" deliberately skips the big animated glow border used
    // by the other states below — it should read as prominent through its
    // own fill colour, not a halo spreading past the button's edges. Its
    // (very subtle) depth comes from a tight boxShadow in _buildContent
    // instead.
    if (isOffline || isMoving) {
      final List<Color> colors = isOffline
          ? [
              RidenColors.primaryBlue,
              RidenColors.accentCyan,
              Colors.white,
              RidenColors.primaryBlue,
              RidenColors.warningGold,
              RidenColors.primaryBlue,
            ]
          : [
              const Color(0xBF4A54E5),
              const Color(0xBFA73026),
              Colors.white,
              const Color(0xFF33CE81),
              const Color(0xBF4A54E5),
            ];

      return GradientGlowBorder(
        config: BorderConfig(
          borderRadius: BorderRadius.circular(24.r),
          colors: colors,
          thickness: 2,
          blurRadius: 16.r,
          spreadRadius: 9.r,
          glowOpacity: 0.6,
          animate: true,
          animationDuration: const Duration(seconds: 5),
          animationCurve: Curves.easeInOut,
        ),
        child: _buildContent(buttonBg, isDark),
      );
    }

    return _buildContent(buttonBg, isDark);
  }

  Widget _buildContent(Color buttonBg, bool isDark) {
    // "You're Online" fill: a single flat colour, not a gradient — a
    // diagonal two-tone fill on a short, wide pill reads as one side lit
    // and the other dark rather than "depth", which is exactly the
    // mismatch this replaced. Flat colour means both edges always match.
    const Color onlineFillColor = RidenColors.primaryBlue;

    return Stack(
      children: [
        Positioned.fill(
          child: Padding(
            padding: (isOffline || isOnline || isMoving)
                ? EdgeInsets.all(0.r)
                : EdgeInsets.zero,
            // A shadow on the inner Container below would be clipped away by
            // the ClipRRect that wraps it — shadows draw outside their own
            // box, and ClipRRect hard-cuts anything past that edge. This
            // outer, unfilled Container sits outside that clip purely to
            // carry a tight, subtle shadow for "You're Online" — small blur,
            // no spread, so it reads as slight depth right at the edge
            // rather than a halo bleeding past it.
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24.r),
                boxShadow: isOnline
                    ? [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.35),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ]
                    : null,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24.r),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                  child: Container(
                    decoration: BoxDecoration(
                      color: (isOffline || isOnline || isMoving)
                          ? (isOffline
                                ? null // filled by gradient below instead
                                : (isOnline
                                      ? onlineFillColor
                                      : (isDark
                                            ? Colors.black.withValues(alpha: 0.8)
                                            : const Color(0xFF013A85))))
                          : buttonBg,
                      gradient: isOffline
                          ? LinearGradient(
                              colors: [
                                RidenColors.successGreen,
                                Color(0xFF0F4128),
                              ],
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                            )
                          : null,
                      border: (!isOffline && !isOnline && !isMoving)
                          ? Border.all(
                              color: Colors.white.withValues(alpha: 0.2),
                              width: 1.5,
                            )
                          : null,
                      borderRadius: BorderRadius.circular(24.r),
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16.w),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (isOffline)
                            Icon(
                              Icons.sensors_rounded,
                              color: RidenColors.textPrimary,
                              size: 28.sp,
                            ),
                          if (isOffline) SizedBox(width: 12.w),
                          if (showLiveDot) ...[
                            const _PulsingDot(),
                            SizedBox(width: 8.w),
                          ],
                          if (isLoading) ...[
                            SizedBox(
                              width: 18.sp,
                              height: 18.sp,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: RidenColors.textPrimary,
                              ),
                            ),
                            SizedBox(width: 10.w),
                          ],
                          Flexible(
                            // Solid, single-color label everywhere — no
                            // multi-color gradient shader on the online/moving
                            // text.
                            child: Text(
                              isLoading ? 'Accepting...' : text,
                              style: isRequesting
                                  ? AppTypography.button(
                                      RidenColors.textPrimary,
                                    )
                                  : GoogleFonts.outfit(
                                      color: RidenColors.textPrimary,
                                      fontSize: 14.sp,
                                      fontWeight: FontWeight.w600,
                                    ),
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Small breathing dot — the same visual language as iOS's camera/screen
/// recording indicator, signalling "this bar is live" at a glance.
class _PulsingDot extends StatefulWidget {
  const _PulsingDot();

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(
        begin: 0.35,
        end: 1.0,
      ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut)),
      child: Container(
        width: 8,
        height: 8,
        decoration: const BoxDecoration(
          color: Color(0xFFFF4D4D),
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}
