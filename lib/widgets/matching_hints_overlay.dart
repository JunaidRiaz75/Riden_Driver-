import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/controllers/matching_hints_controller.dart';
import 'package:riden_driver_app/l10n/app_localizations.dart';
import 'package:riden_driver_app/models/matching_hint.dart';
import 'package:riden_driver_app/widgets/arsb/arsb.dart';

/// The stack of matching-hint cards at the bottom of the waiting screen: newest
/// at the bottom, each dismissible, at most three. With no hints (or while the
/// driver is busy) it is not in the tree at all - it is a zero-size box.
///
/// Cards rise 60 dp into place (250 ms, easeOutCubic) and leave sliding down
/// and fading, collapsing their space as they go.
class MatchingHintsOverlay extends StatefulWidget {
  const MatchingHintsOverlay({super.key, this.controller});

  /// Defaults to the app-wide controller, created on first use and wired to the
  /// driver's online flag and current booking.
  final MatchingHintsController? controller;

  @override
  State<MatchingHintsOverlay> createState() => _MatchingHintsOverlayState();
}

class _MatchingHintsOverlayState extends State<MatchingHintsOverlay> {
  late final MatchingHintsController _controller;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? _appController();
  }

  static MatchingHintsController _appController() {
    if (Get.isRegistered<MatchingHintsController>()) {
      return Get.find<MatchingHintsController>();
    }
    return Get.put(
      MatchingHintsController(
        online: Get.isRegistered<AuthController>()
            ? Get.find<AuthController>().isOnline
            : null,
        booking: Get.isRegistered<BookingController>()
            ? Get.find<BookingController>().rxCurrentBooking
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _MeasureStack(
      onHeight: _controller.reportHeight,
      child: Obx(() {
        final entries = _controller.cards.toList();
        if (entries.isEmpty) return const SizedBox.shrink();
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final entry in entries)
              _HintCardShell(
                key: ValueKey(entry.hint.id),
                entry: entry,
                onDismiss: () => _controller.dismiss(entry),
              ),
          ],
        );
      }),
    );
  }
}

/// Animates one card in (on first build) and out (when [HintEntry.exiting]).
class _HintCardShell extends StatefulWidget {
  const _HintCardShell({super.key, required this.entry, required this.onDismiss});

  final HintEntry entry;
  final VoidCallback onDismiss;

  @override
  State<_HintCardShell> createState() => _HintCardShellState();
}

class _HintCardShellState extends State<_HintCardShell>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: ArsbMotion.entrance,
  );
  late final Animation<double> _t = CurvedAnimation(
    parent: _c,
    curve: ArsbMotion.entranceCurve,
    reverseCurve: Curves.easeInCubic,
  );
  Worker? _worker;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _worker = ever<bool>(widget.entry.exiting, (exiting) {
      if (exiting && mounted) _c.reverse();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (ArsbMotion.reduced(context)) {
      _c.value = widget.entry.exiting.value ? 0 : 1;
    } else if (widget.entry.exiting.value) {
      _c.value = 0;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _worker?.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizeTransition(
      sizeFactor: _t,
      alignment: Alignment.bottomCenter, // grows from the bottom edge: the stack stays anchored
      child: FadeTransition(
        opacity: _t,
        child: AnimatedBuilder(
          animation: _t,
          builder: (context, child) => Transform.translate(
            offset: Offset(0, 60 * (1 - _t.value)),
            child: child,
          ),
          child: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: HintCard(hint: widget.entry.hint, onDismiss: widget.onDismiss),
          ),
        ),
      ),
    );
  }
}

/// One hint: a 16 dp info / warning icon, the message, the zone beneath it and
/// a close button. 8 dp radius, 1 dp elevation, 12 dp padding.
class HintCard extends StatelessWidget {
  const HintCard({super.key, required this.hint, required this.onDismiss});

  final MatchingHint hint;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    final l10n = AppLocalizations.of(context);
    final warning = hint.isWarning;
    final icon = warning ? Icons.warning_amber_rounded : Icons.info_outline_rounded;
    final fill = warning ? p.warningContainer : p.infoContainer;
    final ink = warning ? p.onWarningContainer : p.onInfoContainer;

    return Semantics(
      container: true,
      label: l10n.matchingHintSemantics(
        warning ? 'warning' : 'info',
        hint.message,
        hint.zoneLabel ?? 'none',
      ),
      excludeSemantics: true,
      child: Material(
        color: p.surface,
        elevation: 1,
        shadowColor: Colors.black45,
        borderRadius: BorderRadius.circular(8),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.outline.withValues(alpha: 0.7)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: fill),
                  child: Icon(icon, size: 16, color: ink),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          hint.message,
                          // A hint is a glance, not an article: four lines
                          // keep three of them on a small phone at any text
                          // size (the screen reader still gets all of it).
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: ArsbType.bodyMedium(p.onSurface),
                        ),
                        if (hint.zoneLabel != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            hint.zoneLabel!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ArsbType.labelSmall(p.onSurfaceVariant),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                SizedBox(
                  width: 48,
                  height: 48,
                  child: IconButton(
                    tooltip: l10n.matchingHintDismiss,
                    padding: EdgeInsets.zero,
                    onPressed: () {
                      ArsbHaptics.selection();
                      onDismiss();
                    },
                    icon: Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: p.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Reports the card stack's height after every layout change.
class _MeasureStack extends StatefulWidget {
  const _MeasureStack({required this.child, required this.onHeight});

  final Widget child;
  final void Function(double height) onHeight;

  @override
  State<_MeasureStack> createState() => _MeasureStackState();
}

class _MeasureStackState extends State<_MeasureStack> {
  double? _last;

  void _report() {
    if (!mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    if (box.size.height == _last) return;
    _last = box.size.height;
    widget.onHeight(box.size.height);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _report());
  }

  @override
  void dispose() {
    // The stack is leaving: nothing above it needs to make room any more.
    // (After the frame: an Rx change must not mark widgets dirty mid-unmount.)
    final onHeight = widget.onHeight;
    WidgetsBinding.instance.addPostFrameCallback((_) => onHeight(0));
    super.dispose();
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
