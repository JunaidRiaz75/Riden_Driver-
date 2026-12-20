import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'package:riden_driver_app/models/driver_activation_status.dart';
import 'package:riden_driver_app/services/driver_activation_service.dart';
import 'package:riden_driver_app/services/lost_item_push.dart';
import 'package:riden_driver_app/services/missing_document_finder.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';

/// The same red "Error" card [RidenSnackbar.error] already uses everywhere
/// else in the app (pink surface, dark-red icon circle, bold title) — but
/// pinned to the top of Home instead of a toast, and never auto-dismissing
/// or swiping away: it renders for as long as
/// [DriverActivationStatus.documentsStep] is `action_needed`. There is
/// nothing to "show again" — leaving Documents without finishing,
/// backgrounding the app, or relaunching it all land on the same reactive
/// truth, not a one-off notice that could be missed.
///
/// Hidden mid-ride ([LostItemPush.isBusy]) and whenever Documents itself is
/// on screen ([documentsOpen]) — by that flag alone, not by how Documents
/// was reached, so a push notification or the bell opening it hides this
/// banner exactly the same as tapping the banner itself does. Closing
/// Documents without uploading shows a brief spinner (a re-check is already
/// in flight — see home.dart) before the banner reappears, or stays hidden
/// if the upload actually went through.
///
/// The activation-status endpoint's `documents` step only carries an
/// aggregate line ("0 of 3 approved, 2 in review, 1 needs a new upload"), not
/// which document that is, so the actual name shown comes from
/// [MissingDocumentFinder] — the same per-document checklist the Documents
/// sheet itself reads — and falls back to the step's own line only while
/// that fetch is in flight or if it fails.
class ActivationBlockingPrompt extends StatefulWidget {
  const ActivationBlockingPrompt({
    super.key,
    required this.onOpen,
    required this.documentsOpen,
  });

  /// Opens the Documents sheet.
  final VoidCallback onOpen;

  /// True while the Documents screen itself is on screen. Hides this banner
  /// no matter HOW Documents was reached — the banner's own tap, a push
  /// notification, the bell, the menu — so it can never sit stacked behind
  /// or over the sheet.
  final bool documentsOpen;

  @override
  State<ActivationBlockingPrompt> createState() =>
      _ActivationBlockingPromptState();
}

class _ActivationBlockingPromptState extends State<ActivationBlockingPrompt>
    with WidgetsBindingObserver {
  Worker? _worker;
  bool _wasShowing = false;
  String? _label;
  int _fetchGen = 0;

  /// True from the moment Documents closes until the resulting re-check
  /// (home.dart already kicks a refresh on every way out of it) lands — a
  /// brief spinner instead of a dead gap.
  bool _checking = false;
  Timer? _checkingTimeout;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Set up directly (no setState: build hasn't run yet) before the worker
    // starts reacting to later changes.
    _wasShowing = _showing(DriverActivationService.I.status.value);
    if (_wasShowing) _fetchLabel();
    _worker = ever<DriverActivationStatus?>(
      DriverActivationService.I.status,
      _onStatus,
    );
  }

  @override
  void didUpdateWidget(covariant ActivationBlockingPrompt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.documentsOpen && !widget.documentsOpen) {
      // Documents just closed, uploaded or not: start the spinner while the
      // already-kicked-off refresh lands.
      _checkingTimeout?.cancel();
      // A network check might never answer (offline): don't spin forever.
      _checkingTimeout = Timer(const Duration(seconds: 8), () {
        if (mounted) setState(() => _checking = false);
      });
      setState(() => _checking = true);
    }
  }

  void _fetchLabel() {
    final gen = ++_fetchGen;
    unawaited(MissingDocumentFinder.find().then((label) {
      if (mounted && gen == _fetchGen) setState(() => _label = label);
    }));
  }

  @override
  void dispose() {
    _worker?.dispose();
    _checkingTimeout?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back to the foreground re-checks the server, in case a
    // rejection push never made it through while backgrounded.
    if (state == AppLifecycleState.resumed) {
      unawaited(DriverActivationService.I.refresh());
    }
  }

  bool _showing(DriverActivationStatus? s) {
    final step = s?.documentsStep;
    return step != null &&
        step.needsDriver &&
        step.blocking &&
        !LostItemPush.isBusy();
  }

  void _onStatus(DriverActivationStatus? s) {
    final showing = _showing(s);
    if (showing && !_wasShowing) {
      // Just started blocking: find which document it actually is.
      _fetchLabel();
    } else if (!showing) {
      _fetchGen++; // drop a result still in flight for the old rejection
      _label = null;
    }
    _wasShowing = showing;
    _checking = false;
    _checkingTimeout?.cancel();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final step = DriverActivationService.I.status.value?.documentsStep;
      final show = _showing(DriverActivationService.I.status.value) && !widget.documentsOpen;
      final checking = _checking && !show && !widget.documentsOpen;
      return AnimatedSize(
        duration: const Duration(milliseconds: 200),
        alignment: Alignment.topCenter,
        child: show
            ? _DocumentNeededBanner(
                key: const Key('activation-blocking-documents'),
                step: step!,
                label: _label,
                onOpen: widget.onOpen,
              )
            : checking
                ? const _CheckingBanner(key: Key('activation-blocking-checking'))
                : const SizedBox.shrink(),
      );
    });
  }
}

