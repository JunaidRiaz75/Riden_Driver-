import 'package:flutter/material.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_entrance.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_tokens.dart';

/// A thin, full-width surface with a 4 px accent edge on its left: the shape
/// of every ARSB notice that lives at the top of a screen.
///
/// The accent colour carries the tone, but never alone: there is always an
/// icon and words, and the whole banner is one screen-reader item.
class AccentBanner extends StatelessWidget {
  const AccentBanner({
    super.key,
    required this.accent,
    required this.icon,
    required this.child,
    this.onTap,
    this.trailing,
    this.semanticsLabel,
    this.animate = true,
    this.minHeight = 56,
  });

  final Color accent;
  final IconData icon;

  /// The message (usually a Text).
  final Widget child;

  /// Makes the whole body tappable; the [trailing] control stays separate.
  final VoidCallback? onTap;

  /// E.g. a 48x48 dismiss button.
  final Widget? trailing;

  final String? semanticsLabel;

  /// Slide down from above on first build.
  final bool animate;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    final radius = BorderRadius.circular(12);

    final body = Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Icon(icon, color: accent, size: 24),
          const SizedBox(width: 12),
          Expanded(child: child),
        ],
      ),
    );

    final main = onTap == null
        ? body
        : InkWell(onTap: onTap, child: body);

    Widget banner = Material(
      color: p.surface,
      elevation: p.dark ? 0 : 1,
      shadowColor: Colors.black26,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: minHeight),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ExcludeSemantics(child: Container(width: 4, color: accent)),
              Expanded(
                child: semanticsLabel == null
                    ? main
                    : MergeSemantics(
                        child: Semantics(
                          container: true,
                          button: onTap != null,
                          label: semanticsLabel,
                          excludeSemantics: true,
                          onTap: onTap,
                          child: main,
                        ),
                      ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );

    // The hairline keeps the banner readable on a busy map and in light mode.
    banner = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: p.outline.withValues(alpha: 0.6)),
      ),
      child: banner,
    );
    return animate ? ArsbEntrance.banner(child: banner) : banner;
  }
}
