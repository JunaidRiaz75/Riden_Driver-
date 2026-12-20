import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';

import 'package:riden_driver_app/models/photo_verification_status.dart';
import 'package:riden_driver_app/services/photo_verification_push.dart';
import 'package:riden_driver_app/services/photo_verification_repository.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/custom_button.dart';

/// What the driver chose on the Photo check screen; Home does the
/// navigation.
enum PhotoCheckResult { none, goOnline, contactSupport }

/// Takes one photo. Returns the image bytes, or null when the driver backed
/// out of the camera.
typedef SelfieCapture = Future<Uint8List?> Function();

/// The image_picker call [captureLiveSelfie] makes (a seam for tests).
typedef PickImage =
    Future<XFile?> Function({
      required ImageSource source,
      double? maxWidth,
      int? imageQuality,
      CameraDevice preferredCameraDevice,
    });

/// The only source a selfie may come from: the camera, live. There is no
/// gallery path anywhere in this flow (the server can't tell a fresh photo
/// from an old one, so the app is what enforces "live").
const selfieSource = ImageSource.camera;

/// Opens the FRONT camera and returns the photo it took.
Future<Uint8List?> captureLiveSelfie({PickImage? pick}) async {
  final picker = pick ?? ImagePicker().pickImage;
  final file = await picker(
    source: selfieSource,
    preferredCameraDevice: CameraDevice.front,
    maxWidth: 1280,
    imageQuality: 85,
  );
  if (file == null) return null;
  return file.readAsBytes();
}

/// "Photo check" (Phase K Item 3): a live selfie a person on the Riden team
/// compares with the driver's profile photo before they can go online.
///
/// Shows what GET /drivers/me/photo-verification says:
///   * selfie_required: a face-in-oval guide, the time left, the front
///     camera (no gallery), a preview with Retake / Send;
///   * pending_review: "We're reviewing your photo";
///   * suspended: why, and Contact support;
///   * clear: "You're verified" (or: the last one wasn't approved, Go
///     Online asks for a new one).
/// An older server (404) or a market with the flag off shows nothing to do.
class PhotoCheckScreen extends StatefulWidget {
  PhotoCheckScreen({
    super.key,
    PhotoVerificationRepository? repository,
    SelfieCapture? capture,
    this.verificationId,
    this.expiresAt,
    DateTime Function()? clock,
    this.tick = const Duration(seconds: 1),
  }) : repository = repository ?? PhotoVerificationRepository(),
       capture = capture ?? captureLiveSelfie,
       clock = clock ?? DateTime.now;

  final PhotoVerificationRepository repository;
  final SelfieCapture capture;

  /// From the go-online refusal or the challenge push: used while the
  /// server can't be read.
  final String? verificationId;
  final DateTime? expiresAt;
  final DateTime Function() clock;

  /// The countdown's refresh (null: no timer, for tests).
  final Duration? tick;

  static int _showing = 0;

  /// A Photo check screen is on screen (pushes refresh it rather than
  /// opening a second one).
  static bool get isShowing => _showing > 0;

  static Future<PhotoCheckResult> open({
    String? verificationId,
    DateTime? expiresAt,
  }) async {
    final r = await Get.to<PhotoCheckResult>(
      () => PhotoCheckScreen(
        verificationId: verificationId,
        expiresAt: expiresAt,
      ),
    );
    return r ?? PhotoCheckResult.none;
  }

  @override
  State<PhotoCheckScreen> createState() => _PhotoCheckScreenState();
}

class _PhotoCheckScreenState extends State<PhotoCheckScreen> {
  PhotoVerificationFetch? _fetch;
  bool _loading = true;
  Uint8List? _photo;
  bool _capturing = false;
  bool _sending = false;
  String? _error;
  Timer? _timer;
  bool _expiryRefetched = false;

  @override
  void initState() {
    super.initState();
    PhotoCheckScreen._showing++;
    PhotoVerificationPush.changes.addListener(_onPush);
    final tick = widget.tick;
    if (tick != null) {
      _timer = Timer.periodic(tick, (_) => _onTick());
    }
    _refresh();
  }

  @override
  void dispose() {
    PhotoCheckScreen._showing--;
    PhotoVerificationPush.changes.removeListener(_onPush);
    _timer?.cancel();
    super.dispose();
  }

  void _onPush() {
    if (!_sending) _refresh();
  }

