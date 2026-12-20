import 'dart:math' as math;
import 'dart:ui' show FlutterView;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

/// Phones and tablets (iPad, Android tablets) from one layout.
///
/// Every screen is designed on a 390 × 844 phone and sized with ScreenUtil
/// (`.w` / `.h` / `.sp` / `.r`), which scales by the screen size. On a tablet
/// that would blow everything up two to three times, so on a tablet the scale
/// is capped at [maxTabletScale]: text and controls get a little bigger than
/// on a phone, maps and lists use the extra room, and wide pieces (sheets,
/// forms) are held to an orientation-aware width by [TabletContentWidth].
class TabletLayout {
  TabletLayout._();

  /// The size every screen was designed on.
  static const Size designSize = Size(390, 844);

  /// A screen whose shorter side is at least this many logical pixels is a
  /// tablet (Material's breakpoint; every iPad, and Android tablets).
  static const double tabletShortestSide = 600;

  /// The most a tablet scales the phone design up. A tablet's logical pixel is
  /// already physically larger than a phone's, so a little goes a long way.
  static const double maxTabletScale = 1.15;

  /// Widest a sheet, form or card column gets on a tablet.
  static const double contentMaxWidth = 560;

  /// Wider content column for landscape tablets.
  static const double landscapeContentMaxWidth = 960;

  static bool isTabletSize(Size size) =>
      size.shortestSide >= tabletShortestSide;

  static double contentMaxWidthFor(Size size) =>
      size.width > size.height
          ? landscapeContentMaxWidth
          : contentMaxWidth;

  /// Max width of a bottom sheet laid over the map: unlimited on a phone, the
  /// app's orientation-aware content column on a tablet.
  static double sheetMaxWidth(BuildContext context) =>
      isTabletSize(MediaQuery.sizeOf(context))
          ? contentMaxWidthFor(MediaQuery.sizeOf(context))
          : double.infinity;

  static Size _logicalSize(FlutterView view) =>
      view.physicalSize / view.devicePixelRatio;

  /// Whether the device's screen is a tablet, from the first view. Usable
  /// before runApp (e.g. to choose the allowed orientations).
  static bool get deviceIsTablet {
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (views.isEmpty) return false;
    return isTabletSize(_logicalSize(views.first));
  }

  /// Phones stay portrait (the booking flow is a vertical map + sheet).
  /// Tablets may rotate: iPad multitasking needs every orientation anyway.
  static Future<void> applyOrientations() {
    return SystemChrome.setPreferredOrientations(
      deviceIsTablet
          ? DeviceOrientation.values
          : const [DeviceOrientation.portraitUp],
    );
  }

  /// The ScreenUtil design size for a screen of [screen] logical pixels:
  /// the phone design on a phone; on a tablet, one sized so the scale is
  /// [maxTabletScale] at most (and never below 1).
  static Size designSizeFor(Size screen) {
    if (!isTabletSize(screen) || screen.isEmpty) return designSize;
    final scale = math.max(
      1.0,
      math.min(maxTabletScale, screen.width / designSize.width),
    );
    return Size(screen.width / scale, screen.height / scale);
  }
}

/// ScreenUtilInit whose design size follows the screen: phone design on a
/// phone, a capped scale on a tablet. Re-measures on rotation, a resized
/// iPad window (Split View / Stage Manager) and folding.
class AdaptiveScreenUtilInit extends StatefulWidget {
  const AdaptiveScreenUtilInit({
    super.key,
    required this.builder,
    this.child,
    this.splitScreenMode = false,
  });

  final Widget Function(BuildContext context, Widget? child) builder;

  /// Passed to [builder] unchanged (ScreenUtilInit's `child`).
  final Widget? child;

  /// ScreenUtilInit's `splitScreenMode`.
  final bool splitScreenMode;

  @override
  State<AdaptiveScreenUtilInit> createState() => _AdaptiveScreenUtilInitState();
}

class _AdaptiveScreenUtilInitState extends State<AdaptiveScreenUtilInit>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQueryData.fromView(View.of(context)).size;
    final design = TabletLayout.designSizeFor(screen);
    return ScreenUtilInit(
      // A new key when the design size changes, so ScreenUtil re-initialises.
      key: ValueKey(design),
      designSize: design,
      minTextAdapt: true,
      splitScreenMode: widget.splitScreenMode,
      builder: widget.builder,
      child: widget.child,
    );
  }
}

/// Holds [child] to [maxWidth] (centred) on a tablet; does nothing on a
/// phone. For sheets, forms and card columns that would otherwise stretch
/// across a whole tablet.
class TabletContentWidth extends StatelessWidget {
  const TabletContentWidth({
    super.key,
    required this.child,
    this.maxWidth,
    this.alignment = Alignment.topCenter,
  });

  final Widget child;
  final double? maxWidth;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    if (!TabletLayout.isTabletSize(size)) return child;
    return Align(
      alignment: alignment,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: maxWidth ?? TabletLayout.contentMaxWidthFor(size),
        ),
        child: child,
      ),
    );
  }
}

/// Constrains bottom-sheet content on tablets and removes the app-wide
/// centered-column insets that would otherwise be applied a second time by
/// SafeArea inside the sheet. Phone safe areas are left unchanged.
class TabletSheetWidth extends StatelessWidget {
  const TabletSheetWidth({
    super.key,
    required this.child,
    this.maxWidth,
  });

  final Widget child;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    if (!TabletLayout.isTabletSize(MediaQuery.sizeOf(context))) return child;
    return MediaQuery.removePadding(
      context: context,
      removeLeft: true,
      removeRight: true,
      child: TabletContentWidth(
        maxWidth: maxWidth,
        alignment: Alignment.bottomCenter,
        child: child,
      ),
    );
  }
}

/// On a tablet, widens the left/right safe-area insets so everything laid out
/// inside a [SafeArea] (forms, cards, panels over the map, the bottom bar)
/// sits in a centred, orientation-aware column, while full-bleed pieces drawn
/// outside it (the map, background images, scaffold colour) still fill the
/// whole screen. Nothing changes on a phone.
///
/// Wrap the app's navigator with it (GetMaterialApp `builder`), so every
/// route, sheet and dialog gets it without per-screen changes.
class TabletSafeAreaColumn extends StatelessWidget {
  const TabletSafeAreaColumn({
    super.key,
    required this.child,
    this.maxWidth,
  });

  final Widget child;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    if (!TabletLayout.isTabletSize(mq.size)) return child;
    final columnMaxWidth =
        maxWidth ?? TabletLayout.contentMaxWidthFor(mq.size);
    final side = math.max(0.0, (mq.size.width - columnMaxWidth) / 2);
    EdgeInsets widen(EdgeInsets e) => e.copyWith(
          left: math.max(e.left, side),
          right: math.max(e.right, side),
        );
    return MediaQuery(
      data: mq.copyWith(
        padding: widen(mq.padding),
        viewPadding: widen(mq.viewPadding),
      ),
      child: child,
    );
  }
}
