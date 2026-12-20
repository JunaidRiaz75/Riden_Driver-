import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/Menu/Document/document_checklist.dart';
import 'package:riden_driver_app/utils/authed_http.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/widgets/riden_submit_button.dart';
import 'package:riden_driver_app/Registration/document_guideline_sheet.dart';
import 'package:riden_driver_app/Registration/document_pages_sheet.dart';
import 'package:riden_driver_app/Menu/Document/close_sheet.dart';

/// Checklist of this vehicle's required paperwork, opened from an explicit
/// "Upload Vehicle Documents" button — same look as the Registration sheet's
/// driver-document list, plus per-document review status (Not Uploaded /
/// Pending / Approved / Rejected / Expired) since a vehicle's documents go
/// through the same admin review as the driver's own.
class VehicleDocumentsSheet extends StatefulWidget {
  final String vehicleId;
  final bool closeAfterUpload;
  final bool showContinueWhenComplete;

  const VehicleDocumentsSheet({
    super.key,
    required this.vehicleId,
    this.closeAfterUpload = true,
    this.showContinueWhenComplete = false,
  });

  @override
  State<VehicleDocumentsSheet> createState() => _VehicleDocumentsSheetState();
}

class _VehicleDocumentsSheetState extends State<VehicleDocumentsSheet> {
  bool _loading = true;
  // The checklist call failed, so an empty list means "couldn't load"
  // rather than "nothing required".
  bool _loadFailed = false;
  List<Map<String, dynamic>> _documents = [];

  bool get _allDocumentsComplete => _documents.every((document) {
    if (document['exempt'] == true) return true;
    final status = document['status']?.toString().toLowerCase();
    return document['uploaded'] == true &&
        status != 'rejected' &&
        status != 'expired';
  });

