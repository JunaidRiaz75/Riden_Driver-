import 'package:flutter/material.dart';
import 'package:riden_driver_app/controllers/bank_details_controller.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/gst_number.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/Menu/Document/close_sheet.dart';
import 'package:riden_driver_app/widgets/riden_submit_button.dart';
import 'package:url_launcher/url_launcher.dart';

/// GST/HST number pieces shared by the bank details form and the Payments
/// screen: the field, the "How to register" link, the missing-number note
/// and the small sheet that saves just the number.

/// Opens a link in the browser. Tests swap it out.
@visibleForTesting
Future<bool> Function(Uri url) gstLinkLauncher = (url) =>
    launchUrl(url, mode: LaunchMode.externalApplication);

InputDecoration gstInputDecoration(bool dark) => InputDecoration(
  labelText: 'GST/HST number',
  hintText: '123456789 RT 0001',
  helperText: gstHelpText,
  helperMaxLines: 3,
  errorMaxLines: 3,
  labelStyle: AppTypography.bodySmall(dark ? Colors.white60 : Colors.black54),
  hintStyle: AppTypography.bodySmall(dark ? Colors.white24 : Colors.black26),
  helperStyle: AppTypography.bodySmall(dark ? Colors.white38 : Colors.black45),
  filled: true,
  fillColor: dark
      ? Colors.white.withValues(alpha: 0.06)
      : Colors.white.withValues(alpha: 0.9),
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(14.r),
    borderSide: BorderSide.none,
  ),
  contentPadding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
);

class GstNumberField extends StatelessWidget {
  final TextEditingController controller;
  final bool required;
  final Key? fieldKey;

  const GstNumberField({
    super.key,
    required this.controller,
    required this.required,
    this.fieldKey,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          key: fieldKey,
          controller: controller,
          textCapitalization: TextCapitalization.characters,
          autocorrect: false,
          style: AppTypography.bodyMedium(dark ? Colors.white : Colors.black),
          decoration: gstInputDecoration(dark),
          validator: (v) => validateGstInput(v, required: required),
        ),
        const GstRegisterLink(),
      ],
    );
  }
}

class GstRegisterLink extends StatelessWidget {
  const GstRegisterLink({super.key});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        key: const Key('gst_register_link'),
        style: TextButton.styleFrom(
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 4.h),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: () async {
          try {
            await gstLinkLauncher(gstRegisterUrl);
          } catch (_) {}
        },
        child: Text(
          'How to register',
          style: AppTypography.bodySmall(AppColors.primaryBlue).copyWith(
            decoration: TextDecoration.underline,
            decorationColor: AppColors.primaryBlue,
          ),
        ),
      ),
    );
  }
}

/// Soft amber note on the Payments screen when no GST/HST number is on file.
class GstMissingNote extends StatelessWidget {
  final VoidCallback onAdd;

  const GstMissingNote({super.key, required this.onAdd});

  static const _amber = Color(0xFFC77D0A);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? Colors.white : Colors.black;
    return Container(
      key: const Key('gst_missing_note'),
      width: double.infinity,
      margin: EdgeInsets.only(top: 12.h),
      padding: EdgeInsets.all(12.r),
      decoration: BoxDecoration(
        color: _amber.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(color: _amber.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.info_outline, color: _amber, size: 18),
              SizedBox(width: 8.w),
              Expanded(
                child: Text(
                  'Add your GST/HST number',
                  style: AppTypography.bodyMedium(
                    fg,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          SizedBox(height: 4.h),
          Text(
            gstHelpText,
            style: AppTypography.bodySmall(
              dark ? Colors.white70 : Colors.black54,
            ).copyWith(height: 1.35),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: const Key('gst_add_button'),
              onPressed: onAdd,
              child: Text(
                'Add GST/HST number',
                style: AppTypography.button(AppColors.primaryBlue),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens the small sheet that saves only the GST/HST number
/// (PUT /drivers/bank-details/gst).
Future<void> showGstNumberSheet(BuildContext context, BankDetailsController c) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => GstNumberSheet(controller: c),
  );
}

class GstNumberSheet extends StatefulWidget {
  final BankDetailsController controller;

  const GstNumberSheet({super.key, required this.controller});

  @override
  State<GstNumberSheet> createState() => _GstNumberSheetState();
}

class _GstNumberSheetState extends State<GstNumberSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _gst = TextEditingController(
    text: widget.controller.gstNumber.value,
  );
  bool _saving = false;

  @override
  void dispose() {
    _gst.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    // The field is required here: the driver came to add a number.
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    final err = await widget.controller.saveGst(_gst.text);
    if (!mounted) return;
    setState(() => _saving = false);
    if (err != null) {
      RidenSnackbar.warning(title: 'Not saved', message: err);
      return;
    }
    Navigator.of(context).pop();
    RidenSnackbar.success(
      title: 'GST/HST number saved',
      message: 'Thanks — it is now on file with your bank details.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final textColor = dark ? Colors.white : Colors.black;
    return Container(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF100D30) : const Color(0xFFE7EFFC),
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(30.r),
          topRight: Radius.circular(30.r),
        ),
      ),
      child: CustomPaint(
        painter: ConicBorderPainter(
          radius: 30,
          onlyTop: true,
          lightMode: !dark,
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: EdgeInsets.only(
              left: 24.w,
              right: 24.w,
              bottom: MediaQuery.of(context).viewInsets.bottom + 20.h,
            ),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  RidenDragHandle(
                    key: const Key('gst-number-drag-handle'),
                    onDismiss: () => closeSheetRoute(context),
                  ),
                  SizedBox(height: 12.h),
                  Center(
                    child: Text(
                      'GST/HST number',
                      style: AppTypography.h3(textColor),
                    ),
                  ),
                  SizedBox(height: 16.h),
                  GstNumberField(
                    fieldKey: const Key('gst_sheet_field'),
                    controller: _gst,
                    required: true,
                  ),
                  SizedBox(height: 16.h),
                  RidenSubmitButton(
                    key: const Key('gst_sheet_save'),
                    text: 'Save GST/HST number',
                    isLoading: _saving,
                    onTap: _save,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
