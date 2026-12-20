// Part D, "Ask rider to move" sheet: the server's safer spot is
// pre-selected; a tap on the map picks another point but never more than
// 150 m from the current pickup; reason chips + optional note; Send posts
// the draft and closes on success; errors stay in the sheet; a 404 closes
// it as "not supported". No Mapbox under test: a fake map with buttons.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/models/pickup_move.dart';
import 'package:riden_driver_app/models/pickup_stop_check.dart';
import 'package:riden_driver_app/services/pickup_move_api.dart';
import 'package:riden_driver_app/widgets/pickup_move_map.dart';
import 'package:riden_driver_app/widgets/pickup_move_sheet.dart';

import 'support/arsb_test_app.dart';

const _pickupLat = 49.8951;
const _pickupLng = -97.1384;

/// ~0.0009° of latitude ≈ 100 m; 0.0018° ≈ 200 m.
const _near = LatLng(_pickupLat + 0.0009, _pickupLng);
const _far = LatLng(_pickupLat + 0.0018, _pickupLng);

PickupMoveMapSpec? _lastSpec;

Widget _fakeMap(BuildContext context, PickupMoveMapSpec spec) {
  _lastSpec = spec;
  return Column(
    children: [
      TextButton(
        key: const ValueKey('fake-tap-near'),
        onPressed: () => spec.onTap(_near),
        child: const Text('near'),
      ),
      TextButton(
        key: const ValueKey('fake-tap-far'),
        onPressed: () => spec.onTap(_far),
        child: const Text('far'),
      ),
    ],
  );
}

PickupMoveSuggestResult _suggestion({bool withSafe = true}) =>
    PickupMoveSuggestResult(
      suggestion: PickupMoveSuggestion.fromJson({
        'hazards': ['bus_stop'],
        'safe_point': withSafe
            ? {
                'lat': _pickupLat + 0.00036,
                'lng': _pickupLng,
                'road': 'Main St',
                'distance_m': 40,
              }
            : null,
        'pickup': {'lat': _pickupLat, 'lng': _pickupLng},
      }),
    );

class _Harness {
  final drafts = <PickupMoveDraft>[];
  PickupMoveSendResult next = const PickupMoveSendResult(
    PickupMoveSendStatus.sent,
  );
  PickupMoveSendResult? popped;
  bool closed = false;
}