  bool get _canClose =>
      !widget.showContinueWhenComplete ||
      (!_loading && !_loadFailed && _allDocumentsComplete);

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// The required list and each document's upload/review status both come
  /// from this vehicle's own checklist, which the server scopes to the
  /// market of the vehicle's driver. It used to need a market id cached on
  /// the phone (wiped by logout) to fetch /markets/{id}/document-requirements
  /// first, so after a re-login the list came up empty.
  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _loadFailed = false;
      });
    }
    final authController = Get.find<AuthController>();

    List<Map<String, dynamic>> documents = [];
    var failed = false;
    try {
      await authController.ready.timeout(const Duration(seconds: 8));
      final res = await authedGet(
        Uri.parse(
          ApiConstants.vehicleDocumentsChecklistEndpoint(widget.vehicleId),
        ),
      );
      if (res.statusCode == 200) {
        documents = DriverDocumentChecklist.vehicleRows(json.decode(res.body));
      } else {
        failed = true;
      }
    } catch (_) {
      failed = true;
    }

    if (mounted) {
      setState(() {
        _documents = documents;
        _loadFailed = failed;
        _loading = false;
      });
    }
  }

  void _startUpload(Map<String, dynamic> doc) {
    final key = doc['key']?.toString() ?? '';
    final label = doc['label']?.toString() ?? key;
    final rejectionReason = doc['rejection_reason']?.toString();
    final baseDescription = doc['description']?.toString().isNotEmpty == true
        ? doc['description'].toString()
        : 'Please ensure your document is clear, well-lit, and all four corners are visible for a successful verification.';
    final description =
        (doc['status']?.toString() == 'rejected' &&
            rejectionReason != null &&
            rejectionReason.isNotEmpty)
        ? 'Previously rejected: $rejectionReason\n\n$baseDescription'
        : baseDescription;

    Get.bottomSheet(
      Builder(
        builder: (sheetContext) => DocumentGuidelineSheet(
          title: label,
          description: description,
          buttonText: 'Continue',
          onContinue: () {
            closeSheetRoute(sheetContext);
            _showUploadStep(key, label, doc);
          },
        ),
      ),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      enableDrag: false,
    );
  }

  /// Every page of the document, one Submit. The instant photo check of
  /// page 1 is advice here too; the upload carries its qc_token.
  void _showUploadStep(String key, String label, Map<String, dynamic> doc) {
    final authController = Get.find<AuthController>();
    showDocumentPagesSheet(
      title: 'Upload $label',
      documentType: key,
      vehicleId: widget.vehicleId,
      row: doc,
      upload: (s) => authController.uploadVehicleDocumentPages(
        widget.vehicleId,
        key,
        s.pages,
        pageLabels: s.labels,
        expiryDate: s.expiryDate,
        qcToken: s.qcToken,
      ),
      onUploaded: () {
        RidenSnackbar.success(
          title: 'Success',
          message: '$label uploaded successfully',
        );
        if (widget.closeAfterUpload) {
          closeSheetRoute(context);
        } else {
          _load();
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return PopScope(
      canPop: _canClose,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight:
                (MediaQuery.of(context).size.height -
                    MediaQuery.of(context).viewInsets.bottom) *
                0.9,
            maxWidth: TabletLayout.sheetMaxWidth(context),
          ),
          child: Container(
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF100D30) : const Color(0xFFE7EFFC),
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(30.r),
                topRight: Radius.circular(30.r),
              ),
            ),
            child: CustomPaint(
              painter: ConicBorderPainter(
                radius: 30,
                onlyTop: true,
                lightMode: !isDark,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RidenDragHandle(
                    onDismiss: _canClose
                        ? () => closeSheetRoute(context)
                        : null,
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.symmetric(
                        horizontal: 24.w,
                        vertical: 20.h,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Vehicle Documents',
                            style: AppTypography.h2(
                              isDark ? Colors.white : Colors.black,
                            ),
                          ),
                          SizedBox(height: 20.h),
                          Container(
                            width: double.infinity,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(20.r),
                              border: Border.all(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.1)
                                    : Colors.white.withValues(alpha: 0.4),
                              ),
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.05)
                                  : Colors.white.withValues(alpha: 0.85),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(20.r),
                              child: _loading
                                  ? Padding(
                                      padding: EdgeInsets.all(24.r),
                                      child: const Center(
                                        child: CircularProgressIndicator(),
                                      ),
                                    )
                                  : _documents.isEmpty
                                  ? Padding(
                                      padding: EdgeInsets.all(20.r),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            _loadFailed
                                                ? "Couldn't load this vehicle's documents. Check your connection and try again."
                                                : 'No vehicle documents required in your city yet.',
                                            style: AppTypography.bodyMedium(
                                              isDark
                                                  ? Colors.white70
                                                  : Colors.black87,
                                            ),
                                          ),
                                          if (_loadFailed)
                                            TextButton(
                                              onPressed: _load,
                                              child: const Text('Try again'),
                                            ),
                                        ],
                                      ),
                                    )
                                  : Column(
                                      children: [
                                        for (
                                          int i = 0;
                                          i < _documents.length;
                                          i++
                                        ) ...[
                                          _buildItem(_documents[i]),
                                          if (i < _documents.length - 1)
                                            _buildDivider(isDark),
                                        ],
                                      ],
                                    ),
                            ),
                          ),
                          SizedBox(height: 20.h),
                          if (widget.showContinueWhenComplete &&
                              !_loading &&
                              !_loadFailed &&
                              _allDocumentsComplete) ...[
                            RidenSubmitButton(
                              key: const Key('vehicle-documents-continue'),
                              text: 'Continue',
                              onTap: () => closeSheetRoute(context),
                            ),
                            SizedBox(height: 16.h),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildItem(Map<String, dynamic> doc) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final label = doc['label']?.toString() ?? doc['key']?.toString() ?? '';
    final uploaded = doc['uploaded'] == true;
    final status = doc['status']?.toString();
    // Riden marked it as not needed for this driver: faded, read-only.
    final exempt = doc['exempt'] == true;

    String statusText;
    Color statusColor;
    IconData statusIcon;
    if (exempt && !uploaded) {
      statusText = 'Not needed for you';
      statusColor = Colors.grey;
      statusIcon = Icons.remove_circle_outline;
    } else if (!uploaded) {
      statusText = 'Not Uploaded';
      statusColor = Colors.grey;
      statusIcon = Icons.upload_file_outlined;
    } else {
      switch (status) {
        case 'approved':
          statusText = 'Approved';
          statusColor = Colors.green;
          statusIcon = Icons.check_circle;
          break;
        case 'rejected':
          statusText = 'Rejected';
          statusColor = Colors.red;
          statusIcon = Icons.cancel;
          break;
        case 'expired':
          statusText = 'Expired';
          statusColor = Colors.orange;
          statusIcon = Icons.error_outline;
          break;
        case 'pending':
        default:
          statusText = 'Pending';
          statusColor = Colors.orange;
          statusIcon = Icons.hourglass_empty;
      }
    }

    // Missing, rejected, and expired documents can be (re-)uploaded right
    // from here; approved/pending ones are read-only until the admin acts.
    final needsUpload = !exempt &&
        (!uploaded || status == 'rejected' || status == 'expired');

    return GestureDetector(
      key: Key('vehicle-doc-${doc['key']}'),
      onTap: needsUpload ? () => _startUpload(doc) : null,
      behavior: HitTestBehavior.opaque,
      child: Opacity(
        opacity: exempt ? 0.45 : 1,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 16.h),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                      style: AppTypography.label(
                        isDark ? Colors.white.withValues(alpha: 0.9) : Colors.black,
                      ),
                    ),
                    if (exempt && uploaded)
                      Text(
                        'Not needed for you',
                        style: AppTypography.caption(
                          isDark ? Colors.white60 : Colors.black54,
                        ),
                      ),
                  ],
                ),
              ),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 4.h),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12.r),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(statusIcon, color: statusColor, size: 14.sp),
                    SizedBox(width: 4.w),
                    Text(statusText, style: AppTypography.label(statusColor)),
                  ],
                ),
              ),
              SizedBox(width: 8.w),
              Icon(
                Icons.chevron_right,
                color: const Color(0xFF4A54E5),
                size: 20.sp,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDivider(bool isDark) {
    return Divider(
      color: isDark
          ? Colors.white.withValues(alpha: 0.1)
          : Colors.black.withValues(alpha: 0.08),
      height: 1,
      indent: 20.w,
      endIndent: 20.w,
    );
  }
}