  void _onTick() {
    if (!mounted) return;
    final left = _timeLeft;
    setState(() {});
    // Time's up: the server locks the check; read what it says now.
    if (left != null && left <= Duration.zero && !_expiryRefetched) {
      _expiryRefetched = true;
      _refresh();
    }
  }

  Future<void> _refresh() async {
    if (mounted) setState(() => _loading = true);
    final f = await widget.repository.fetch();
    if (!mounted) return;
    setState(() {
      _loading = false;
      // A failed read keeps what was known.
      if (f.ok || f.unsupported || _fetch == null) _fetch = f;
      // A photo taken for a check that is no longer waiting is dropped.
      final s = _fetch?.status;
      if (f.unsupported ||
          (s != null && s.state != PhotoVerificationState.selfieRequired)) {
        _photo = null;
      }
    });
  }

  // ───────────────────────── derived ─────────────────────────

  PhotoVerificationStatus? get _status => _fetch?.status;

  /// Server unreachable but the refusal / push named an open check: the
  /// selfie can still be taken and sent.
  bool get _fallbackOpen =>
      _status == null &&
      !(_fetch?.unsupported ?? false) &&
      (widget.verificationId ?? '').isNotEmpty;

  String? get _checkId =>
      _status?.openCheck?.id ?? (_fallbackOpen ? widget.verificationId : null);

  DateTime? get _expiresAt =>
      _status?.openCheck?.expiresAt ??
      (_fallbackOpen || _status?.state == PhotoVerificationState.selfieRequired
          ? widget.expiresAt
          : null);

  Duration? get _timeLeft {
    final at = _expiresAt;
    if (at == null) return null;
    final left = at.difference(widget.clock().toUtc());
    return left.isNegative ? Duration.zero : left;
  }

  bool get _timeUp => _timeLeft == Duration.zero;

  // ───────────────────────── actions ─────────────────────────