/// Same card shape and palette as [_DocumentNeededBanner], shown the instant
/// Documents closes while re-checking whether the document actually went
/// in — a spinner instead of a dead gap before the real banner (or nothing,
/// if it was actually uploaded) takes its place.
class _CheckingBanner extends StatelessWidget {
  const _CheckingBanner({super.key});

  static const _surface = Color(0xFFEC8686);
  static const _ink = Color(0xFF4D1E1E);

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(14.w, 8.h, 14.w, 0),
        child: Container(
          decoration: BoxDecoration(
            color: _surface.withValues(alpha: 0.95),
            borderRadius: BorderRadius.circular(15.r),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.2),
                blurRadius: 15,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          padding: EdgeInsets.all(14.r),
          child: Row(
            children: [
              SizedBox(
                width: 24.sp,
                height: 24.sp,
                child: const CircularProgressIndicator(
                  strokeWidth: 2.5,
                  valueColor: AlwaysStoppedAnimation(_ink),
                ),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Text('Checking your documents…', style: AppTypography.bodyMedium(_ink)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DocumentNeededBanner extends StatelessWidget {
  const _DocumentNeededBanner({
    super.key,
    required this.step,
    required this.label,
    required this.onOpen,
  });

  final ActivationStep step;

  /// The specific document's name from [MissingDocumentFinder], when found.
  final String? label;

  final VoidCallback onOpen;

  String get _message {
    final name = label?.trim();
    if (name != null && name.isNotEmpty) {
      return '$name is missing. Please upload it again.';
    }
    final detail = step.detail?.trim();
    if (detail != null && detail.isNotEmpty) return detail;
    return 'A document is missing. Please upload it again.';
  }

  // RidenSnackbar.error's exact palette — this card is the same "Error"
  // design the rest of the app already uses, just pinned instead of toasted.
  static const _surface = Color(0xFFEC8686);
  static const _ink = Color(0xFF4D1E1E);

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(14.w, 8.h, 14.w, 0),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(15.r),
            onTap: onOpen,
            child: Semantics(
              button: true,
              label: 'Urgent: Document needed. $_message',
              excludeSemantics: true,
              child: Container(
                decoration: BoxDecoration(
                  color: _surface.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(15.r),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.2),
                      blurRadius: 15,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                padding: EdgeInsets.all(14.r),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: EdgeInsets.all(8.r),
                      decoration: const BoxDecoration(
                        color: _ink,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.error_outline_rounded,
                        color: _surface,
                        size: 24.sp,
                      ),
                    ),
                    SizedBox(width: 10.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Document needed', style: AppTypography.h3(_ink)),
                          SizedBox(height: 2.h),
                          Text(_message, style: AppTypography.bodyMedium(_ink)),
                        ],
                      ),
                    ),
                    SizedBox(width: 10.w),
                    Container(
                      margin: EdgeInsets.only(top: 2.h),
                      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
                      decoration: BoxDecoration(
                        color: _ink,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'Upload',
                        style: AppTypography.bodyMedium(_surface)
                            .copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
