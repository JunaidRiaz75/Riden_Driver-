import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';

class MapIconButton extends StatelessWidget {
  final VoidCallback? onTap;

  const MapIconButton({super.key, this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: const Color(0xFF2E2A66),
          borderRadius: BorderRadius.circular(8.r),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.4),
              blurRadius: 10.r,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Icon(Icons.my_location_rounded, color: Colors.white, size: 18.sp),
      ),
    );
  }
}
