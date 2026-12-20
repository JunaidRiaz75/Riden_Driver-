import 'package:flutter/widgets.dart';

/// Closes the bottom sheet (or other route) that [sheetContext] belongs to,
/// and nothing else.
///
/// Use this instead of `Get.back()` after an upload: with GetX 4.7,
/// `Get.back()` closes an open snackbar instead of popping the route, so
/// the upload's error snackbar vanished and the sheet stayed open. Popping
/// the route directly leaves the snackbar (an overlay entry, not a route)
/// on screen. If the driver already dismissed the sheet this is a no-op,
/// so it can never pop the page underneath.
void closeSheetRoute(BuildContext sheetContext) {
  if (!sheetContext.mounted) return;
  final route = ModalRoute.of(sheetContext);
  if (route == null || !route.isActive) return;
  final navigator = Navigator.of(sheetContext);
  if (route.isCurrent) {
    navigator.pop();
  } else {
    navigator.removeRoute(route);
  }
}