Future<_Harness> _open(
  WidgetTester tester, {
  PickupMoveSuggestResult? suggest,
  List<PickupHazard> hazards = const [],
}) async {
  useSurface(tester, size: const Size(390, 900));
  final h = _Harness();
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, _) => arsbTestApp(
        Builder(
          builder: (context) => Center(
            child: TextButton(
              key: const ValueKey('open'),
              onPressed: () async {
                h.popped = await PickupMoveSheet.show(
                  context,
                  pickupLat: _pickupLat,
                  pickupLng: _pickupLng,
                  hazards: hazards,
                  loadSuggestion: () async => suggest ?? _suggestion(),
                  onSend: (d) async {
                    h.drafts.add(d);
                    return h.next;
                  },
                  mapBuilder: _fakeMap,
                );
                h.closed = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const ValueKey('open')));
  await tester.pumpAndSettle();
  return h;
}

Future<void> _send(WidgetTester tester) async {
  final send = find.byKey(PickupMoveSheet.sendKey);
  await tester.ensureVisible(send);
  await tester.tap(send);
  await tester.pumpAndSettle();
}

void main() {
  arsbTestSetUp();

  testWidgets('pre-selects the safer spot and sends it', (tester) async {
    final h = await _open(tester);
    expect(find.byKey(PickupMoveSheet.sheetKey), findsOneWidget);
    expect(find.text('Ask rider to move'), findsOneWidget);
    expect(_lastSpec!.chosen, isNotNull);
    expect(
      tester.widget<Text>(find.byKey(PickupMoveSheet.pointKey)).data,
      'Meet at Main St · 40 m from the pickup',
    );
    // A bus stop at the pickup: that reason is pre-selected.
    final chip = tester.widget<ChoiceChip>(
      find.byKey(PickupMoveSheet.reasonKey(PickupMoveReason.busStop)),
    );
    expect(chip.selected, isTrue);
    for (final r in PickupMoveReason.values) {
      expect(find.text(r.label), findsOneWidget);
    }
    await tester.enterText(find.byKey(PickupMoveSheet.noteKey), ' Silver SUV ');
    await _send(tester);
    expect(h.drafts, hasLength(1));
    final body = h.drafts.single.toJson();
    expect(body['road'], 'Main St');
    expect(body['reason'], 'bus_stop');
    expect(body['note'], 'Silver SUV');
    expect(body['lat'], closeTo(_pickupLat + 0.00036, 1e-9));
    expect(h.closed, isTrue);
    expect(h.popped!.status, PickupMoveSendStatus.sent);
  });

  testWidgets('a tap within 150 m moves the point; beyond is refused', (
    tester,
  ) async {
    final h = await _open(tester, suggest: _suggestion(withSafe: false));
    // Nothing chosen yet: Send does nothing.
    expect(
      tester.widget<Text>(find.byKey(PickupMoveSheet.pointKey)).data,
      'Tap the map to choose where to meet',
    );
    await _send(tester);
    expect(h.drafts, isEmpty);

    await tester.tap(find.byKey(const ValueKey('fake-tap-far')));
    await tester.pump();
    expect(find.byKey(PickupMoveSheet.tooFarKey), findsOneWidget);
    expect(
      find.text('Too far: pick a spot within 150 m of the pickup'),
      findsOneWidget,
    );
    expect(_lastSpec!.chosen, isNull);
    await _send(tester);
    expect(h.drafts, isEmpty);

    await tester.tap(find.byKey(const ValueKey('fake-tap-near')));
    await tester.pump();
    expect(find.byKey(PickupMoveSheet.tooFarKey), findsNothing);
    expect(_lastSpec!.chosen, _near);
    expect(
      tester.widget<Text>(find.byKey(PickupMoveSheet.pointKey)).data,
      'Meet here · 100 m from the pickup',
    );
    await tester.tap(
      find.byKey(PickupMoveSheet.reasonKey(PickupMoveReason.blocked)),
    );
    await tester.pump();
    await _send(tester);
    final body = h.drafts.single.toJson();
    expect(body.containsKey('road'), isFalse, reason: 'unknown road');
    expect(body.containsKey('note'), isFalse, reason: 'empty note');
    expect(body['reason'], 'blocked');
  });

  testWidgets('a server refusal stays in the sheet', (tester) async {
    final h = await _open(tester);
    h.next = PickupMoveApi.parseSend(
      409,
      '{"detail":{"code":"PICKUP_MOVE_PENDING","message":"x"}}',
    );
    await _send(tester);
    expect(h.closed, isFalse);
    expect(find.byKey(PickupMoveSheet.errorKey), findsOneWidget);
    expect(
      find.text('You already asked. Wait for the rider to answer.'),
      findsOneWidget,
    );

    h.next = PickupMoveApi.parseSend(
      422,
      '{"detail":{"code":"PICKUP_MOVE_TOO_FAR","message":"x"}}',
    );
    await _send(tester);
    expect(find.byKey(PickupMoveSheet.tooFarKey), findsOneWidget);
    expect(h.closed, isFalse);
  });

  testWidgets('a 404 suggestion closes the sheet as not supported', (
    tester,
  ) async {
    final h = await _open(
      tester,
      suggest: const PickupMoveSuggestResult(notSupported: true),
    );
    expect(find.byKey(PickupMoveSheet.sheetKey), findsNothing);
    expect(h.closed, isTrue);
    expect(h.popped!.status, PickupMoveSendStatus.notSupported);
  });

  testWidgets('dark mode, no suggestion: renders without errors', (
    tester,
  ) async {
    useSurface(tester, size: const Size(390, 900));
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (_, _) => arsbTestApp(
          PickupMoveSheet(
            pickupLat: _pickupLat,
            pickupLng: _pickupLng,
            loadSuggestion: () async => const PickupMoveSuggestResult(),
            onSend: (_) async =>
                const PickupMoveSendResult(PickupMoveSendStatus.sent),
            mapBuilder: _fakeMap,
          ),
          dark: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // No hazards known: "Can't stop here" is the default reason.
    expect(
      tester
          .widget<ChoiceChip>(
            find.byKey(PickupMoveSheet.reasonKey(PickupMoveReason.cantStop)),
          )
          .selected,
      isTrue,
    );
  });
}
