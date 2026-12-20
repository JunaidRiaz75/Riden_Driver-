import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:riden_driver_app/models/document_pages.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';

/// Where a document page comes from.
enum DocumentPageSource { camera, gallery, files }

/// Camera, Photo library or Files for one page, then the page itself (null
/// when the driver backs out or the file can't be used — said in a
/// snackbar: over 10 MB, a PDF where a photo is needed, another type).
Future<DocumentPage?> pickDocumentPage(
  BuildContext context, {
  required String title,
  required bool acceptsPdf,
  bool allowGallery = true,
}) async {
  final source = await showModalBottomSheet<DocumentPageSource>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => DocumentSourceSheet(
      title: title,
      allowGallery: allowGallery,
      acceptsPdf: acceptsPdf,
    ),
  );
  if (source == null) return null;
  try {
    final page = switch (source) {
      DocumentPageSource.camera => await _fromImagePicker(ImageSource.camera),
      DocumentPageSource.gallery => await _fromImagePicker(ImageSource.gallery),
      DocumentPageSource.files => await _fromFiles(acceptsPdf),
    };
    if (page == null) return null;
    final problem = documentPageProblem(page.bytes, acceptsPdf: acceptsPdf);
    if (problem != null) {
      RidenSnackbar.error(title: "Can't use this file", message: problem);
      return null;
    }
    return page;
  } catch (_) {
    RidenSnackbar.error(
      title: 'Error',
      message: "Couldn't open that file. Please try again.",
    );
    return null;
  }
}

Future<DocumentPage?> _fromImagePicker(ImageSource source) async {
  final image = await ImagePicker().pickImage(
    source: source,
    maxWidth: 2000,
    maxHeight: 2000,
    imageQuality: 80,
  );
  if (image == null) return null;
  return DocumentPage(bytes: await image.readAsBytes(), name: image.name);
}

Future<DocumentPage?> _fromFiles(bool acceptsPdf) async {
  final result = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: DocumentPageRules(acceptsPdf: acceptsPdf).fileExtensions,
  );
  final file = result?.files.singleOrNull;
  if (file == null) return null;
  // Refuse a big file before reading it into memory.
  if (file.size > maxDocumentPageBytes) {
    RidenSnackbar.error(
      title: "Can't use this file",
      message:
          'That file is over 10 MB. Please choose a smaller file or take a photo instead.',
    );
    return null;
  }
  final bytes =
      file.bytes ??
      (file.path != null ? await File(file.path!).readAsBytes() : null);
  if (bytes == null) return null;
  return DocumentPage(bytes: bytes, name: file.name);
}

/// The three page sources, in the upload sheets' look.
class DocumentSourceSheet extends StatelessWidget {
  const DocumentSourceSheet({
    super.key,
    required this.title,
    this.allowGallery = true,
    this.acceptsPdf = true,
  });

  final String title;
  final bool allowGallery;
  final bool acceptsPdf;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final muted = dark ? Colors.white.withValues(alpha: 0.6) : Colors.black54;
    void pick(DocumentPageSource s) => Navigator.of(context).pop(s);
    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.9,
        ),
        child: Container(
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
                padding: EdgeInsets.fromLTRB(24.w, 12.h, 24.w, 24.h),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RidenDragHandle(
                      key: const Key('doc-source-drag-handle'),
                      onDismiss: () => Navigator.of(context).pop(),
                    ),
                    SizedBox(height: 20.h),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: AppTypography.h3(
                        dark ? Colors.white : Colors.black,
                      ),
                    ),
                    SizedBox(height: 24.h),
                    Row(
                      children: [
                        Expanded(
                          child: _option(
                            context,
                            key: const Key('doc-source-camera'),
                            icon: Icons.camera_alt,
                            label: 'Camera',
                            onTap: () => pick(DocumentPageSource.camera),
                          ),
                        ),
                        if (allowGallery) ...[
                          SizedBox(width: 12.w),
                          Expanded(
                            child: _option(
                              context,
                              key: const Key('doc-source-gallery'),
                              icon: Icons.image,
                              label: 'Photos',
                              onTap: () => pick(DocumentPageSource.gallery),
                            ),
                          ),
                        ],
                        SizedBox(width: 12.w),
                        Expanded(
                          child: _option(
                            context,
                            key: const Key('doc-source-files'),
                            icon: Icons.folder_open,
                            label: 'Files',
                            onTap: () => pick(DocumentPageSource.files),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 14.h),
                    Text(
                      acceptsPdf
                          ? 'JPG, PNG or PDF, up to 10 MB each.'
                          : 'JPG or PNG photos, up to 10 MB each.',
                      textAlign: TextAlign.center,
                      style: AppTypography.bodySmall(muted),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _option(
    BuildContext context, {
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      key: key,
      onTap: onTap,
      child: Container(
        height: 96,
        decoration: BoxDecoration(
          color: dark
              ? Colors.white.withValues(alpha: 0.05)
              : Colors.white.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(20.r),
          border: Border.all(
            color: dark
                ? Colors.white.withValues(alpha: 0.1)
                : Colors.white.withValues(alpha: 0.4),
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: const Color(0xFF4A54E5), size: 30.sp),
            SizedBox(height: 8.h),
            Text(
              label,
              style: AppTypography.label(dark ? Colors.white : Colors.black),
            ),
          ],
        ),
      ),
    );
  }
}
