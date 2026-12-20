import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';

/// The car photo is required for every car approval (2026-11-29): the API
/// refuses to approve a car without an approved photo, so the add-car
/// screens ask for it before the car is saved.
const carPhotoRequiredMessage =
    'Add a photo of the front of your car — it is needed before your car can be approved.';

/// Camera or gallery, resized like every other car photo. Null if cancelled.
Future<String?> pickCarPhoto(BuildContext context) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    backgroundColor: context.sheetBackground,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
    ),
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Take a photo'),
            onTap: () => Navigator.pop(sheet, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Choose from gallery'),
            onTap: () => Navigator.pop(sheet, ImageSource.gallery),
          ),
        ],
      ),
    ),
  );
  if (source == null) return null;
  final picked = await ImagePicker().pickImage(
    source: source,
    maxWidth: 1600,
    imageQuality: 85,
  );
  return picked?.path;
}

/// The "photo of the front of your car" row. [photoPath] null = none yet.
class CarPhotoPicker extends StatelessWidget {
  const CarPhotoPicker({
    super.key,
    required this.photoPath,
    required this.onPicked,
  });

  final String? photoPath;
  final ValueChanged<String> onPicked;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasPhoto = photoPath != null;
    return InkWell(
      onTap: () async {
        final path = await pickCarPhoto(context);
        if (path != null) onPicked(path);
      },
      borderRadius: BorderRadius.circular(14.r),
      child: Container(
        padding: EdgeInsets.all(14.r),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14.r),
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.15)
                : Colors.black.withValues(alpha: 0.12),
          ),
          color: isDark ? Colors.white.withValues(alpha: 0.04) : Colors.white,
        ),
        child: Row(
          children: [
            Icon(
              hasPhoto ? Icons.check_circle : Icons.photo_camera_outlined,
              color: hasPhoto ? const Color(0xFF27AE60) : RidenColors.primaryBlue,
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hasPhoto
                        ? 'Front photo added'
                        : 'Add a photo of the front of your car *',
                    style: AppTypography.bodyLarge(
                      isDark ? Colors.white : Colors.black,
                    ),
                  ),
                  SizedBox(height: 2.h),
                  Text(
                    hasPhoto
                        ? 'Tap to retake. Reviewed by the Riden team before riders see it.'
                        : 'Required — your car is approved only with a clear photo.',
                    style: AppTypography.bodySmall(
                      isDark ? Colors.white54 : Colors.black54,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
