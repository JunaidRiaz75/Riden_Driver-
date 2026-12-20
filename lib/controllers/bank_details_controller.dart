import 'dart:convert';

import 'package:get/get.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/menu_summary_controller.dart';
import 'package:riden_driver_app/utils/authed_http.dart';
import 'package:riden_driver_app/utils/gst_number.dart';

/// Bank details for the weekly direct deposit.
///
/// The backend stores the account number encrypted and only ever returns
/// it masked (`•••• 3499`); this controller never keeps the full number
/// anywhere after a successful save — not in state, not on disk.
class BankDetailsController extends GetxController {
  static String get _root => ApiConstants.baseUrl.replaceAll('/auth', '');
  static String get _endpoint => '$_root/drivers/bank-details';
  static String get _gstEndpoint => '$_endpoint/gst';

  var isLoading = false.obs;
  var isSaving = false.obs;

  var hasBankDetails = false.obs;
  var accountHolder = ''.obs;
  var bankName = ''.obs;
  var institutionNumber = ''.obs;
  var transitNumber = ''.obs;
  var accountMasked = ''.obs;
  var error = ''.obs;

  /// GST/HST number (asked with the bank details). Older servers send none
  /// of the GST keys — then [gstSupported] stays false and no GST UI shows.
  var gstSupported = false.obs;
  var gstRequired = false.obs;
  var hasGstNumber = false.obs;

  /// Display form, "123456789 RT 0001" (empty when none is on file).
  var gstNumber = ''.obs;
  var isSavingGst = false.obs;

  /// Reads whichever GST keys a response carries (a save reply may carry
  /// fewer than GET does).
  void _readGst(Map<String, dynamic> d) {
    if (!d.containsKey('has_gst_number') && !d.containsKey('gst_required')) {
      return;
    }
    gstSupported.value = true;
    if (d.containsKey('gst_required')) {
      gstRequired.value = d['gst_required'] == true;
    }
    if (d.containsKey('gst_number')) {
      final n = (d['gst_number'] ?? '').toString();
      gstNumber.value = n.isEmpty ? '' : formatGstNumber(n);
    }
    if (d.containsKey('has_gst_number')) {
      hasGstNumber.value = d['has_gst_number'] == true;
    } else {
      hasGstNumber.value = gstNumber.value.isNotEmpty;
    }
  }

  // No fetch in onInit: the bank details sheet calls fetch() itself each
  // time it opens, so fetching here too would send the first request twice.
  Future<void> fetch() async {
    isLoading.value = true;
    error.value = '';
    try {
      final res = await authedGet(Uri.parse(_endpoint));
      if (res.statusCode != 200) {
        error.value = "Couldn't load your bank details. Check your connection and reopen this screen.";
      }
      if (res.statusCode == 200) {
        final d = json.decode(res.body) as Map<String, dynamic>;
        hasBankDetails.value = d['has_bank_details'] == true;
        accountHolder.value = (d['account_holder_name'] ?? '').toString();
        bankName.value = (d['bank_name'] ?? '').toString();
        institutionNumber.value = (d['institution_number'] ?? '').toString();
        transitNumber.value = (d['transit_number'] ?? '').toString();
        accountMasked.value = (d['account_masked'] ?? '').toString();
        // A full read: start from "no GST support" so an older server shows
        // no GST UI at all.
        gstSupported.value = false;
        gstRequired.value = false;
        hasGstNumber.value = false;
        gstNumber.value = '';
        _readGst(d);
      }
    } catch (_) {
      error.value = "Couldn't load your bank details. Check your connection and reopen this screen.";
    } finally {
      isLoading.value = false;
    }
  }

  /// Returns null on success, or a user-facing error message.
  Future<String?> save({
    required String holder,
    required String bank,
    required String institution,
    required String transit,
    required String account,
    String? gst,
  }) async {
    isSaving.value = true;
    try {
      final body = <String, dynamic>{
        'account_holder_name': holder,
        'bank_name': bank,
        'institution_number': institution,
        'transit_number': transit,
        'account_number': account,
      };
      // Only to a server that knows the field; "" clears a stored number.
      final gstValue = gst == null ? null : normalizeGstNumber(gst);
      if (gstSupported.value && gstValue != null) {
        body['gst_number'] = gstValue;
      }
      final res = await authedPut(
        Uri.parse(_endpoint),
        body: json.encode(body),
      );
      if (res.statusCode == 200) {
        final d = json.decode(res.body) as Map<String, dynamic>;
        hasBankDetails.value = true;
        accountHolder.value = holder;
        bankName.value = bank;
        institutionNumber.value = institution;
        transitNumber.value = transit;
        accountMasked.value = (d['account_masked'] ?? '').toString();
        if (gstSupported.value && gstValue != null) {
          gstNumber.value = gstValue.isEmpty ? '' : formatGstNumber(gstValue);
          hasGstNumber.value = gstValue.isNotEmpty;
        }
        _readGst(d);
        if (Get.isRegistered<MenuSummaryController>()) {
          Get.find<MenuSummaryController>().invalidate();
        }
        final released = d['payouts_released'];
        if (released is int && released > 0) {
          return null; // caller shows the released-payout success copy
        }
        return null;
      }
      final msg = _errorMessage(res.body);
      if (msg != null) return msg;
      return 'Could not save your bank details (HTTP ${res.statusCode}).';
    } catch (_) {
      return 'Could not reach the server. Check your connection and try again.';
    } finally {
      isSaving.value = false;
    }
  }

  /// Adds, changes or (with "") clears just the GST/HST number, without
  /// retyping the bank details. Returns null on success, or a user-facing
  /// error message.
  Future<String?> saveGst(String raw) async {
    final value = normalizeGstNumber(raw);
    if (value.isNotEmpty && !isValidGstNumber(value)) return gstFormatMessage;
    isSavingGst.value = true;
    try {
      final res = await authedPut(
        Uri.parse(_gstEndpoint),
        body: json.encode({'gst_number': value}),
      );
      if (res.statusCode == 200) {
        gstNumber.value = value.isEmpty ? '' : formatGstNumber(value);
        hasGstNumber.value = value.isNotEmpty;
        try {
          final d = json.decode(res.body);
          if (d is Map<String, dynamic>) _readGst(d);
        } catch (_) {}
        return null;
      }
      return _errorMessage(res.body) ??
          'Could not save your GST/HST number (HTTP ${res.statusCode}).';
    } catch (_) {
      return 'Could not reach the server. Check your connection and try again.';
    } finally {
      isSavingGst.value = false;
    }
  }

  /// The clearest message in a FastAPI error body: a plain `detail` string,
  /// `{code, message}`, or the first validation error. GST_NUMBER_REQUIRED
  /// also flips [gstRequired] so the form asks for the number.
  String? _errorMessage(String raw) {
    try {
      final body = json.decode(raw);
      final detail = body is Map ? body['detail'] : null;
      if (detail is String) return detail;
      if (detail is Map) {
        if (detail['code'] == 'GST_NUMBER_REQUIRED') {
          gstSupported.value = true;
          gstRequired.value = true;
        }
        final m = detail['message'];
        if (m is String && m.isNotEmpty) return m;
        if (detail['code'] == 'GST_NUMBER_REQUIRED') return gstRequiredMessage;
      }
      if (detail is List && detail.isNotEmpty) {
        final first = detail.first;
        if (first is Map && first['msg'] != null) {
          return first['msg'].toString().replaceFirst('Value error, ', '');
        }
      }
    } catch (_) {}
    return null;
  }
}
