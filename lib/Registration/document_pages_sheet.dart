import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Menu/Document/close_sheet.dart';
import 'package:riden_driver_app/Registration/document_check_confirmation.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/models/document_expiry_ask.dart';
import 'package:riden_driver_app/models/document_pages.dart';
import 'package:riden_driver_app/services/document_check_service.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/document_pages_picker.dart';
import 'package:riden_driver_app/widgets/document_expiry_field.dart';
import 'package:riden_driver_app/widgets/document_source_sheet.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/widgets/riden_submit_button.dart';

/// Everything one Submit sends: every page (page 1 first), one label per
/// page when the requirement names its sides, page 1's `qc_token`, and
/// the document's `expiry_date` (`YYYY-MM-DD`) when the row asks for one.
@immutable
class DocumentPagesSubmission {
  const DocumentPagesSubmission({
    required this.pages,
    this.labels,
    this.qcToken,
    this.expiryDate,
  });

  final List<Uint8List> pages;
  final List<String>? labels;
  final String? qcToken;
  final String? expiryDate;
}

/// Picks one page for [title]; tests pass their own.
typedef DocumentPagePicker = Future<DocumentPage?> Function(String title);

/// Opens the pages sheet for one checklist [row]: the driver adds every page
/// (Front and Back first when the requirement names them), then Submits
/// once. [upload] sends the set; the sheet closes only when it worked (an
/// error keeps the pages so the driver can try again), then [onUploaded].
void showDocumentPagesSheet({
  required String title,
  required String documentType,
  required Map<String, dynamic>? row,
  required Future<bool> Function(DocumentPagesSubmission submission) upload,
  required VoidCallback onUploaded,
  bool allowGallery = true,
  String? vehicleId,
}) {
  final auth = Get.find<AuthController>();
  final onFile = row != null && row['uploaded'] == true
      ? DocumentPageInfo.listFrom(row)
      : const <DocumentPageInfo>[];
  Get.bottomSheet(
    Builder(
      builder: (sheetContext) => Obx(
        () => DocumentPagesSheet(
          title: title,
          documentType: documentType,
          vehicleId: vehicleId,
          rules: DocumentPageRules.fromRow(row),
          onFile: onFile,
          asksExpiry: DocumentExpiryAsk.asks(row),
          recordCheck: DocumentExpiryAsk.isRecordCheck(row),
          initialExpiry: DocumentExpiryAsk.prefill(row, DateTime.now()),
          allowGallery: allowGallery,
          isLoading: auth.isLoading.value,
          onSubmit: (submission) async {
            final ok = await upload(submission);
            if (!ok) return;
            // Not Get.back(): that closes a snackbar instead of the sheet.
            if (sheetContext.mounted) closeSheetRoute(sheetContext);
            onUploaded();
          },
        ),
      ),
    ),
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    // The sheet closes from its own handle (inert while the photo check
    // runs); an outside tap or swipe must not cut the check short.
    isDismissible: false,
    enableDrag: false,
  );
}

class DocumentPagesSheet extends StatefulWidget {
  const DocumentPagesSheet({
    super.key,
    required this.title,
    required this.documentType,
    this.vehicleId,
    required this.rules,
    required this.onSubmit,
    this.onFile = const [],
    this.allowGallery = true,
    this.runCheck = true,
    this.isLoading = false,
    this.loadThumbnails = true,
    this.picker,
    this.controller,
    this.asksExpiry = false,
    this.recordCheck = false,
    this.initialExpiry,
    this.now,
  });

  final String title;

  /// The checklist key the pages are for.
  final String documentType;

  /// The car, for a vehicle document (sent with the check).
  final String? vehicleId;
  final DocumentPageRules rules;
  final void Function(DocumentPagesSubmission submission) onSubmit;

  /// The pages already uploaded, shown read-only.
  final List<DocumentPageInfo> onFile;
  final bool allowGallery;

  /// False skips the instant photo check of page 1.
  final bool runCheck;
  final bool isLoading;
  final bool loadThumbnails;
  final DocumentPagePicker? picker;
  final DocumentCheckController? controller;

  /// A required expiry date (licence, registration, inspection, abstract,
  /// record check); never for a photo.
  final bool asksExpiry;

  /// The date is the record check's / abstract's valid-until date.
  final bool recordCheck;

  /// The date entered for the current upload (a re-upload starts from it).
  final DateTime? initialExpiry;

  /// Tests pass a fixed clock.
  final DateTime? now;

  @override
  State<DocumentPagesSheet> createState() => _DocumentPagesSheetState();
}

class _DocumentPagesSheetState extends State<DocumentPagesSheet> {
  late final DocumentPagesDraft _draft = DocumentPagesDraft(widget.rules);
  late final DocumentCheckController _check =
      widget.controller ??
      DocumentCheckController(
        documentType: widget.documentType,
        vehicleId: widget.vehicleId,
      );

  /// The page 1 the check's answer is for.
  DocumentPage? _checked;

  late DateTime? _expiry = widget.initialExpiry;

  DateTime get _now => widget.now ?? DateTime.now();

  /// Submit waits for a valid expiry date when the row asks for one.
  bool get _expiryMissing =>
      widget.asksExpiry && DocumentExpiryAsk.problem(_expiry, _now) != null;

  @override
  void dispose() {
    if (widget.controller == null) _check.dispose();
    super.dispose();
  }

  Future<DocumentPage?> _pick(String what) {
    final picker = widget.picker;
    if (picker != null) return picker(what);
    return pickDocumentPage(
      context,
      title: what,
      acceptsPdf: widget.rules.acceptsPdf,
      allowGallery: widget.allowGallery,
    );
  }

