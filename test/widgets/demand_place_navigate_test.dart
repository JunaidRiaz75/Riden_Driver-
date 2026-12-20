import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:riden_driver_app/controllers/place_nav_controller.dart';
import 'package:riden_driver_app/screens/demand_map/demand_place_search.dart';
import 'package:riden_driver_app/screens/demand_map/navigate_here_sheet.dart';
import 'package:riden_driver_app/services/place_search_service.dart';
import 'package:riden_driver_app/widgets/place_nav_panel.dart';

class _NoopMap implements PlaceNavMap {
  @override
  void begin() {}
  @override
  void show(List<LatLng> route, LatLng destination) {}
  @override
  void carRoute(List<LatLng> route) {}
  @override
  void clear({required bool restoreCamera, required bool keepMarker}) {}
}

/// Mapbox Search Box suggest + retrieve, answered locally (no network).
MockClient _places(List<Uri> calls) => MockClient((req) async {
  calls.add(req.url);
  if (req.url.path == '/search/searchbox/v1/suggest') {
    expect(req.url.queryParameters['q'], 'Forks');
    expect(req.url.queryParameters['session_token'], isNotEmpty);
    expect(req.url.queryParameters['country'], 'ca,pk');
    return http.Response(
      jsonEncode({
        'suggestions': [
          {
            'mapbox_id': 'forks-1',
            'name': 'The Forks',
            'full_address': 'The Forks, Winnipeg, MB, Canada',
          },
        ],
      }),
      200,
    );
  }
  if (req.url.path == '/search/searchbox/v1/retrieve/forks-1') {
    return http.Response(
      jsonEncode({
        'type': 'FeatureCollection',
        'features': [
          {
            'type': 'Feature',
            'geometry': {
              'type': 'Point',
              'coordinates': [-97.1311, 49.8875],
            },
            'properties': {
              'name': 'The Forks',
              'full_address': '1 Forks Market Rd, Winnipeg, MB',
            },
          },
        ],
      }),
      200,
    );
  }
  return http.Response('not found', 404);
});

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  late PlaceNavController nav;
  late bool activeRide;
  late List<Uri> calls;

  setUp(() {
    calls = [];
    activeRide = false;
    nav = PlaceNavController(
      positionOf: () => const LatLng(49.8951, -97.1384),
      hasActiveRide: () => activeRide,
      hasPendingOffer: () => false,
      fetchRoute: (from, to) async =>
          PlaceRoute(points: [from, to], distanceM: 1500, durationS: 240),
      map: _NoopMap(),
      autoTick: false,
      bindToApp: false,
    );
    Get.put<PlaceNavController>(nav);
  });

  tearDown(Get.reset);

  /// The demand map's search + "Navigate here" glue, minus the GoogleMap.
  Widget harness() => MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => Column(
          children: [
            DemandPlaceSearch(
              service: PlaceSearchService(
                client: _places(calls),
                mapboxToken: 'test-token',
              ),
              debounce: const Duration(milliseconds: 10),
              onPicked: (r) {
                final t = PlaceNavTarget(
                  name: r.name,
                  subtitle: r.address,
                  lat: r.lat!,
                  lng: r.lng!,
                );
                showNavigateHereSheet(
                  context,
                  target: t,
                  details: '1.2 km away',
                  onNavigate: () => nav.start(t),
                );
              },
            ),
            const Spacer(),
            const PlaceNavPanel(fallback: Text('forecast')),
          ],
        ),
      ),
    ),
  );

  testWidgets('search → result → Navigate here starts in-app navigation', (
    tester,
  ) async {
    await tester.pumpWidget(harness());
    expect(find.text('forecast'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('demand-search-field')),
      'Forks',
    );
    await tester.pump(const Duration(milliseconds: 20)); // debounce
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('demand-search-result-0')), findsOneWidget);
    expect(find.text('The Forks, Winnipeg, MB, Canada'), findsOneWidget);

    await tester.tap(find.byKey(const Key('demand-search-result-0')));
    await tester.pumpAndSettle();

    // The sheet: name, address, details, both actions.
    expect(find.byKey(const Key('navigate-here')), findsOneWidget);
    expect(find.byKey(const Key('navigate-external')), findsOneWidget);
    expect(find.text('1 Forks Market Rd, Winnipeg, MB'), findsOneWidget);
    expect(find.text('1.2 km away'), findsOneWidget);

    await tester.tap(find.byKey(const Key('navigate-here')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('navigate-here')),
      findsNothing,
      reason: 'sheet closed',
    );
    expect(nav.isActive, isTrue);
    expect(nav.target.value?.lat, 49.8875);
    expect(nav.target.value?.lng, -97.1311);
    await nav.pendingRoute;
    await tester.pump();
    expect(find.byKey(const Key('place-nav-panel')), findsOneWidget);
    expect(find.text('forecast'), findsNothing);
    expect(find.textContaining('min'), findsOneWidget);

    // End navigation: the panel gives its spot back.
    await tester.tap(find.byKey(const Key('place-nav-end')));
    await tester.pump();
    expect(nav.isActive, isFalse);
    expect(find.text('forecast'), findsOneWidget);

    // Suggest, then one retrieve for the picked result only, in the same
    // Search Box session.
    expect(calls.map((u) => u.pathSegments[3]).toList(), [
      'suggest',
      'retrieve',
    ]);
    expect(
      calls[1].queryParameters['session_token'],
      calls[0].queryParameters['session_token'],
    );
  });

  testWidgets('Navigate here during a ride says why and keeps the sheet open', (
    tester,
  ) async {
    activeRide = true;
    await tester.pumpWidget(harness());
    await tester.enterText(
      find.byKey(const Key('demand-search-field')),
      'Forks',
    );
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('demand-search-result-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('navigate-here')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('navigate-here-error')), findsOneWidget);
    expect(find.byKey(const Key('navigate-here')), findsOneWidget);
    expect(nav.isActive, isFalse);
  });

  testWidgets('Mapbox gives nothing: falls back to OpenStreetMap results', (
    tester,
  ) async {
    final client = MockClient((req) async {
      if (req.url.host == 'nominatim.openstreetmap.org') {
        return http.Response(
          jsonEncode([
            {
              'display_name': 'Polo Park, Winnipeg',
              'lat': '49.881',
              'lon': '-97.199',
            },
          ]),
          200,
        );
      }
      return http.Response(jsonEncode({'message': 'Not Authorized'}), 401);
    });
    final results = await PlaceSearchService(
      client: client,
      mapboxToken: 'test-token',
    ).search('Polo Park');
    expect(results.single.name, 'Polo Park');
    expect(results.single.hasPoint, isTrue);
  });
}
