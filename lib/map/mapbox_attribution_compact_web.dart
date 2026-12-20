import 'package:web/web.dart' as web;

/// Shows GL JS's compact attribution button, like Mapbox's mobile control.
/// The button still opens the full attribution text when tapped.
void forceCompactAttributions({double marginBottom = 16}) {
  final maps = web.document.querySelectorAll('.mapboxgl-map');
  for (var index = 0; index < maps.length; index++) {
    final map = maps.item(index);
    if (map == null) continue;
    final mapElement = map as web.HTMLElement;

    final logo = mapElement.querySelector('.mapboxgl-ctrl-logo');
    final logoControl = logo?.parentElement;
    final corner = logoControl?.parentElement;
    final attribution = mapElement.querySelector('.mapboxgl-ctrl-attrib');
    if (attribution == null) continue;

    attribution.classList.add('mapboxgl-compact');
    if (logoControl == null || corner == null) continue;
    final htmlLogoControl = logoControl as web.HTMLElement;
    final htmlCorner = corner as web.HTMLElement;
    final htmlAttribution = attribution as web.HTMLElement;

    htmlCorner.style
      ..display = 'flex'
      ..flexDirection = 'row'
      ..alignItems = 'center'
      ..gap = '8px'
      ..left = '4px'
      ..bottom = '${marginBottom}px';
    for (final control in [htmlLogoControl, htmlAttribution]) {
      control.style
        ..setProperty('margin', '0', 'important')
        ..setProperty('float', 'none', 'important');
    }
  }
}
