import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/external_nav.dart';

void main() {
  test('links carry the destination, drive mode and navigate', () {
    final g = ExternalNav.urlFor(NavApp.googleMaps, 49.2827, -123.1207);
    expect(g.host, 'www.google.com');
    expect(g.queryParameters['destination'], '49.282700,-123.120700');
    expect(g.queryParameters['travelmode'], 'driving');
    expect(g.queryParameters['dir_action'], 'navigate');

    final a = ExternalNav.urlFor(NavApp.appleMaps, 49.2827, -123.1207);
    expect(a.host, 'maps.apple.com');
    expect(a.queryParameters['daddr'], '49.282700,-123.120700');
    expect(a.queryParameters['dirflg'], 'd');

    final w = ExternalNav.urlFor(NavApp.waze, 49.2827, -123.1207);
    expect(w.host, 'waze.com');
    expect(w.queryParameters['ll'], '49.282700,-123.120700');
    expect(w.queryParameters['navigate'], 'yes');
  });

  test('negative and small coordinates keep their sign and precision', () {
    final w = ExternalNav.urlFor(NavApp.waze, -33.8688, 151.2093);
    expect(w.queryParameters['ll'], '-33.868800,151.209300');
  });

  test('Apple Maps is offered on iOS only', () {
    expect(ExternalNav.available(ios: true),
        [NavApp.googleMaps, NavApp.appleMaps, NavApp.waze]);
    expect(ExternalNav.available(ios: false), [NavApp.googleMaps, NavApp.waze]);
  });
}
