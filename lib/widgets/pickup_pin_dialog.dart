import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// "Enter pickup PIN": the dialog the driver sees on Start for a PIN ride.
///
/// [notice] swaps the hint for a red-tinted message above the digits (the
/// ride has no saved PIN and the rider has to make a new one). [reset]
/// clears the typed digits when it fires: the rider made a new PIN, so
/// whatever was typed is the old code.
class PickupPinDialog extends StatefulWidget {
  const PickupPinDialog({super.key, this.notice, this.reset});

  static const String hintLead =
      'Ask the rider for their 4-digit code before starting the trip. '
      'If they can\'t find it, they can tap ';
  static const String hintBold = 'New PIN';
  static const String hintTail = ' in their app.';
  static const String missingNotice =
      'This ride\'s PIN is missing. Ask the rider to tap New PIN in their '
      'app, then enter it here.';

  final String? notice;
  final Listenable? reset;

  @override
  State<PickupPinDialog> createState() => _PickupPinDialogState();
}

class _PickupPinDialogState extends State<PickupPinDialog> {
  final TextEditingController _ctrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.reset?.addListener(_clear);
  }

  @override
  void dispose() {
    widget.reset?.removeListener(_clear);
    _ctrl.dispose();
    super.dispose();
  }

  void _clear() => _ctrl.clear();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Enter pickup PIN'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          widget.notice == null ? _hint() : _noticeBox(widget.notice!),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrl,
            autofocus: true,
            keyboardType: TextInputType.number,
            maxLength: 4,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 24,
              letterSpacing: 12,
              fontWeight: FontWeight.w700,
            ),
            decoration: const InputDecoration(counterText: ''),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Get.back(result: null),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () => Get.back(result: _ctrl.text.trim()),
          child: const Text('Start trip'),
        ),
      ],
    );
  }

  Widget _hint() => const Text.rich(
    TextSpan(
      children: [
        TextSpan(text: PickupPinDialog.hintLead),
        TextSpan(
          text: PickupPinDialog.hintBold,
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        TextSpan(text: PickupPinDialog.hintTail),
      ],
    ),
    style: TextStyle(fontSize: 13),
  );

  Widget _noticeBox(String text) => Container(
    key: const ValueKey('pin-notice'),
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      color: const Color(0xFFEA4242).withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(
        color: const Color(0xFFEA4242).withValues(alpha: 0.35),
      ),
    ),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 12,
        height: 1.35,
        color: Color(0xFFFFB4A8),
      ),
    ),
  );
}
