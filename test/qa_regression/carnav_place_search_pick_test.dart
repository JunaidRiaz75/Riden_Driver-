// QA repro: a debounced search still pending when the driver picks a result
// fires after the pick and re-opens the results list over the map.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/screens/demand_map/demand_place_search.dart';
import 'package:riden_driver_app/services/place_search_service.dart';

class _FakePlaces extends PlaceSearchService {
  int searches = 0;
  @override
  Future<List<PlaceResult>> search(String query,
      {double? nearLat, double? nearLng}) async {
    searches++;
    return [PlaceResult(name: 'Result for $query', address: 'Addr', lat: 49.0, lng: -123.0)];
  }

  @override
  Future<PlaceResult?> resolve(PlaceResult place) async => place;
}

void main() {
  testWidgets('no results list re-opens after a pick', (tester) async {
    final svc = _FakePlaces();
    final picked = <PlaceResult>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DemandPlaceSearch(service: svc, onPicked: picked.add),
      ),
    ));
    await tester.enterText(find.byKey(const Key('demand-search-field')), 'main');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();
    expect(find.byKey(const Key('demand-search-result-0')), findsOneWidget);
    // Keep typing, then tap the visible result before the debounce fires.
    await tester.enterText(find.byKey(const Key('demand-search-field')), 'main s');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const Key('demand-search-result-0')));
    await tester.pump();
    expect(picked, hasLength(1));
    expect(find.byKey(const Key('demand-search-result-0')), findsNothing);
    // The stale debounce fires.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.byKey(const Key('demand-search-result-0')), findsNothing,
        reason: 'the list re-opened after the pick (searches=${svc.searches})');
  });
}
