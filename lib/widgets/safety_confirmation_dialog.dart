import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// First confirmation shown before opening the active-ride safety actions.
class SafetyConfirmationDialog extends StatelessWidget {
  const SafetyConfirmationDialog({
    super.key,
    required this.onCallOrShareTrip,
    required this.onGetHelp,
    required this.onCancel,
  });

  final VoidCallback onCallOrShareTrip;
  final VoidCallback onGetHelp;
  final VoidCallback onCancel;

  static const Color _background = Color(0xFF0D0A22);
  static const Color _secondaryText = Color(0xFFAAA8C1);
  static const Color _danger = Color(0xFFEB3D45);

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: _background,
      insetPadding: const EdgeInsets.symmetric(horizontal: 22),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Are you in danger?',
              style: GoogleFonts.poppins(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Calling for help will dial your local emergency number. Only use this in an emergency.',
              style: GoogleFonts.poppins(
                color: _secondaryText,
                fontSize: 13,
                height: 1.5,
                fontWeight: FontWeight.w400,
              ),
            ),
            const SizedBox(height: 26),
            Row(
              children: [
                Expanded(
                  child: _DialogTextAction(
                    label: 'Call / share trip',
                    onPressed: onCallOrShareTrip,
                  ),
                ),
                _DialogTextAction(label: 'Cancel', onPressed: onCancel),
                const SizedBox(width: 6),
                _GetHelpButton(onPressed: onGetHelp),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DialogTextAction extends StatelessWidget {
  const _DialogTextAction({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: SafetyConfirmationDialog._secondaryText,
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 10),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.poppins(fontSize: 10, fontWeight: FontWeight.w500),
      ),
    );
  }
}

class _GetHelpButton extends StatelessWidget {
  const _GetHelpButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Flexible(
      child: SizedBox(
        height: 42,
        child: FilledButton(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: SafetyConfirmationDialog._danger,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 7),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: Text(
            'Yes, get help',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.poppins(
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
