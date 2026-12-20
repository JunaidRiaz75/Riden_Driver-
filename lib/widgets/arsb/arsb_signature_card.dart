import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_tokens.dart';

/// The ARSB card frame (design preview): a blurred dark panel, a 4 px citron
/// bar down the left edge, and the content inset past the bar. Used on ARSB
/// cards ONLY; the driver app's own cards keep their existing look.
class ArsbSignatureCard extends StatelessWidget {
  const ArsbSignatureCard({
    super.key,
    required this.child,
    this.radius = 28,
    this.borderColor,
    this.padding = const EdgeInsets.fromLTRB(22, 16, 16, 16),
  });

  final Widget child;
  final double radius;

  /// Replaces the hairline border (a safety card uses the alert red).
  final Color? borderColor;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    return ClipRRect(
      borderRadius: r,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: ArsbSignature.panel,
            borderRadius: r,
            border: Border.all(color: borderColor ?? ArsbSignature.panelBorder),
          ),
          child: Stack(
            children: [
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: ArsbSignature.barWidth,
                child: const ColoredBox(
                  key: Key('arsb-citron-bar'),
                  color: ArsbSignature.citron,
                ),
              ),
              Padding(padding: padding, child: child),
            ],
          ),
        ),
      ),
    );
  }
}

/// The small mono "ARSB · ..." line that opens an ARSB card: a citron dot and
/// the label in upper case, wide-tracked.
class ArsbEyebrow extends StatelessWidget {
  const ArsbEyebrow(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: const BoxDecoration(
            color: ArsbSignature.citron,
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: ArsbSignature.citron, blurRadius: 8)],
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ArsbSignature.mono(
              ArsbSignature.citron,
              size: 10,
              letterSpacing: 1.6,
            ),
          ),
        ),
      ],
    );
  }
}
