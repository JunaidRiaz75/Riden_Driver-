import 'package:flutter/widgets.dart';
import 'package:riden_driver_app/utils/emergency_number.dart';

/// Builds with the call-button label for this driver's emergency number
/// ("Call 000" in Australia, "Call 911" in Canada). Shows the last number
/// known on this device straight away, "Call Emergency" if none yet, and
/// updates once [EmergencyNumber.resolve] answers.
class EmergencyNumberBuilder extends StatefulWidget {
  const EmergencyNumberBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, String callLabel) builder;

  @override
  State<EmergencyNumberBuilder> createState() => _EmergencyNumberBuilderState();
}

class _EmergencyNumberBuilderState extends State<EmergencyNumberBuilder> {
  String? _number = EmergencyNumber.lastKnown;

  @override
  void initState() {
    super.initState();
    EmergencyNumber.resolve().then((n) {
      if (mounted && n != _number) setState(() => _number = n);
    });
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, EmergencyNumber.callLabel(_number));
}