  /// Page 1 changed: check the new one (images only), or drop the answer.
  void _syncCheck() {
    final first = _draft.first;
    if (identical(first, _checked)) return;
    _checked = first;
    if (first != null && first.isImage && widget.runCheck) {
      _check.run(first.bytes);
    } else {
      _check.reset();
    }
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    _syncCheck();
  }

  Future<void> _pickSide(int i) async {
    final page = await _pick('${widget.title}: ${widget.rules.sides[i]}');
    if (page == null) return;
    _draft.setSide(i, page);
    _changed();
  }

  Future<void> _addPage() async {
    if (!_draft.canAddPage) return;
    final page = await _pick('${widget.title}: page ${_draft.count + 1}');
    if (page == null) return;
    _draft.addExtra(page);
    _changed();
  }

  void _submit() {
    final blocker = _draft.blocker ??
        (widget.asksExpiry ? DocumentExpiryAsk.problem(_expiry, _now) : null);
    if (blocker != null) {
      RidenSnackbar.warning(title: 'Almost there', message: blocker);
      return;
    }
    final first = _draft.first;
    final expiry = _expiry;
    widget.onSubmit(
      DocumentPagesSubmission(
        pages: [for (final p in _draft.pages) p.bytes],
        labels: _draft.labels,
        qcToken: identical(first, _checked) ? _check.qcToken : null,
        expiryDate: widget.asksExpiry && expiry != null
            ? DocumentExpiryAsk.format(expiry)
            : null,
      ),
    );
  }

  String get _intro {
    final r = widget.rules;
    if (r.hasSides) {
      final extra = r.maxPages > r.sides.length ? ', then any other pages' : '';
      return 'Add the ${r.sides.join(' and ')}$extra. Submit sends them all together.';
    }
    return r.maxPages > 1
        ? 'Add every page of the document (up to ${r.maxPages}). Submit sends them all together.'
        : 'Add a clear photo of the document.';
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? Colors.white : Colors.black;
    final muted = dark ? Colors.white.withValues(alpha: 0.6) : Colors.black54;
    final first = _draft.first;
    // Rebuilds the whole sheet (handle, PopScope, Submit) on every check
    // update, so none of them can let the sheet close mid-check.
    return ListenableBuilder(
      listenable: _check,
      builder: (context, _) => PopScope(
        canPop: !_check.checking && !widget.isLoading,
        child: _buildSheet(context, dark: dark, fg: fg, muted: muted, first: first),
      ),
    );
  }

  Widget _buildSheet(
    BuildContext context, {
    required bool dark,
    required Color fg,
    required Color muted,
    required DocumentPage? first,
  }) {
    final media = MediaQuery.of(context);
    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight:
              (media.size.height - media.viewInsets.bottom) * 0.9,
        ),
        child: Container(
          key: const Key('doc-pages-sheet-surface'),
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
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RidenDragHandle(
                  key: const Key('doc-pages-drag-handle'),
                  onDismiss: () {
                    if (!_check.checking && !widget.isLoading) {
                      closeSheetRoute(context);
                    }
                  },
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.symmetric(
                      horizontal: 24.w,
                      vertical: 20.h,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Center(
                          child: Text(
                            widget.title,
                            textAlign: TextAlign.center,
                            style: AppTypography.h3(fg),
                          ),
                        ),
                        SizedBox(height: 8.h),
                        Text(
                          _intro,
                          key: const Key('doc-pages-intro'),
                          style: AppTypography.bodySmall(
                            muted,
                          ).copyWith(height: 1.35),
                        ),
                        if (widget.onFile.isNotEmpty) ...[
                          SizedBox(height: 16.h),
                          DocumentPagesOnFile(
                            pages: widget.onFile,
                            loadThumbnails: widget.loadThumbnails,
                          ),
                        ],
                        SizedBox(height: 18.h),
                        DocumentPagesPicker(
                          draft: _draft,
                          enabled: !widget.isLoading,
                          onPickSide: _pickSide,
                          onClearSide: (i) {
                            _draft.clearSide(i);
                            _changed();
                          },
                          onAddPage: _addPage,
                          onRemovePage: (i) {
                            _draft.removeExtra(i);
                            _changed();
                          },
                        ),
                        Text(
                          '${_draft.count} of ${widget.rules.maxPages} pages',
                          key: const Key('doc-pages-count'),
                          style: AppTypography.label(muted),
                        ),
                        if (first != null && first.isImage)
                          ListenableBuilder(
                            listenable: _check,
                            builder: (_, _) => Padding(
                              padding: EdgeInsets.only(top: 14.h),
                              child: DocumentCheckPanel(
                                phase: _check.phase,
                                result: _check.result,
                              ),
                            ),
                          ),
                        if (widget.asksExpiry) ...[
                          SizedBox(height: 18.h),
                          DocumentExpiryField(
                            value: _expiry,
                            recordCheck: widget.recordCheck,
                            enabled: !widget.isLoading,
                            now: widget.now,
                            onChanged: (d) => setState(() => _expiry = d),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    24.w,
                    8.h,
                    24.w,
                    16.h + media.viewPadding.bottom,
                  ),
                  child: Center(
                    child: ListenableBuilder(
                      listenable: _check,
                      builder: (_, _) => RidenSubmitButton(
                        key: const Key('doc-pages-submit'),
                        text: _check.advisesRetake
                            ? 'Upload anyway'
                            : 'Submit',
                        isLoading: widget.isLoading,
                        // Held (greyed, no spinner of its own) while the
                        // check panel shows its loader — tapping it
                        // mid-check would upload before the advice (and
                        // qcToken) is ready.
                        isDisabled: _expiryMissing || _check.checking,
                        onTap: _submit,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
