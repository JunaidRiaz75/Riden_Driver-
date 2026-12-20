// Sign-up asks for the city (2026-12-01): one "City" picker lists every
// city from GET /markets, labelled with its province/state from
// GET /jurisdictions ("Winnipeg, MB"). register / complete-driver-enrollment
// send the city as `market_id` and its province as `jurisdiction_id`, so the
// province still sets the driver's documents and licensed boundary. A city
// with no province yet is sent by name, as before.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/auth/signup_area.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/device_harness.dart';

const _jurisdictions = [
  {'id': 'j-bc', 'code': 'CA-BC', 'name': 'British Columbia', 'short_name': 'BC'},
  {'id': 'j-mb', 'code': 'CA-MB', 'name': 'Manitoba', 'short_name': 'MB'},
  {'id': 'j-nsw', 'code': 'AU-NSW', 'name': 'New South Wales', 'short_name': ''},
];

const _markets = [
  {'id': 'm-wpg', 'city': 'Winnipeg', 'jurisdiction_id': 'j-mb'},
  {'id': 'm-van', 'city': 'Vancouver', 'jurisdiction_id': 'j-bc'},
  {'id': 'm-kel', 'city': 'Kelowna', 'jurisdiction_id': 'j-bc'},
  {'id': 'm-syd', 'city': 'Sydney', 'jurisdiction_id': 'j-nsw'},
  // Linked to a province that isn't open for sign-up: its own state shows.
  {'id': 'm-phx', 'city': 'Phoenix', 'state': 'AZ', 'jurisdiction_id': 'j-az'},
  {'id': 'm-x', 'city': 'Nowhere'}, // no province yet
];

const _me = {
  'id': '64f000000000000000000001',
  'first_name': 'Amrit',
  'last_name': 'Singh',
  'email': 'amrit@example.com',
  'phone': '+12505550100',
  'city': 'Kelowna',
  'market_id': 'm-kel',
};

