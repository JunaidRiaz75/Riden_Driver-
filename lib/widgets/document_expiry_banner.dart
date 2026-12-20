import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/controllers/document_expiry_banner_controller.dart';
import 'package:riden_driver_app/l10n/app_localizations.dart';
import 'package:riden_driver_app/models/driver_document_status.dart';
import 'package:riden_driver_app/widgets/arsb/arsb.dart';

/// "Your licence expires in 12 days - tap to update": the banners at the top of
/// Home for documents about to expire.
///
/// Amber inside 30 days (dismissible for a day), red inside 7 days or once
/// expired (never dismissible). At most two, most urgent first, 4 dp apart.
/// Tapping a banner calls [onOpen] with that document so the app can open its
/// upload.
class DocumentExpiryBanners extends StatelessWidget {
  const DocumentExpiryBanners({
    super.key,
    required this.controller,
    required this.onOpen,
  });

  final DocumentExpiryBannerController controller;
  final void Function(DriverDocumentStatus status) onOpen;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final items = controller.banners.toList();
      return AnimatedSize(
        duration: ArsbMotion.reduced(context)
            ? Duration.zero
            : const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(height: 4),
              DocumentExpiryBanner(
                key: ValueKey(items[i].dismissKey),
                status: items[i],
                onTap: () => onOpen(items[i]),
                onDismiss: items[i].isDismissible
                    ? () => controller.dismiss(items[i])
                    : null,
              ),
            ],
          ],
        ),
      );
    });
  }
}

/// One banner. [onDismiss] null = the red, non-dismissible kind.
class DocumentExpiryBanner extends StatelessWidget {
  const DocumentExpiryBanner({
    super.key,
    required this.status,
    required this.onTap,
    this.onDismiss,
    this.animate = true,
  });

  final DriverDocumentStatus status;
  final VoidCallback onTap;
  final VoidCallback? onDismiss;
  final bool animate;

  static String message(AppLocalizations l10n, DriverDocumentStatus s) {
    final name = s.displayLabel;
    if (s.daysRemaining < 0) return l10n.docBannerExpired(name);
    if (s.daysRemaining == 0) return l10n.docBannerExpiresToday(name);
    return l10n.docBannerExpiresIn(name, s.daysRemaining);
  }

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    final l10n = AppLocalizations.of(context);
    final critical = status.isCritical;
    final text = message(l10n, status);

    return AccentBanner(
      accent: critical ? p.error : p.warning,
      icon: critical ? Icons.error_rounded : Icons.warning_amber_rounded,
      animate: animate,
      onTap: () {
        ArsbHaptics.selection();
        onTap();
      },
      // Red is more than a colour: the icon differs, and a screen reader hears
      // "Urgent".
      semanticsLabel: critical ? l10n.docBannerUrgentSemantics(text) : text,
      trailing: onDismiss == null
          ? null
          : Semantics(
              button: true,
              label: l10n.docBannerDismiss,
              excludeSemantics: true,
              child: SizedBox(
                width: 48,
                height: 48,
                child: IconButton(
                  tooltip: l10n.docBannerDismiss,
                  padding: EdgeInsets.zero,
                  onPressed: () {
                    ArsbHaptics.selection();
                    onDismiss!();
                  },
                  icon: Icon(Icons.close_rounded, color: p.onSurfaceVariant),
                ),
              ),
            ),
      child: Text(
        text,
        style: ArsbType.bodyMedium(p.onSurface),
      ),
    );
  }
}

/// Lays the banner stack over [child] (Home's idle overlay) and pushes [child]
/// down by the stack's height, so nothing is covered. With
/// [ArsbUiFlags.documentExpiryBanner] off this is just [child].
class DocumentExpiryBannerShell extends StatefulWidget {
  const DocumentExpiryBannerShell({
    super.key,
    required this.child,
    required this.onOpen,
    this.controller,
    this.contentTop = 50,
  });

  final Widget child;
  final void Function(DriverDocumentStatus status) onOpen;

  /// Defaults to the app-wide controller, created on first use.
  final DocumentExpiryBannerController? controller;

  /// Where [child] starts its own content (Home's header sits at 50): the
  /// safe-area part of that is already above it.
  final double contentTop;

  @override
  State<DocumentExpiryBannerShell> createState() => _DocumentExpiryBannerShellState();
}

class _DocumentExpiryBannerShellState extends State<DocumentExpiryBannerShell> {
  DocumentExpiryBannerController? _controller;

  @override
  void initState() {
    super.initState();
    if (!ArsbUiFlags.documentExpiryBanner) return;
    _controller =
        widget.controller ??
        (Get.isRegistered<DocumentExpiryBannerController>()
            ? Get.find<DocumentExpiryBannerController>()
            : Get.put(DocumentExpiryBannerController()));
    _controller!.checkIfDue();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return widget.child;
    final safeTop = MediaQuery.paddingOf(context).top;
    const gap = 8.0;
    return SizedBox.expand(
      child: Stack(
        children: [
          Positioned.fill(
            child: Obx(() {
              final h = controller.reservedHeight.value;
              // The banners start under the status bar; the content below
              // only has to clear whatever pokes past its own top margin.
              final push = h == 0
                  ? 0.0
                  : (safeTop + gap + h + gap - widget.contentTop).clamp(0.0, double.infinity);
              return Padding(
                padding: EdgeInsets.only(top: push),
                child: widget.child,
              );
            }),
          ),
          Positioned(
            top: safeTop + gap,
            left: 16,
            right: 16,
            child: _MeasureSize(
              onChange: (size) => controller.reportHeight(size.height),
              child: DocumentExpiryBanners(
                controller: controller,
                onOpen: widget.onOpen,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Reports its child's size after every layout change (the height of a banner
/// stack that is growing, shrinking or animating).
class _MeasureSize extends StatefulWidget {
  const _MeasureSize({required this.child, required this.onChange});

  final Widget child;
  final void Function(Size size) onChange;

  @override
  State<_MeasureSize> createState() => _MeasureSizeState();
}

class _MeasureSizeState extends State<_MeasureSize> {
  Size? _last;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _report());
  }

  void _report() {
    if (!mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    if (box.size == _last) return;
    _last = box.size;
    widget.onChange(box.size);
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _report());
        return true;
      },
      child: SizeChangedLayoutNotifier(child: widget.child),
    );
  }
}
