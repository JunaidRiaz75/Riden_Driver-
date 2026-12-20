import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'package:riden_driver_app/screens/demand_map/demand_map_screen.dart';

/// Flame button on the home map — opens the full-screen Demand Map.
class DemandMapButton extends StatelessWidget {
  const DemandMapButton({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Demand map',
      child: GestureDetector(
        onTap: () => Get.to(() => const DemandMapScreen()),
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: const Color(0xFF2E2A66),
            borderRadius: BorderRadius.circular(8),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFF59E0B).withValues(alpha: 0.45),
                blurRadius: 10,
                spreadRadius: 1,
              ),
            ],
          ),
          child: const Icon(Icons.local_fire_department, color: Color(0xFFF59E0B), size: 20),
        ),
      ),
    );
  }
}
