import 'dart:async';

import 'package:flutter/material.dart';
import 'package:riden_driver_app/Config/scheduled_reservations_flag.dart';
import 'package:riden_driver_app/services/client_config.dart';

/// Shows [builder]'s entry ("Scheduled rides" in the Menu / Home Options)
/// only while [ScheduledReservationsFlag] is on. Off (the default, an older
/// server, no answer yet): nothing at all. Asks [ClientConfigService] for a
/// fresh answer when it appears (cached for 5 minutes, never throws), so a
/// flag switched on or off by ops shows up the next time the menu opens.
class ScheduledRidesGate extends StatefulWidget {
  const ScheduledRidesGate({super.key, required this.builder});

  final WidgetBuilder builder;

  @override
  State<ScheduledRidesGate> createState() => _ScheduledRidesGateState();
}

class _ScheduledRidesGateState extends State<ScheduledRidesGate> {
  @override
  void initState() {
    super.initState();
    unawaited(ClientConfigService.I.refresh());
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: ScheduledReservationsFlag.I,
      builder: (context, on, _) =>
          on ? widget.builder(context) : const SizedBox.shrink(),
    );
  }
}