void main() {
  installFakeSecureStorage();
  Get.testMode = true;
  late Wire wire;

  setUp(() {
    ScreenUtil.configure(
      data: const MediaQueryData(size: Size(390, 844)),
      designSize: const Size(390, 844),
      splitScreenMode: false,
      minTextAdapt: false,
    );
    resetDeviceState();
    Get.reset();
    wire = Wire();
  });

  http.Response? server(http.Request req) => switch (req.url.path) {
        '/jurisdictions' => json(_jurisdictions),
        '/markets' => json(_markets),
        '/auth/register' => json({'success': true, 'message': 'ok'}),
        '/auth/login' =>
          json({'access_token': 'a', 'refresh_token': 'r', 'token_type': 'bearer'}),
        '/users/me' => json(_me),
        '/driver-rides/rating' => json({'average_rating': 0}),
        '/uploads/profile-photo' => json({'url': '/uploads/profile-photos/abc.jpg'}),
        '/auth/complete-driver-enrollment' => json({'success': true}),
        _ => null,
      };

  Future<T> run<T>(Future<T> Function() body,
          [http.Response? Function(http.Request)? override]) =>
      withServer(
          wire,
          (req) =>
              override?.call(req) ?? server(req) ?? json({'detail': 'nope'}, 404),
          body);

  group('the city list', () {
    test('every city with its province, sorted by city', () async {
      final areas = await run(loadSignupAreas);
      expect(areas.items.map((a) => a.label), [
        'Kelowna, BC',
        'Nowhere',
        'Phoenix, AZ',
        'Sydney, New South Wales',
        'Vancouver, BC',
        'Winnipeg, MB',
      ]);
      final kel = areas.find('Kelowna, BC')!;
      expect(kel.id, 'm-kel');
      expect(kel.city, 'Kelowna');
      expect(kel.jurisdictionId, 'j-bc');
      expect(areas.find('Phoenix, AZ')!.jurisdictionId, 'j-az');
      expect(areas.find('Nowhere')!.jurisdictionId, isNull);
      expect(wire.to('GET /markets'), hasLength(1));
      expect(wire.to('GET /jurisdictions'), hasLength(1));
    });

    test('without province names each city still carries its province',
        () async {
      final areas = await run(loadSignupAreas,
          (req) => req.url.path == '/jurisdictions' ? json({'detail': 'x'}, 404) : null);
      expect(areas.find('Kelowna')!.jurisdictionId, 'j-bc');
      expect(areas.find('Phoenix, AZ'), isNotNull);
    });

    test('markets in the detected province appear first', () async {
      final areas = await run(loadSignupAreas);
      final prioritized = areas.prioritizedByProvince('British Columbia');
      expect(prioritized.items.take(2).map((area) => area.label), [
        'Kelowna, BC',
        'Vancouver, BC',
      ]);
      expect(prioritized.items.skip(2).map((area) => area.label), [
        'Nowhere',
        'Phoenix, AZ',
        'Sydney, New South Wales',
        'Winnipeg, MB',
      ]);
      final byShortName = areas.prioritizedByProvince('BC');
      expect(byShortName.items.take(2).map((area) => area.label),
          ['Kelowna, BC', 'Vancouver, BC']);
    });

    test('a failed city list is empty, never an error', () async {
      final areas = await run(loadSignupAreas,
          (req) => req.url.path == '/markets' ? http.Response('oops', 500) : null);
      expect(areas.items, isEmpty);
    });

    test('two cities with the same label stay apart', () {
      final areas = signupAreasFromJson([
        {'id': 'a', 'city': 'Springfield', 'state': 'IL'},
        {'id': 'b', 'city': 'Springfield', 'state': 'IL'},
      ], const []);
      expect(areas.items.map((a) => a.label).toSet(), hasLength(2));
      expect(areas.items.map((a) => a.id).toSet(), {'a', 'b'});
    });

    test('provinceName carries the full name, not just the short label', () {
      final areas = signupAreasFromJson(_markets, _jurisdictions);
      expect(areas.find('Kelowna, BC')!.provinceName, 'British Columbia');
      expect(areas.find('Winnipeg, MB')!.provinceName, 'Manitoba');
      // Phoenix's jurisdiction ('j-az') isn't in _jurisdictions at all, so it
      // falls back to the market's own `state`, same as the label does.
      expect(areas.find('Phoenix, AZ')!.provinceName, 'AZ');
      expect(areas.find('Nowhere')!.provinceName, isNull);
    });
  });

  group('nearby markets (the `near` sort)', () {
    const marketsWithCoords = [
      {
        'id': 'm-wpg', 'city': 'Winnipeg', 'jurisdiction_id': 'j-mb',
        'center_lat': 49.8951, 'center_lng': -97.1384,
      },
      {
        'id': 'm-van', 'city': 'Vancouver', 'jurisdiction_id': 'j-bc',
        'center_lat': 49.2827, 'center_lng': -123.1207,
      },
      {'id': 'm-x', 'city': 'Nowhere'}, // no coordinates at all
    ];

    test('sorts nearest first when near is given', () {
      final areas = signupAreasFromJson(
        marketsWithCoords,
        _jurisdictions,
        near: (lat: 49.9, lng: -97.1), // right next to Winnipeg
      );
      expect(
        areas.items.map((a) => a.city),
        ['Winnipeg', 'Vancouver', 'Nowhere'],
      );
    });

    test('a market with no coordinates always sorts last', () {
      final areas = signupAreasFromJson(
        marketsWithCoords,
        _jurisdictions,
        near: (lat: 49.28, lng: -123.12), // right next to Vancouver
      );
      expect(areas.items.first.city, 'Vancouver');
      expect(areas.items.last.city, 'Nowhere');
    });

    test('without near, the order stays alphabetical (unchanged default)', () {
      final areas = signupAreasFromJson(marketsWithCoords, _jurisdictions);
      expect(
        areas.items.map((a) => a.city),
        ['Nowhere', 'Vancouver', 'Winnipeg'],
      );
    });
  });

  testWidgets('the picker asks for the city, not the province', (tester) async {
    String? picked;
    final areas = signupAreasFromJson(_markets, _jurisdictions);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: SignupAreaField(
              areas: areas, loading: false, value: null, onChanged: (v) => picked = v),
        ),
      ),
    ));
    expect(find.text('City'), findsOneWidget);
    expect(find.text('Select the city you will drive in'), findsOneWidget);
    expect(find.text('Where are you licensed to drive?'), findsNothing);

    // Tapping the field opens the searchable "Select your city" picker.
    await tester.tap(find.byKey(const Key('signupAreaField')));
    await tester.pumpAndSettle();
    expect(find.text('Select your city'), findsOneWidget);
    expect(find.text('British Columbia'), findsNothing);
    await tester.tap(find.text('Kelowna, BC').last);
    await tester.pumpAndSettle();
    expect(picked, 'Kelowna, BC');
    expect(areas.find(picked)!.id, 'm-kel');
  });

  testWidgets('the city picker scrolls and filters locations', (tester) async {
    String? picked;
    final areas = SignupAreas(
      items: [
        for (var i = 0; i < 12; i++)
          SignupArea(id: 'city-$i', label: 'City $i'),
        const SignupArea(id: 'm-van', label: 'Vancouver'),
      ],
    );
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: SignupAreaField(
              areas: areas, loading: false, value: null, onChanged: (v) => picked = v),
        ),
      ),
    ));

    await tester.tap(find.byKey(const Key('signupAreaField')));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);

    final listScrollable = find.descendant(
      of: find.byType(ListView),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(find.text('Vancouver'), 100, scrollable: listScrollable);
    expect(find.text('Vancouver'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('signupAreaSearch')), 'vanc');
    await tester.pumpAndSettle();
    expect(find.text('Vancouver'), findsOneWidget);
    expect(find.text('City 0'), findsNothing);

    await tester.tap(find.text('Vancouver'));
    await tester.pumpAndSettle();
    expect(picked, 'Vancouver');
  });

  testWidgets('the picker can be searched by typed text', (tester) async {
    String? picked;
    final areas = signupAreasFromJson(_markets, _jurisdictions);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: SignupAreaField(
              areas: areas, loading: false, value: null, onChanged: (v) => picked = v),
        ),
      ),
    ));
    await tester.tap(find.byKey(const Key('signupAreaField')));
    await tester.pumpAndSettle();
    // Kelowna sorts near the top of the (short) alphabetical list, so it's
    // on screen without scrolling; Winnipeg is last and may not be built yet
    // by the list's own virtualization — the search below is what actually
    // proves it's reachable.
    expect(find.text('Kelowna, BC'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('signupAreaSearch')), 'winn');
    await tester.pumpAndSettle();
    expect(find.text('Winnipeg, MB'), findsOneWidget);
    expect(find.text('Kelowna, BC'), findsNothing);

    await tester.tap(find.text('Winnipeg, MB'));
    await tester.pumpAndSettle();
    expect(picked, 'Winnipeg, MB');
  });

  test('register sends the city and its province', () async {
    final auth = Get.put(AuthController());
    final ok = await run(() => auth.register(
          firstName: 'Amrit',
          lastName: 'Singh',
          email: 'amrit@example.com',
          password: 'pw123456',
          passwordConfirmation: 'pw123456',
          phone: '+12505550100',
          gender: 'Male',
          city: 'Kelowna',
          jurisdictionId: 'j-bc',
          marketId: 'm-kel',
        ));
    expect(ok, isTrue);
    final body = wire.bodyOf(wire.to('POST /auth/register').single);
    expect(body['first_name'], 'Amrit');
    expect(body['last_name'], 'Singh');
    expect(body['email'], 'amrit@example.com');
    expect(body['password'], 'pw123456');
    expect(body['phone'], '+12505550100');
    expect(body['gender'], 'Male');
    expect(body['role'], 'driver');
    expect(body['market_id'], 'm-kel');
    expect(body['jurisdiction_id'], 'j-bc');
    expect(body.containsKey('city'), isFalse);
    expect(auth.driverMarketId.value, 'm-kel');
  });

  test('a city with no province yet is sent by name', () async {
    final auth = Get.put(AuthController());
    final ok = await run(() => auth.register(
          firstName: 'Amrit',
          lastName: 'Singh',
          email: 'amrit@example.com',
          password: 'pw123456',
          passwordConfirmation: 'pw123456',
          phone: '+12505550100',
          gender: 'Male',
          city: 'Nowhere',
          marketId: 'm-x',
        ));
    expect(ok, isTrue);
    final body = wire.bodyOf(wire.to('POST /auth/register').single);
    expect(body['city'], 'Nowhere');
    expect(body['market_id'], 'm-x');
    expect(body.containsKey('jurisdiction_id'), isFalse);
  });

  test('complete-driver-enrollment sends the city and its province', () async {
    SharedPreferences.setMockInitialValues({
      'is_logged_in': true,
      'auth_token': 'access-1',
      'needs_driver_onboarding': true,
    });
    final auth = Get.put(AuthController());
    await auth.ready;
    final dir = await Directory.systemTemp.createTemp('riden_city_signup');
    addTearDown(() => dir.delete(recursive: true));
    final photo = File('${dir.path}/me.jpg');
    await photo.writeAsBytes([0xff, 0xd8, 0xff, 0xd9]);
    final ok = await run(() => auth.completeDriverEnrollment(
        city: 'Kelowna', jurisdictionId: 'j-bc', marketId: 'm-kel', photo: photo));
    expect(ok, isTrue);
    expect(jsonDecode(wire.to('POST /auth/complete-driver-enrollment').single.body), {
      'city': 'Kelowna',
      'jurisdiction_id': 'j-bc',
      'market_id': 'm-kel',
      'profile_picture': '/uploads/profile-photos/abc.jpg',
    });
    expect(auth.needsDriverOnboarding.value, isFalse);
    expect(auth.driverMarketId.value, 'm-kel');
    expect(auth.userCity.value, 'Kelowna');
  });
}
