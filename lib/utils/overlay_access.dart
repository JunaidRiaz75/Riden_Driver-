import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

/// The app's root [OverlayState], or null before the navigator exists.
///
/// Read straight from the navigator. The tempting route —
/// `Overlay.maybeOf(Get.overlayContext!, rootOverlay: true)` — silently returns
/// null on current Flutter: `Overlay.maybeOf` now looks for a marker that only
/// exists *inside* an overlay entry, while `Get.overlayContext` is the
/// overlay's own theater, outside every entry. (The result is an overlay that
/// never appears and no error.)
OverlayState? rootOverlayState() {
  try {
    final navigator = Get.key.currentState;
    if (navigator != null) return navigator.overlay;
    final ctx = Get.overlayContext ?? Get.context;
    return ctx == null ? null : Overlay.maybeOf(ctx, rootOverlay: true);
  } catch (_) {
    return null;
  }
}
