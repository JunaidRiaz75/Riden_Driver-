import 'package:flutter/material.dart';
import 'package:riden_driver_app/l10n/app_localizations.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_tokens.dart';
import 'package:shimmer/shimmer.dart';

/// A shimmer skeleton wired to the theme: build the loading state out of
/// [ArsbSkeletonBox]es shaped like the real widget and wrap them in this.
/// With reduced motion on, the skeleton is still but still visible.
class ArsbShimmer extends StatelessWidget {
  const ArsbShimmer({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    return Semantics(
      label: AppLocalizations.of(context).arsbLoadingSemantics,
      excludeSemantics: true,
      child: Shimmer.fromColors(
        enabled: !ArsbMotion.reduced(context),
        baseColor: Color.alphaBlend(
          p.onSurface.withValues(alpha: p.dark ? 0.10 : 0.07),
          p.surface,
        ),
        highlightColor: Color.alphaBlend(
          p.onSurface.withValues(alpha: p.dark ? 0.20 : 0.14),
          p.surface,
        ),
        child: child,
      ),
    );
  }
}

/// One block of a skeleton. Colour is irrelevant (the shimmer paints over it);
/// it only gives the shape and size.
class ArsbSkeletonBox extends StatelessWidget {
  const ArsbSkeletonBox({
    super.key,
    this.width,
    this.height = 14,
    this.radius = 6,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}
