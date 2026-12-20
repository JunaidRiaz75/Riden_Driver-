import 'package:flutter/material.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

class RadarAnimation extends StatefulWidget {
  const RadarAnimation({super.key});

  @override
  State<RadarAnimation> createState() => _RadarAnimationState();
}

class _RadarAnimationState extends State<RadarAnimation> with TickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Concentric Animated Circles
          ...List.generate(4, (index) {
            return AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                // Staggered progress for each circle
                double progress = (_controller.value + index / 4) % 1;
                
                // Opacity fades out as it expands (1.0 -> 0.0)
                double opacity = (1.0 - progress).clamp(0.0, 1.0);
                
                // Size expands from center
                double size = 50.r + (progress * 300.r);
                
                return Opacity(
                  opacity: opacity * 0.3, // Subtle layers
                  child: Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: RidenColors.primaryBlue,
                    ),
                  ),
                );
              },
            );
          }),
          
          // Solid Central Core (as seen in the image)
          Container(
            width: 40.r,
            height: 40.r,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: RidenColors.primaryBlue,
              boxShadow: [
                BoxShadow(
                  color: RidenColors.primaryBlue.withValues(alpha: 0.5),
                  blurRadius: 10.r,
                  spreadRadius: 2.r,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
