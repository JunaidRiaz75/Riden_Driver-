import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/riden_submit_button.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/controllers/bank_details_controller.dart';
import 'package:riden_driver_app/Registration/gst_number_sheet.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';

/// Bank details for the weekly direct deposit.
///
/// Earnings are paid to this account every week — the driver enters
/// holder name, institution (3 digits), transit (5 digits) and account
/// number once. The server stores the account number encrypted and only
/// ever sends back a masked `•••• 3499`, which is what shows when they
/// come back to this sheet.
class BankDetailsSheet extends StatefulWidget {
  final VoidCallback onComplete;
  final bool isLoading;

  /// Lets the drag handle also swipe-to-dismiss (matching every other sheet
  /// in the app). Null (the default) keeps the handle static — this sheet
  /// previously had no way to wire this at all; home.dart's own separate
  /// top-bar back arrow remains the primary way out either way.
  final VoidCallback? onDismiss;

  const BankDetailsSheet({
    super.key,
    required this.onComplete,
    this.isLoading = false,
    this.onDismiss,
  });

  @override
  State<BankDetailsSheet> createState() => _BankDetailsSheetState();
}

class _BankDetailsSheetState extends State<BankDetailsSheet> {
  late final BankDetailsController c;
  final _formKey = GlobalKey<FormState>();

  final _holder = TextEditingController();
  final _bank = TextEditingController();
  final _institution = TextEditingController();
  final _transit = TextEditingController();
  final _account = TextEditingController();
  final _gst = TextEditingController();

  bool _editing = false;
  late final Worker _loadingWorker;

  @override
  void initState() {
    super.initState();
    c = Get.put(BankDetailsController());
    // The controller no longer fetches in onInit (and Get.put returns the
    // cached one after the first open), so the sheet owns the fetch and
    // re-reads the details each time it opens.
    c.fetch();
    // Prefill once the current details arrive (account stays masked-only).
    _loadingWorker = ever(c.isLoading, (bool loading) {
      if (!loading && mounted && !_editing) {
        _holder.text = c.accountHolder.value;
        _bank.text = c.bankName.value;
        _institution.text = c.institutionNumber.value;
        _transit.text = c.transitNumber.value;
        _gst.text = c.gstNumber.value;
      }
    });
  }

  @override
  void dispose() {
    _loadingWorker.dispose();
    for (final t in [_holder, _bank, _institution, _transit, _account, _gst]) {
      t.dispose();
    }
    super.dispose();
  }

  bool get _dark => Theme.of(context).brightness == Brightness.dark;