  Future<void> _takePhoto() async {
    if (_capturing || _sending || _timeUp) return;
    setState(() {
      _capturing = true;
      _error = null;
    });
    Uint8List? bytes;
    try {
      bytes = await widget.capture();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              "Couldn't open the camera. Allow camera access for Riden in "
              'Settings, then try again.',
        );
      }
    }
    if (!mounted) return;
    setState(() {
      _capturing = false;
      if (bytes != null && bytes.isNotEmpty) _photo = bytes;
    });
  }

  Future<void> _send() async {
    final id = _checkId;
    final photo = _photo;
    if (id == null || photo == null || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    final r = await widget.repository.uploadSelfie(id, photo);
    if (!mounted) return;
    setState(() => _sending = false);
    switch (r.outcome) {
      case SelfieUploadOutcome.sent:
        setState(() {
          _photo = null;
          final s = r.status;
          if (s != null && s.enabled) _fetch = PhotoVerificationFetch.ok(s);
        });
        if (r.status == null || !r.status!.enabled) await _refresh();
      case SelfieUploadOutcome.badImage:
        setState(() {
          _photo = null;
          _error = "That photo couldn't be used. Please take it again.";
        });
      case SelfieUploadOutcome.failed:
        setState(
          () => _error =
              "Couldn't send your photo. Check your connection and try again.",
        );
      case SelfieUploadOutcome.disabled:
        setState(() {
          _photo = null;
          _fetch = const PhotoVerificationFetch.unsupported();
        });
      case SelfieUploadOutcome.expired:
      case SelfieUploadOutcome.notOpen:
      case SelfieUploadOutcome.notFound:
        setState(() => _photo = null);
        await _refresh();
    }
  }

  void _finish(PhotoCheckResult result) {
    if (!mounted) return;
    Navigator.of(context).pop(result);
  }

  // ───────────────────────── UI ─────────────────────────

  @override
  Widget build(BuildContext context) {
    final fg = Colors.white;
    final muted = Colors.white.withValues(alpha: 0.65);
    return Scaffold(
      backgroundColor: RidenColors.backgroundBase,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(8.w, 8.h, 16.w, 0),
              child: Row(
                children: [
                  IconButton(
                    key: const Key('photo-check-back'),
                    icon: Icon(Icons.arrow_back, color: fg),
                    onPressed: () => _finish(PhotoCheckResult.none),
                  ),
                  SizedBox(width: 4.w),
                  Expanded(
                    child: Text('Photo check', style: AppTypography.h3(fg)),
                  ),
                  if (_loading && _fetch != null)
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: muted,
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 24.h),
                children: _body(fg, muted),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _body(Color fg, Color muted) {
    final f = _fetch;
    if (f == null) {
      return [
        Padding(
          padding: EdgeInsets.only(top: 60.h),
          child: const Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    if (f.hidden) {
      return _message(
        key: 'photo-check-not-needed',
        icon: Icons.check,
        color: RidenColors.successGreen,
        title: 'No photo check needed',
        message: "There's nothing to do here right now.",
        fg: fg,
        muted: muted,
        button: ('Done', PhotoCheckResult.none, false),
      );
    }
    final s = f.status;
    if (s == null && !_fallbackOpen) {
      return [
        Padding(
          padding: EdgeInsets.only(top: 40.h),
          child: Column(
            children: [
              Text(
                "Couldn't load your photo check.",
                key: const Key('photo-check-error'),
                style: AppTypography.bodyLarge(fg),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 8.h),
              Text(
                'Check your connection and try again.',
                style: AppTypography.bodyMedium(muted),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 20.h),
              CustomButton(
                key: const Key('photo-check-retry'),
                text: 'Try again',
                onPressed: _refresh,
              ),
            ],
          ),
        ),
      ];
    }
    final state = s?.state ?? PhotoVerificationState.selfieRequired;
    switch (state) {
      case PhotoVerificationState.selfieRequired:
        return _capture(fg, muted);
      case PhotoVerificationState.pendingReview:
        return _message(
          key: 'photo-check-pending',
          icon: Icons.hourglass_top,
          color: RidenColors.primaryBlue,
          title: "We're reviewing your photo",
          message:
              "Thanks! Someone on the Riden team is checking it. We'll let "
              "you know as soon as you can go online.",
          fg: fg,
          muted: muted,
          button: ('OK', PhotoCheckResult.none, false),
        );
      case PhotoVerificationState.suspended:
        return _message(
          key: 'photo-check-suspended',
          icon: Icons.pause,
          color: RidenColors.warningGold,
          title: 'Going online is paused',
          message: photoSuspendedMessage(s?.suspendedReason),
          fg: fg,
          muted: muted,
          button: ('Contact support', PhotoCheckResult.contactSupport, false),
        );
      case PhotoVerificationState.clear:
        if (s!.lastRejected) {
          final reason = s.verification?.decisionReason;
          return _message(
            key: 'photo-check-rejected',
            icon: Icons.refresh,
            color: RidenColors.warningGold,
            title: "Your last selfie wasn't approved",
            message:
                '${reason == null ? '' : 'Reason: $reason. '}'
                "When you tap Go Online we'll ask for a new one.",
            fg: fg,
            muted: muted,
            button: ('Go Online', PhotoCheckResult.goOnline, true),
          );
        }
        return _message(
          key: 'photo-check-clear',
          icon: Icons.check,
          color: RidenColors.successGreen,
          title: "You're verified",
          message: 'You can go online.',
          fg: fg,
          muted: muted,
          button: ('Go Online', PhotoCheckResult.goOnline, true),
        );
    }
  }

  List<Widget> _message({
    required String key,
    required IconData icon,
    required Color color,
    required String title,
    required String message,
    required Color fg,
    required Color muted,
    required (String, PhotoCheckResult, bool) button,
  }) {
    return [
      SizedBox(height: 32.h),
      Center(
        child: Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.18),
            shape: BoxShape.circle,
            border: Border.all(color: color.withValues(alpha: 0.5), width: 2),
          ),
          child: Icon(icon, color: color, size: 34),
        ),
      ),
      SizedBox(height: 20.h),
      Text(
        title,
        key: Key(key),
        textAlign: TextAlign.center,
        style: AppTypography.bodyLarge(
          fg,
        ).copyWith(fontWeight: FontWeight.w700, fontSize: 20),
      ),
      SizedBox(height: 10.h),
      Text(
        message,
        key: const Key('photo-check-message'),
        textAlign: TextAlign.center,
        style: AppTypography.bodyMedium(muted).copyWith(height: 1.45),
      ),
      SizedBox(height: 28.h),
      CustomButton(
        key: const Key('photo-check-action'),
        text: button.$1,
        isBlue: button.$3,
        onPressed: () => _finish(button.$2),
      ),
    ];
  }

  List<Widget> _capture(Color fg, Color muted) {
    final left = _timeLeft;
    final photo = _photo;
    return [
      Text(
        "Confirm it's you",
        key: const Key('photo-check-selfie-required'),
        style: AppTypography.bodyLarge(
          fg,
        ).copyWith(fontWeight: FontWeight.w700, fontSize: 20),
      ),
      SizedBox(height: 6.h),
      Text(
        'Take a quick selfie with your front camera. A person on the Riden '
        'team compares it with your profile photo, then you can go online.',
        style: AppTypography.bodyMedium(muted).copyWith(height: 1.4),
      ),
      if (left != null) ...[
        SizedBox(height: 14.h),
        _countdown(left, fg),
      ],
      SizedBox(height: 22.h),
      Center(child: _oval(photo, muted)),
      SizedBox(height: 14.h),
      Text(
        photo == null
            ? 'Good light, face the camera, no sunglasses or hat. Fit your '
                  'face inside the oval.'
            : 'Is your whole face clear and inside the oval?',
        textAlign: TextAlign.center,
        style: AppTypography.bodySmall(muted),
      ),
      if (_error != null) ...[
        SizedBox(height: 12.h),
        Text(
          _error!,
          key: const Key('photo-check-inline-error'),
          textAlign: TextAlign.center,
          style: AppTypography.bodySmall(RidenColors.brandRed),
        ),
      ],
      SizedBox(height: 22.h),
      if (_timeUp)
        Text(
          "Time's up for this photo check. Checking what happens next…",
          key: const Key('photo-check-time-up'),
          textAlign: TextAlign.center,
          style: AppTypography.bodyMedium(fg),
        )
      else if (_sending)
        const Center(
          key: Key('photo-check-sending'),
          child: CircularProgressIndicator(),
        )
      else if (photo == null)
        CustomButton(
          key: const Key('photo-check-take'),
          text: _capturing ? 'Opening camera…' : 'Take selfie',
          isBlue: true,
          onPressed: _takePhoto,
        )
      else ...[
        CustomButton(
          key: const Key('photo-check-send'),
          text: 'Send',
          isBlue: true,
          onPressed: _send,
        ),
        SizedBox(height: 10.h),
        CustomButton(
          key: const Key('photo-check-retake'),
          text: 'Retake',
          onPressed: _takePhoto,
        ),
      ],
      SizedBox(height: 16.h),
      Text(
        'Your selfie is only used for this check and is deleted within 24 '
        'hours of the decision.',
        textAlign: TextAlign.center,
        style: AppTypography.bodySmall(muted).copyWith(fontSize: 11),
      ),
    ];
  }

  Widget _countdown(Duration left, Color fg) {
    final m = left.inMinutes;
    final s = (left.inSeconds % 60).toString().padLeft(2, '0');
    final low = left.inSeconds <= 60;
    final color = low ? RidenColors.warningYellow : RidenColors.accentCyan;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.timer_outlined, color: color, size: 18),
          SizedBox(width: 8.w),
          Expanded(
            child: Text(
              'Time left to send: $m:$s',
              key: const Key('photo-check-countdown'),
              style: AppTypography.bodyMedium(fg),
            ),
          ),
        ],
      ),
    );
  }

  /// The face-in-oval guide; after a photo, the photo inside it.
  Widget _oval(Uint8List? photo, Color muted) {
    const w = 210.0, h = 270.0;
    return SizedBox(
      key: const Key('photo-check-oval'),
      width: w,
      height: h,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipOval(
            child: photo == null
                ? Container(
                    color: Colors.white.withValues(alpha: 0.04),
                    child: Icon(
                      Icons.face_retouching_natural,
                      size: 96,
                      color: muted.withValues(alpha: 0.35),
                    ),
                  )
                : Image.memory(
                    photo,
                    key: const Key('photo-check-preview'),
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => Container(
                      color: Colors.white.withValues(alpha: 0.04),
                    ),
                  ),
          ),
          DecoratedBox(
            decoration: ShapeDecoration(
              shape: OvalBorder(
                side: BorderSide(
                  color: photo == null
                      ? RidenColors.accentCyan.withValues(alpha: 0.8)
                      : RidenColors.successGreen,
                  width: 3,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
