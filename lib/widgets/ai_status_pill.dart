import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/ai_status_controller.dart';
import 'package:riden_driver_app/l10n/app_localizations.dart';
import 'package:riden_driver_app/models/ai_supervision_status.dart';
import 'package:riden_driver_app/widgets/arsb/arsb.dart';

/// The "AI Active" / "Manual Mode" pill in the online header.
///
/// It reads [AiStatusController]; while the status is unknown (a failed or
/// forbidden read) it renders nothing at all - no placeholder, no error.
/// Tapping it explains what the state means.
class AiStatusPill extends StatefulWidget {
  const AiStatusPill({super.key, this.controller});

  /// Defaults to the app-wide controller, created on first use.
  final AiStatusController? controller;

  @override
  State<AiStatusPill> createState() => _AiStatusPillState();
}

class _AiStatusPillState extends State<AiStatusPill> {
  late final AiStatusController _controller;

  @override
  void initState() {
    super.initState();
    _controller =
        widget.controller ??
        (Get.isRegistered<AiStatusController>()
            ? Get.find<AiStatusController>()
            : Get.put(AiStatusController()));
    // Coming back to the header: the controller's cache decides whether this
    // reaches the network.
    _controller.refreshStatus();
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final state = _controller.status.value;
      if (state == AiSupervisionState.unknown) return const SizedBox.shrink();
      return _Pill(key: ValueKey(state), state: state);
    });
  }
}

class _Pill extends StatelessWidget {
  const _Pill({super.key, required this.state});

  final AiSupervisionState state;

  bool get _active => state == AiSupervisionState.active;

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    final l10n = AppLocalizations.of(context);
    final background = _active ? p.successContainer : p.warningContainer;
    final foreground = _active ? p.onSuccessContainer : p.onWarningContainer;
    final label = _active ? l10n.aiPillActive : l10n.aiPillManual;

    final pill = Container(
      constraints: const BoxConstraints(minHeight: 24),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: (_active ? p.success : p.warning).withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ShieldIcon(color: foreground, slashed: !_active, halo: background),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ArsbType.labelSmall(
                foreground,
              ).copyWith(fontWeight: FontWeight.w600, height: 1),
            ),
          ),
        ],
      ),
    );

    return ArsbEntrance.pop(
      child: Semantics(
        button: true,
        label: _active ? l10n.aiPillActiveSemantics : l10n.aiPillManualSemantics,
        excludeSemantics: true,
        onTap: () => showAiStatusSheet(context, state),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            ArsbHaptics.selection();
            showAiStatusSheet(context, state);
          },
          // The pill is 24 dp; the touch target around it is 48.
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Center(widthFactor: 1, child: pill),
          ),
        ),
      ),
    );
  }
}

/// A 16 dp shield; with [slashed] a diagonal bar cuts through it.
class _ShieldIcon extends StatelessWidget {
  const _ShieldIcon({
    required this.color,
    required this.slashed,
    required this.halo,
  });

  final Color color;
  final bool slashed;

  /// The pill's fill, so the slash looks cut out of the shield.
  final Color halo;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 16,
      height: 16,
      child: Stack(
        children: [
          Icon(Icons.shield_outlined, size: 16, color: color),
          if (slashed)
            Positioned.fill(
              child: CustomPaint(painter: _SlashPainter(color, halo)),
            ),
        ],
      ),
    );
  }
}

class _SlashPainter extends CustomPainter {
  _SlashPainter(this.color, this.halo);

  final Color color;
  final Color halo;

  @override
  void paint(Canvas canvas, Size size) {
    final a = Offset(size.width * 0.14, size.height * 0.12);
    final b = Offset(size.width * 0.86, size.height * 0.9);
    canvas.drawLine(
      a,
      b,
      Paint()
        ..color = halo
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      a,
      b,
      Paint()
        ..color = color
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_SlashPainter old) =>
      old.color != color || old.halo != halo;
}

/// What the pill's tap opens: one short paragraph and a "Got it".
Future<void> showAiStatusSheet(BuildContext context, AiSupervisionState state) {
  return showArsbSheet<void>(
    context: context,
    maxHeight: 260,
    builder: (sheetContext) {
      final p = ArsbPalette.of(sheetContext);
      final l10n = AppLocalizations.of(sheetContext);
      final active = state == AiSupervisionState.active;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active ? p.successContainer : p.warningContainer,
            ),
            alignment: Alignment.center,
            child: _ShieldIcon(
              color: active ? p.onSuccessContainer : p.onWarningContainer,
              slashed: !active,
              halo: active ? p.successContainer : p.warningContainer,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            active ? l10n.aiSheetActiveBody : l10n.aiSheetManualBody,
            textAlign: TextAlign.center,
            style: ArsbType.bodyMedium(p.onSurface),
          ),
          const SizedBox(height: 8),
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(double.infinity, 48),
              foregroundColor: p.link,
            ),
            onPressed: () => Navigator.of(sheetContext).pop(),
            child: Text(l10n.commonGotIt, style: ArsbType.labelLarge(p.link)),
          ),
        ],
      );
    },
  );
}
