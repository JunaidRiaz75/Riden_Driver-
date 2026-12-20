import 'package:flutter/material.dart';
import 'package:riden_driver_app/l10n/app_localizations.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_tokens.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';

/// Shows an ARSB bottom sheet: the app's sheet fill and conic edge, a 4x32
/// grab bar, the theme's top radius, safe-area aware and scrollable so a large
/// text size can never clip it.
///
/// [dismissible] false makes the sheet modal in the strict sense: no barrier
/// tap, no drag, and Android's back does nothing - for prompts that need an
/// answer (the liveness retry, the safety check).
///
/// [accent] tints the head of the sheet and adds a 3 px stripe, so an amber or
/// red sheet reads as such without changing the body text colour.
Future<T?> showArsbSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool dismissible = true,
  Color? accent,
  double? maxHeight,
  bool useRootNavigator = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    useRootNavigator: useRootNavigator,
    isDismissible: dismissible,
    enableDrag: dismissible,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: Colors.black54,
    builder: (sheetContext) => TabletSheetWidth(
      child: PopScope(
        canPop: dismissible,
        child: ArsbSheetFrame(
          accent: accent,
          maxHeight: maxHeight,
          // Mirrors the isDismissible/enableDrag above: a prompt that needs an
          // answer (dismissible:false) gets a static, non-gesture handle too,
          // not just a disabled modal-route drag.
          onDismiss: dismissible
              ? () => Navigator.maybePop(sheetContext)
              : null,
          child: builder(sheetContext),
        ),
      ),
    ),
  );
}

/// The look of an ARSB sheet; [showArsbSheet] wraps its content in this, and
/// the gallery and tests can place it directly.
class ArsbSheetFrame extends StatelessWidget {
  const ArsbSheetFrame({
    super.key,
    required this.child,
    this.accent,
    this.maxHeight,
    this.onDismiss,
    this.padding = const EdgeInsets.fromLTRB(
      AppSpacing.xl,
      0,
      AppSpacing.xl,
      AppSpacing.xl,
    ),
  });

  final Widget child;
  final Color? accent;
  final double? maxHeight;

  /// When given, the handle bar itself becomes a swipe-to-dismiss target
  /// (down, or left/right), matching every other sheet in the app. Null
  /// (the default — e.g. the gallery/tests placing this frame directly, or
  /// [showArsbSheet]'s dismissible:false prompts) keeps the bar static.
  final VoidCallback? onDismiss;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    final l10n = AppLocalizations.of(context);
    const radius = Radius.circular(AppSpacing.sheetRadius);
    final limit = maxHeight ?? MediaQuery.sizeOf(context).height * 0.85;

    // A Material ancestor gives the text its default style wherever the frame
    // is placed (a modal route already has one; a bare placement does not).
    return Material(
      type: MaterialType.transparency,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: limit),
        child: Container(
          decoration: BoxDecoration(
            color: p.sheet,
            borderRadius: const BorderRadius.vertical(top: radius),
          ),
          child: CustomPaint(
            painter: ConicBorderPainter(
              radius: AppSpacing.sheetRadius,
              onlyTop: true,
              lightMode: !p.dark,
            ),
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(top: radius),
              child: Stack(
                children: [
                  if (accent != null) ...[
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: 96,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                accent!.withValues(alpha: p.dark ? 0.22 : 0.16),
                                accent!.withValues(alpha: 0),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: 3,
                      child: ExcludeSemantics(
                        child: ColoredBox(color: accent!),
                      ),
                    ),
                  ],
                  SafeArea(
                    top: false,
                    // The handle is a sibling of the scroll view, not a
                    // descendant of it — otherwise a swipe on it can be
                    // captured by the scrollable content instead of
                    // dismissing the sheet (same fix applied across the
                    // app's other hand-rolled sheets this pass).
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Semantics(
                          label: l10n.arsbSheetHandleLabel,
                          // Kept at this frame's own 4x32 size (not
                          // RidenDragHandle's 4x48) — an existing test pins
                          // this exact size, so the gesture is added locally
                          // here instead of swapping in the shared widget.
                          child: _ArsbDragHandleBar(
                            color: p.onSurfaceVariant,
                            onDismiss: onDismiss,
                          ),
                        ),
                        Flexible(
                          child: SingleChildScrollView(
                            child: Padding(padding: padding, child: child),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// ARSB's own 4x32 grab bar — kept at this exact size (not
/// [RidenDragHandle]'s 4x48) because `arsb_kit_test.dart` pins it. When
/// [onDismiss] is given, drags on the bar (down, or left/right) dismiss the
/// sheet, using the same distance/velocity thresholds as [RidenDragHandle]
/// so behaviour matches the rest of the app without changing this bar's look.
class _ArsbDragHandleBar extends StatefulWidget {
  const _ArsbDragHandleBar({required this.color, this.onDismiss});

  final Color color;
  final VoidCallback? onDismiss;

  @override
  State<_ArsbDragHandleBar> createState() => _ArsbDragHandleBarState();
}

class _ArsbDragHandleBarState extends State<_ArsbDragHandleBar> {
  double _dragDistanceY = 0;
  double _dragDistanceX = 0;

  @override
  Widget build(BuildContext context) {
    final bar = Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: Container(
          width: 32,
          height: 4,
          decoration: BoxDecoration(
            color: widget.color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    );

    final onDismiss = widget.onDismiss;
    if (onDismiss == null) return bar;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: (details) {
        _dragDistanceY += details.primaryDelta!.abs();
      },
      onVerticalDragEnd: (details) {
        final fling = (details.primaryVelocity ?? 0).abs() > 300;
        if (fling || _dragDistanceY > 40) onDismiss();
        _dragDistanceY = 0;
      },
      onHorizontalDragUpdate: (details) {
        _dragDistanceX += details.primaryDelta!.abs();
      },
      onHorizontalDragEnd: (details) {
        final fling = (details.primaryVelocity ?? 0).abs() > 300;
        if (fling || _dragDistanceX > 40) onDismiss();
        _dragDistanceX = 0;
      },
      child: bar,
    );
  }
}
