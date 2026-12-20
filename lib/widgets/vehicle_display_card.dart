import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_svg/flutter_svg.dart';
import '../models/vehicle_profile.dart';

/// Card showing what riders see of a driver's car: the real photo (admin-
/// approved) or the catalogue render of the exact model/colour when we have
/// one, otherwise the front-view silhouette tinted with the vehicle colour.
/// Works with Firestore live data, REST payloads and plain fleet records.
class VehicleDisplayCard extends StatelessWidget {
  final VehicleProfile vehicle;
  final double         svgHeight;
  final bool           showDetails;

  /// A photo the driver just picked but hasn't uploaded yet (driver app
  /// preview only).
  final String?        localPhotoPath;

  const VehicleDisplayCard({
    super.key,
    required this.vehicle,
    this.svgHeight   = 110.0,
    this.showDetails = true,
    this.localPhotoPath,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color:        Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color:  Colors.black.withValues(alpha: 0.07),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          VehicleImage(
            vehicle:        vehicle,
            height:         svgHeight,
            localPhotoPath: localPhotoPath,
          ),
          if (showDetails) ...[
            const SizedBox(height: 14),
            _VehicleDetails(vehicle: vehicle),
          ],
        ],
      ),
    );
  }
}

/// Photo → catalogue image → tinted silhouette, in that order, with every
/// network failure falling through to the silhouette so a rider is never
/// left with a broken-image box.
class VehicleImage extends StatelessWidget {
  final VehicleProfile vehicle;
  final double         height;
  final double?        width;
  final String?        localPhotoPath;
  final BorderRadius   borderRadius;

  const VehicleImage({
    super.key,
    required this.vehicle,
    this.height = 110.0,
    this.width,
    this.localPhotoPath,
    this.borderRadius = const BorderRadius.all(Radius.circular(12)),
  });

  @override
  Widget build(BuildContext context) {
    final silhouette = VehicleSilhouette(
      assetPath: vehicle.svgAssetPath,
      colorHex:  vehicle.colorHex,
      height:    height,
    );

    Widget framed(Widget child, {bool cover = true}) => SizedBox(
          height: height,
          width:  width ?? double.infinity,
          child: ClipRRect(borderRadius: borderRadius, child: child),
        );

    final local = localPhotoPath;
    if (local != null && local.isNotEmpty) {
      return framed(Image.file(
        File(local),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => silhouette,
      ));
    }

    final url = vehicle.bestImageUrl;
    // Route through framed() like every other branch here — it's what
    // bounds the silhouette to `width` instead of VehicleSilhouette's own
    // double.infinity default, which crashes ("BoxConstraints forces an
    // infinite width") wherever this sits inside a Row instead of a Column.
    if (url == null) return framed(silhouette);

    final isPhoto = url == vehicle.photoUrl;
    return framed(Image.network(
      url,
      // A real photo fills the frame; a catalogue render is a cut-out on a
      // transparent background, so it must not be cropped.
      fit: isPhoto ? BoxFit.cover : BoxFit.contain,
      loadingBuilder: (_, child, progress) =>
          progress == null ? child : silhouette,
      errorBuilder: (_, _, _) => silhouette,
    ));
  }
}

/// The colour-tinted front-view silhouette. The SVG templates paint every
/// body panel with fill="#FFFFFF" and the outline with stroke="#111111";
/// we substitute the vehicle colour (and a light outline for dark cars) into
/// the template text, so glass, tyres, grille and lamps keep their own
/// colours instead of being flattened by a whole-picture colour filter.
class VehicleSilhouette extends StatelessWidget {
  final String assetPath;
  final String colorHex;
  final double height;

  const VehicleSilhouette({
    super.key,
    required this.assetPath,
    required this.colorHex,
    this.height = 110.0,
  });

  static final Map<String, Future<String>> _templates = {};

  static Future<String> _template(String path) =>
      _templates.putIfAbsent(path, () => rootBundle.loadString(path));

  static String tint(String svg, String hex) {
    final h = hex.startsWith('#') ? hex.toUpperCase() : '#${hex.toUpperCase()}';
    final safe = RegExp(r'^#[0-9A-F]{6}$').hasMatch(h) ? h : '#707070';
    final r = int.parse(safe.substring(1, 3), radix: 16);
    final g = int.parse(safe.substring(3, 5), radix: 16);
    final b = int.parse(safe.substring(5, 7), radix: 16);
    final lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255;
    final outline = lum < 0.28 ? '#8E97A6' : '#111111';
    return svg.replaceAll('#FFFFFF', safe).replaceAll('#111111', outline);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width:  double.infinity,
      child: FutureBuilder<String>(
        future: _template(assetPath),
        builder: (context, snap) {
          if (!snap.hasData) {
            return Center(
              child: Icon(Icons.directions_car_filled,
                  size: height * 0.5, color: Colors.black26),
            );
          }
          return AnimatedSwitcher(
            duration: const Duration(milliseconds: 350),
            child: SvgPicture.string(
              tint(snap.data!, colorHex),
              key:    ValueKey('$assetPath|$colorHex'),
              height: height,
              fit:    BoxFit.contain,
            ),
          );
        },
      ),
    );
  }
}

class _VehicleDetails extends StatelessWidget {
  final VehicleProfile vehicle;
  const _VehicleDetails({required this.vehicle});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Text(
          vehicle.displayName,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight:    FontWeight.w700,
            letterSpacing: 0.2,
          ),
          textAlign: TextAlign.center,
          maxLines:  1,
          overflow:  TextOverflow.ellipsis,
        ),
        const SizedBox(height: 8),
        _LicensePlateChip(plate: vehicle.licensePlate),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _ColorDot(color: vehicle.vehicleColor),
            const SizedBox(width: 6),
            Text(
              vehicle.colorLabel,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _LicensePlateChip extends StatelessWidget {
  final String plate;
  const _LicensePlateChip({required this.plate});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      decoration: BoxDecoration(
        color:        const Color(0xFFF5F5F5),
        borderRadius: BorderRadius.circular(6),
        border:       Border.all(color: const Color(0xFFAAAAAA), width: 1.2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x18000000), blurRadius: 3, offset: Offset(0, 1),
          ),
        ],
      ),
      child: Text(
        plate,
        style: const TextStyle(
          fontFamily:    'monospace',
          fontWeight:    FontWeight.w800,
          fontSize:      15,
          letterSpacing: 3,
          color:         Color(0xFF1C1C1E),
        ),
      ),
    );
  }
}

class _ColorDot extends StatelessWidget {
  final Color color;
  const _ColorDot({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width:  13,
      height: 13,
      decoration: BoxDecoration(
        color:  color,
        shape:  BoxShape.circle,
        border: Border.all(color: Colors.black12, width: 1),
        boxShadow: [
          BoxShadow(
            color:     color.withValues(alpha: 0.4),
            blurRadius: 4,
            offset:    const Offset(0, 1),
          ),
        ],
      ),
    );
  }
}
