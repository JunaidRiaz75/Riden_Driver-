import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:riden_driver_app/models/driver_sos.dart';
import 'package:riden_driver_app/services/driver_sos.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_haptics.dart';

/// The driver's SOS button: a red rounded square with a white shield and label.
/// A tap or a 1 s press opens the 3 s countdown.
class SosButton extends StatelessWidget {
  const SosButton({
    super.key,
    this.onPressed,
    this.size = SosButton.defaultSize,
  });

  static const double defaultSize = 45;

  /// Distance from the screen's left edge, shared by every placement so the
  /// button never moves sideways between screens.
  static const double edgeInset = 18;

  /// Defaults to starting the countdown on [DriverSos.I].
  final VoidCallback? onPressed;
  final double size;

  void _press() {
    ArsbHaptics.heavy();
    final cb = onPressed;
    if (cb != null) {
      cb();
    } else {
      DriverSos.I.begin(source: SosSource.appButton);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Emergency SOS',
      hint: 'Opens a 3 second countdown before alerting Riden',
      excludeSemantics: true,
      onTap: _press,
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: <Type, GestureRecognizerFactory>{
          TapGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                TapGestureRecognizer.new,
                (r) => r.onTap = _press,
              ),
          LongPressGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                () => LongPressGestureRecognizer(
                  duration: const Duration(seconds: 1),
                ),
                (r) => r.onLongPress = _press,
              ),
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              key: const ValueKey('sos-button'),
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: const Color(0xFFE9424A),
                borderRadius: BorderRadius.circular(size * 0.22),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFF4434B).withValues(alpha: 0.4),
                    blurRadius: 14,
                    spreadRadius: 1,
                  ),
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 6,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Center(
                child: Icon(
                  Icons.shield_rounded,
                  size: size * 0.56,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(height: 3),
            Text(
              'SOS',
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                color: const Color(0xFFE9424A),
                fontSize: size * 0.23,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.2,
                height: 1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
