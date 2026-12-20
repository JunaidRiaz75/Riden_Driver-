import 'package:flutter/material.dart';
import 'package:riden_driver_app/models/trip_check.dart';

/// Asks the driver to double check an action. Pops true to go ahead.
class TripCheckDialog extends StatelessWidget {
  const TripCheckDialog({super.key, required this.question});

  final TripCheckQuestion question;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(question.title),
      content: Text(question.message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(question.backLabel),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(question.confirmLabel),
        ),
      ],
    );
  }
}
