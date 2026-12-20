import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';

/// A reusable sheet scaffold that applies the correct conic border
/// and drag handle color for both dark and light themes.
class RidenSheet extends StatelessWidget {
  final Widget child;
  final double maxHeightFactor;
  final double borderRadius;
  final bool showDragHandle;
  final EdgeInsetsGeometry? padding;

  const RidenSheet({
    super.key,
    required this.child,
    this.maxHeightFactor = 0.82,
    this.borderRadius = 30,
    this.showDragHandle = true,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * maxHeightFactor,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: context.sheetBackground,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(borderRadius.r),
              topRight: Radius.circular(borderRadius.r),
            ),
          ),
          child: CustomPaint(
            painter: ConicBorderPainter(
              radius: borderRadius,
              onlyTop: true,
              lightMode: !isDark,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showDragHandle) const RidenDragHandle(),
                if (padding != null)
                  Flexible(child: Padding(padding: padding!, child: child))
                else
                  Flexible(child: child),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

