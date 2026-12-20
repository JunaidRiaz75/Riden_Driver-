import 'package:flutter/material.dart';
import 'package:riden_driver_app/models/vehicle_facts.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/custom_text_field.dart';

/// The vehicle facts the add/edit car forms ask for: body type, seats,
/// wheelchair access and powertrain. There is deliberately no class /
/// category choice — Riden assigns the tag from these facts.
///
/// [fieldLabel] lets a form keep its own label style (the registration
/// sheet labels fields above them); without it the dropdowns carry their
/// own labels like the rest of the garage form.
class VehicleFactsFields extends StatelessWidget {
  const VehicleFactsFields({
    super.key,
    required this.bodyType,
    required this.seats,
    required this.wheelchairAccessible,
    required this.powertrain,
    required this.onBodyType,
    required this.onSeats,
    required this.onWheelchair,
    required this.onPowertrain,
    this.required = true,
    this.savedSeats,
    this.fieldLabel,
  });

  final String? bodyType;
  final String? seats;
  final bool wheelchairAccessible;
  final String? powertrain;
  final ValueChanged<String?> onBodyType;
  final ValueChanged<String?> onSeats;
  final ValueChanged<bool> onWheelchair;
  final ValueChanged<String?> onPowertrain;
  // Edit form: fields may stay unset ("keep current").
  final bool required;
  // A saved seat count outside the options (a bigger van), kept selectable.
  final String? savedSeats;
  final Widget Function(String label)? fieldLabel;

  String get _star => required ? '*' : '';

  Widget _field(String label, String hint, Widget Function(String?) build) {
    if (fieldLabel == null) return build(label);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [fieldLabel!(label), build(null)],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final seatOptions = savedSeats == null || kVehicleSeatOptions.contains(savedSeats)
        ? kVehicleSeatOptions
        : [savedSeats!, ...kVehicleSeatOptions];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _field(
          'Body Type$_star',
          '',
          (label) => CustomDropdownField(
            key: const ValueKey('vehicle-body-type'),
            label: label,
            hintText: required ? 'Select Body Type' : 'Keep current body type',
            value: bodyType,
            items: kVehicleBodyTypes.entries
                .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                .toList(),
            onChanged: (v) => onBodyType(v as String?),
          ),
        ),
        SizedBox(height: 16.h),
        _field(
          'Passenger Seats$_star',
          '',
          (label) => CustomDropdownField(
            key: const ValueKey('vehicle-seats'),
            label: label,
            hintText: required ? 'Select Seating Capacity' : 'Keep current capacity',
            value: seats,
            items: seatOptions
                .map((c) => DropdownMenuItem(
                      value: c,
                      child: Text('$c ${c == '1' ? 'Passenger' : 'Passengers'}'),
                    ))
                .toList(),
            onChanged: (v) => onSeats(v as String?),
          ),
        ),
        SizedBox(height: 16.h),
        _field(
          'Powertrain$_star',
          '',
          (label) => CustomDropdownField(
            key: const ValueKey('vehicle-powertrain'),
            label: label,
            hintText: required ? 'Select Powertrain' : 'Keep current powertrain',
            value: powertrain,
            items: kVehiclePowertrains.entries
                .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                .toList(),
            onChanged: (v) => onPowertrain(v as String?),
          ),
        ),
        SizedBox(height: 16.h),
        Container(
          padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 6.h),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16.r),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.15)
                  : Colors.black.withValues(alpha: 0.12),
            ),
            color: isDark ? Colors.white.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.85),
          ),
          child: Row(
            children: [
              Icon(Icons.accessible_rounded,
                  color: isDark ? Colors.white70 : Colors.black54, size: 20.sp),
              SizedBox(width: 12.w),
              Expanded(
                child: Text(
                  'Wheelchair accessible',
                  style: AppTypography.bodyMedium(isDark ? Colors.white : Colors.black),
                ),
              ),
              Switch(
                key: const ValueKey('vehicle-wheelchair'),
                value: wheelchairAccessible,
                activeThumbColor: RidenColors.primaryBlue,
                onChanged: onWheelchair,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A small "Electric" chip for electric vehicles.
class ElectricVehicleChip extends StatelessWidget {
  const ElectricVehicleChip({super.key});

  @override
  Widget build(BuildContext context) {
    const green = Color(0xFF27AE60);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 2.h),
      decoration: BoxDecoration(
        color: green.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10.r),
        border: Border.all(color: green.withValues(alpha: 0.6)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.bolt_rounded, color: green, size: 14.sp),
          SizedBox(width: 2.w),
          Text('Electric', style: AppTypography.caption(green)),
        ],
      ),
    );
  }
}