  InputDecoration _dec(String label, {String? hint}) => InputDecoration(
    labelText: label,
    hintText: hint,
    labelStyle: AppTypography.bodySmall(
      _dark ? Colors.white60 : Colors.black54,
    ),
    hintStyle: AppTypography.bodySmall(_dark ? Colors.white24 : Colors.black26),
    filled: true,
    fillColor: _dark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.9),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14.r),
      borderSide: BorderSide.none,
    ),
    contentPadding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
  );

  String? _digits(String? v, int exact, String what) {
    final t = (v ?? '').trim();
    if (t.length != exact || int.tryParse(t) == null) {
      return '$what is exactly $exact digits';
    }
    return null;
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final err = await c.save(
      holder: _holder.text.trim(),
      bank: _bank.text.trim(),
      institution: _institution.text.trim(),
      transit: _transit.text.trim(),
      account: _account.text.replaceAll(RegExp(r'[\s-]'), ''),
      gst: c.gstSupported.value ? _gst.text : null,
    );
    if (!mounted) return;
    if (err != null) {
      RidenSnackbar.warning(title: 'Not saved', message: err);
      return;
    }
    _account.clear(); // never keep the full number around after saving
    setState(() => _editing = false);
    RidenSnackbar.success(
      title: 'Bank details saved',
      message: 'Your weekly earnings will be deposited to this account.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final textColor = _dark ? Colors.white : Colors.black;
    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.92,
          // Tablets: the same phone-width column as the rest of the app.
          maxWidth: TabletLayout.sheetMaxWidth(context),
        ),
        child: MediaQuery.removePadding(context: context, removeLeft: true, removeRight: true, child: Container(
          decoration: BoxDecoration(
            color: _dark ? const Color(0xFF100D30) : const Color(0xFFE7EFFC),
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(30.r),
              topRight: Radius.circular(30.r),
            ),
          ),
          child: CustomPaint(
            painter: ConicBorderPainter(
              radius: 30,
              onlyTop: true,
              lightMode: !_dark,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RidenDragHandle(onDismiss: widget.onDismiss),
                Flexible(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.only(
                      left: 24.w,
                      right: 24.w,
                      top: 20.h,
                      bottom: MediaQuery.of(context).viewInsets.bottom + 20.h,
                    ),
                    child: Obx(() {
                      final saved = c.hasBankDetails.value && !_editing;
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: Text(
                              'Payouts',
                              style: AppTypography.h1(textColor),
                            ),
                          ),
                          SizedBox(height: 6.h),
                          Center(
                            child: Text(
                              'Earnings are deposited to your bank account '
                              'every week.',
                              textAlign: TextAlign.center,
                              style: AppTypography.bodyMedium(
                                _dark ? Colors.white70 : Colors.black87,
                              ),
                            ),
                          ),
                          SizedBox(height: 24.h),
                          if (c.isLoading.value)
                            Padding(
                              padding: EdgeInsets.symmetric(vertical: 40.h),
                              child: const Center(
                                child: CircularProgressIndicator(),
                              ),
                            )
                          else if (c.error.value.isNotEmpty &&
                              !c.hasBankDetails.value)
                            // Loading failed — don't show an empty form as if
                            // nothing were on file.
                            Padding(
                              padding: EdgeInsets.symmetric(vertical: 24.h),
                              child: Column(
                                children: [
                                  Text(
                                    c.error.value,
                                    textAlign: TextAlign.center,
                                    style: AppTypography.bodyMedium(
                                      _dark ? Colors.white70 : Colors.black87,
                                    ),
                                  ),
                                  SizedBox(height: 12.h),
                                  TextButton(
                                    onPressed: c.fetch,
                                    child: const Text('Try again'),
                                  ),
                                ],
                              ),
                            )
                          else if (saved)
                            _savedCard(textColor)
                          else
                            _form(textColor),
                          SizedBox(height: 20.h),
                        ],
                      );
                    }),
                  ),
                ),
              ],
            ),
          ),
        )),
      ),
    );
  }

  Widget _savedCard(Color textColor) {
    return Container(
      padding: EdgeInsets.all(24.r),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20.r),
        border: Border.all(
          color: _dark
              ? Colors.white.withValues(alpha: 0.1)
              : Colors.white.withValues(alpha: 0.4),
        ),
        color: _dark
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.white.withValues(alpha: 0.85),
      ),
      child: Column(
        children: [
          Icon(Icons.account_balance, size: 56.sp, color: Colors.green),
          SizedBox(height: 14.h),
          Text('Direct deposit is set up', style: AppTypography.h3(textColor)),
          SizedBox(height: 14.h),
          _row('Account holder', c.accountHolder.value),
          if (c.bankName.value.isNotEmpty) _row('Bank', c.bankName.value),
          _row(
            'Institution · Transit',
            '${c.institutionNumber.value} · ${c.transitNumber.value}',
          ),
          _row('Account', c.accountMasked.value),
          if (c.gstSupported.value && c.gstNumber.value.isNotEmpty)
            KeyedSubtree(
              key: const Key('gst_saved_row'),
              child: _row('GST/HST number', c.gstNumber.value),
            )
          else if (c.gstSupported.value && !c.hasGstNumber.value)
            GstMissingNote(onAdd: () => showGstNumberSheet(context, c)),
          SizedBox(height: 20.h),
          RidenSubmitButton(
            text: 'Continue',
            isLoading: false,
            onTap: widget.onComplete,
          ),
          SizedBox(height: 10.h),
          TextButton(
            onPressed: () => setState(() => _editing = true),
            child: Text(
              'Change bank account',
              style: AppTypography.button(AppColors.primaryBlue),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
    padding: EdgeInsets.symmetric(vertical: 4.h),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: AppTypography.bodySmall(
            _dark ? Colors.white54 : Colors.black54,
          ),
        ),
        SizedBox(width: 12.w),
        // Flexible so a long value (e.g. the GST/HST number) wraps instead
        // of overflowing on a narrow phone.
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: AppTypography.bodyMedium(
              _dark ? Colors.white : Colors.black,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _form(Color textColor) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _holder,
            textCapitalization: TextCapitalization.words,
            style: AppTypography.bodyMedium(textColor),
            decoration: _dec(
              'Account holder name',
              hint: 'Exactly as it appears at your bank',
            ),
            validator: (v) => (v ?? '').trim().length < 2
                ? 'Enter the account holder name'
                : null,
          ),
          SizedBox(height: 12.h),
          TextFormField(
            controller: _bank,
            textCapitalization: TextCapitalization.words,
            style: AppTypography.bodyMedium(textColor),
            decoration: _dec('Bank name (optional)', hint: 'e.g. RBC, TD'),
          ),
          SizedBox(height: 12.h),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _institution,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(3),
                  ],
                  style: AppTypography.bodyMedium(textColor),
                  decoration: _dec('Institution', hint: '3 digits'),
                  validator: (v) => _digits(v, 3, 'Institution'),
                ),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: TextFormField(
                  controller: _transit,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(5),
                  ],
                  style: AppTypography.bodyMedium(textColor),
                  decoration: _dec('Transit', hint: '5 digits'),
                  validator: (v) => _digits(v, 5, 'Transit'),
                ),
              ),
            ],
          ),
          SizedBox(height: 12.h),
          TextFormField(
            controller: _account,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(12),
            ],
            style: AppTypography.bodyMedium(textColor),
            decoration: _dec(
              'Account number',
              hint: c.hasBankDetails.value
                  ? 'Currently ${c.accountMasked.value}'
                  : '7–12 digits',
            ),
            validator: (v) {
              final t = (v ?? '').replaceAll(RegExp(r'[\s-]'), '');
              if (t.length < 7 || t.length > 12 || int.tryParse(t) == null) {
                return 'Account number is 7–12 digits';
              }
              return null;
            },
          ),
          SizedBox(height: 8.h),
          Text(
            'Your account number is encrypted and never shown in full '
            'again — only the last 4 digits.',
            style: AppTypography.bodySmall(
              _dark ? Colors.white38 : Colors.black45,
            ),
          ),
          if (c.gstSupported.value) ...[
            SizedBox(height: 16.h),
            GstNumberField(
              fieldKey: const Key('gst_field'),
              controller: _gst,
              required: c.gstRequired.value,
            ),
          ],
          SizedBox(height: 20.h),
          Obx(
            () => RidenSubmitButton(
              text: 'Save bank details',
              isLoading: c.isSaving.value,
              onTap: _save,
            ),
          ),
          if (c.hasBankDetails.value) ...[
            SizedBox(height: 10.h),
            Center(
              child: TextButton(
                onPressed: () => setState(() => _editing = false),
                child: Text(
                  'Cancel',
                  style: AppTypography.button(
                    _dark ? Colors.white54 : Colors.black54,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
