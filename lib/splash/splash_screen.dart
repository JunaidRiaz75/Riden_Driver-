import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/auth/driver_enrollment_screen.dart';
import 'package:riden_driver_app/auth/phone_verify_gate_screen.dart';
import 'package:riden_driver_app/auth/sign_in_screen.dart';
import 'package:riden_driver_app/auth/post_sign_in.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/home/home.dart';
import 'package:riden_driver_app/Registration/compliance_screen.dart';
import 'package:riden_driver_app/Registration/legal_terms_sheet.dart';
import 'package:riden_driver_app/features/onboarding/onboarding_service.dart';
import 'package:riden_driver_app/services/terms_service.dart';
import 'package:riden_driver_app/widgets/background_image.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/debug_log.dart';

class Splash extends StatefulWidget {
  const Splash({super.key});

  @override
  State<Splash> createState() => _SplashState();
}

class _SplashState extends State<Splash> {
  late AuthController _authController;

  @override
  void initState() {
    super.initState();

    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarBrightness: Brightness.light,
        statusBarIconBrightness: Brightness.dark,
      ),
    );

    _authController = Get.find<AuthController>();
    _navigateNext();
  }

  Future<void> _navigateNext() async {
    // Must await this before reading isLoggedIn.value — AuthController
    // loads it from SharedPreferences asynchronously in onInit(), so
    // reading it synchronously right here (as this used to) almost always
    // saw the false default and took the slow branch even for a returning
    // logged-in user.
    await _authController.ready;

    // Keep the branded frame briefly, but don't add a multi-second hold
    // before routing either a returning driver or a signed-out user.
    const delay = Duration(milliseconds: 300);
    Future.delayed(delay, () async {
      debugLog('🔄 Splash: Checking login state...');

      if (_authController.isLoggedIn.value) {
        // A driver who force-closed the app mid-registration (documents
        // still pending approval) previously landed straight back on
        // HomeScreen instead of the checklist showing what's left — the
        // actual upload progress was safe server-side the whole time, only
        // the client-side routing was losing track of it.
        if (!_authController.isApproved.value) {
          // The cached flag is stale by design — nothing updates it while
          // the app is closed. An admin may have approved this driver since
          // the last time the app ran, so confirm with the backend before
          // sending an already-approved driver back to the Compliance
          // screen for no reason.
          try {
            await _authController.refreshProfile().timeout(
              const Duration(seconds: 5),
            );
          } catch (e) {
            debugLog('Splash: profile refresh exceeded startup budget: $e');
          }
        } else {
          // An activated driver used to skip GET /users/me here; it is what
          // says an existing account still needs its mobile number verified
          // (needs_phone_verification). Bounded so a slow network can't hold
          // the splash; offline keeps the stored flag.
          try {
            await _authController.refreshProfile().timeout(
              const Duration(seconds: 5),
            );
          } catch (_) {}
        }
        // The mandatory mobile-number check comes before everything else —
        // except a ride already in progress, which resumes (the check shows
        // on the next launch, or when the server refuses a driver call).
        DriverState? resumeState;
        var resumeChecked = false;
        if (_authController.needsPhoneVerification.value) {
          resumeState = await _resumeRideState();
          resumeChecked = true;
          if (resumeState == null) {
            Get.off(
              () => const PhoneVerifyGateScreen(),
              duration: const Duration(milliseconds: 400),
            );
            return;
          }
        }
        // An auto-enrolled account that closed the app before giving its
        // city and photo: finish that first (it can't be on a ride yet).
        if (_authController.needsDriverOnboarding.value && !resumeChecked) {
          Get.off(
            () => const DriverEnrollmentScreen(),
            duration: const Duration(milliseconds: 400),
          );
          return;
        }
        debugLog('✅ Splash: User already logged in, navigating to HomeScreen');
        if (!resumeChecked) resumeState = await _resumeRideState();

        // A driver who still has onboarding steps to do resumes the
        // sequence at the first unfinished one. Drivers with everything
        // submitted stay on Approval Status until activation. A ride to
        // resume always wins.
        if (resumeState == null) {
          final progress = await OnboardingService.I.refresh(
            timeout: const Duration(seconds: 6),
          );
          final landing = OnboardingService.landing(
            needsDriverOnboarding: _authController.needsDriverOnboarding.value,
            progress: progress,
          );
          if (landing == OnboardingLanding.sequence) {
            Get.off(
              () => const ComplianceScreen(),
              duration: const Duration(milliseconds: 400),
            );
            return;
          }
          if (landing == OnboardingLanding.approvalStatus) {
            openApprovalStatusGate();
            return;
          }
        }

        // Ops can publish new terms with gating on. The status was only
        // ever read inside the registration sheet, so an existing driver
        // never saw a re-published version. Block Home until accepted.
        Map<String, dynamic>? terms;
        try {
          terms = await TermsService.getStatus();
        } catch (_) {}
        if (terms != null &&
            terms['requires_terms_acceptance'] == true &&
            terms['is_compliant'] != true &&
            resumeState == null) {
          Get.off(
            () => Scaffold(
              body: SafeArea(
                child: LegalTermsSheet(
                  onAccept: () async {
                    await TermsService.accept();
                    Get.off(() => HomeScreen(initialState: resumeState));
                  },
                ),
              ),
            ),
            duration: const Duration(milliseconds: 400),
          );
          return;
        }

        Get.off(
          () => HomeScreen(initialState: resumeState),
          duration: const Duration(milliseconds: 400),
        );
      } else {
        debugLog('❌ Splash: User not logged in, navigating to SignInScreen');
        Get.off(
          () => const SignInScreen(),
          duration: const Duration(seconds: 1),
        );
      }
    });
  }

  /// If the driver was mid-ride (accepted, heading to pickup, or already
  /// picked up) when the app got killed, resume straight into that screen
  /// instead of defaulting to Online/Offline — otherwise they'd silently
  /// stop seeing live tracking, chat and incoming-call alerts for a ride
  /// they're still actually on until they happened to notice and dig back
  /// in. `fetchActiveBooking` is a no-op (leaves currentBooking untouched)
  /// when there's nothing active, so this is safe to always call.
  Future<DriverState?> _resumeRideState() async {
    try {
      final bookingController = Get.find<BookingController>();
      await bookingController.fetchActiveBooking();
      final active = bookingController.currentBooking;
      if (active == null || !active.isActiveRide) return null;
      return active.status == 'started'
          ? DriverState.activeRide
          : DriverState.arriving;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final textStyle = GoogleFonts.audiowide(
      fontSize: 56.sp,
      fontWeight: FontWeight.bold,
      letterSpacing: 2.0,
      decoration: TextDecoration.none,
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: BackgroundImage(
        child: Center(
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Layer 1: The Liquid Filling Animation (ShaderMask)
              _LiquidFillingText(
                text: 'RIDEN',
                style: textStyle,
                fillColor: const Color(0xFF70A4F2),
              ),

              // Layer 2: The Metallic Stroke & Shadows (Top Layer)
              Text(
                'RIDEN',
                style: textStyle.copyWith(
                  shadows: [
                    const Shadow(
                      color: Color(0x0D919191),
                      offset: Offset(-2, 4),
                      blurRadius: 10,
                    ),
                    const Shadow(
                      color: Color(0x0A919191),
                      offset: Offset(-7, 17),
                      blurRadius: 18,
                    ),
                    const Shadow(
                      color: Color(0x08919191),
                      offset: Offset(-15, 37),
                      blurRadius: 24,
                    ),
                    const Shadow(
                      color: Color(0x03919191),
                      offset: Offset(-27, 66),
                      blurRadius: 29,
                    ),
                  ],
                  foreground: Paint()
                    ..style = PaintingStyle.stroke
                    ..strokeWidth = 1.2
                    ..shader = SweepGradient(
                      center: Alignment.center,
                      startAngle: (102.75 - 90) * (3.14159 / 180),
                      colors: [
                        Colors.white.withValues(alpha: 0.5),
                        const Color(0xFF9C9C9C).withValues(alpha: 0.5),
                        const Color(0xFF9C9C9C).withValues(alpha: 0.35),
                        Colors.white.withValues(alpha: 0.5),
                        Colors.white.withValues(alpha: 0.5),
                        const Color(0xFF9C9C9C).withValues(alpha: 0.35),
                        const Color(0xFFF9F9F9),
                        Colors.white.withValues(alpha: 0.5),
                        Colors.white.withValues(alpha: 0.5),
                      ],
                      stops: const [
                        0.0,
                        0.1,
                        0.2,
                        0.3,
                        0.4,
                        0.5,
                        0.6,
                        0.8,
                        1.0,
                      ],
                    ).createShader(Rect.fromLTWH(0, 0, 400.w, 150.h)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LiquidFillingText extends StatefulWidget {
  final String text;
  final TextStyle style;
  final Color fillColor;

  const _LiquidFillingText({
    required this.text,
    required this.style,
    required this.fillColor,
  });

  @override
  State<_LiquidFillingText> createState() => _LiquidFillingTextState();
}

class _LiquidFillingTextState extends State<_LiquidFillingText>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return CustomPaint(
          size: Size(400.w, 150.h),
          painter: _WavyLiquidPainter(
            text: widget.text,
            style: widget.style,
            progress: _controller.value,
            fillColor: widget.fillColor,
          ),
        );
      },
    );
  }
}

class _WavyLiquidPainter extends CustomPainter {
  final String text;
  final TextStyle style;
  final double progress;
  final Color fillColor;

  _WavyLiquidPainter({
    required this.text,
    required this.style,
    required this.progress,
    required this.fillColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final textPainter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    );
    textPainter.layout(maxWidth: size.width);

    final x = (size.width - textPainter.width) / 2;
    final y = (size.height - textPainter.height) / 2;
    final offset = Offset(x, y);

    // Save layer for BlendMode.srcIn masking
    canvas.saveLayer(Rect.fromLTWH(0, 0, size.width, size.height), Paint());

    // 1. Draw the text (this is our mask)
    textPainter.paint(canvas, offset);

    // 2. Draw the wave inside the text
    final wavePaint = Paint()
      ..color = fillColor
      ..blendMode = BlendMode.srcIn;

    final path = Path();
    final waveY = size.height - (size.height * progress);

    path.moveTo(0, waveY);

    // Calculate wave based on progress and horizontal sine
    for (double i = 0; i <= size.width; i++) {
      double relativeX = i / size.width;
      // Multi-sine wave for a more natural look
      double waveHeight =
          6.0 * math.sin((relativeX * 3.0 * math.pi) + (progress * 10.0));
      path.lineTo(i, waveY + waveHeight);
    }

    path.lineTo(size.width, size.height);
    path.lineTo(0, size.height);
    path.close();

    canvas.drawPath(path, wavePaint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _WavyLiquidPainter oldDelegate) => true;
}
