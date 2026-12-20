import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/custom_text_field.dart';

/// The driver's licence number, read-only. The server puts it on the
/// profile once the licence is approved; nothing shows before that, and
/// the driver can't edit it here (a correction goes through Support).
class LicenceNumberField extends StatefulWidget {
  const LicenceNumberField({super.key, required this.licenceNumber});

  final String licenceNumber;

  @override
  State<LicenceNumberField> createState() => _LicenceNumberFieldState();
}

class _LicenceNumberFieldState extends State<LicenceNumberField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.licenceNumber.trim(),
  );

  @override
  void didUpdateWidget(LicenceNumberField old) {
    super.didUpdateWidget(old);
    final value = widget.licenceNumber.trim();
    if (_controller.text != value) _controller.text = value;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.licenceNumber.trim().isEmpty) return const SizedBox.shrink();
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: EdgeInsets.only(top: 20.h),
      child: CustomTextField(
        key: const Key('account-licence-number'),
        label: 'Licence number',
        controller: _controller,
        readOnly: true,
        suffixIcon: Icon(
          Icons.lock_outline,
          size: 18.sp,
          color: dark ? Colors.white54 : Colors.black45,
        ),
      ),
    );
  }
}
