// GST/HST number with the payout bank details: format check, what is sent,
// optional unless the server requires it, the Payments screen's missing-number
// note + sheet, and no GST UI at all against an older server.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:riden_driver_app/Registration/bank_details_sheet.dart';
import 'package:riden_driver_app/Registration/gst_number_sheet.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/bank_details_controller.dart';
import 'package:riden_driver_app/utils/gst_number.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/device_harness.dart' show installFakeSecureStorage;

const _bankOnFile = {
  'has_bank_details': true,
  'account_holder_name': 'Sam Driver',
  'bank_name': 'RBC',
  'institution_number': '003',
  'transit_number': '12345',
  'account_masked': '•••• 3499',
};

/// The GET answer: [gst] adds the newer server's GST keys.
Map<String, Object?> _view({
  bool bank = true,
  bool gst = true,
  String? number,
  bool required = false,
}) => {
  if (bank) ..._bankOnFile else 'has_bank_details': false,
  if (gst) ...{
    'gst_number': number,
    'has_gst_number': number != null,
    'gst_required': required,
  },
};

late Map<String, Object?> getBody;
final List<http.Request> puts = [];
http.Response Function(http.Request r)? putReply;

http.Response _json(Object? body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

MockClient _client() => MockClient((r) async {
  if (r.method == 'GET') return _json(getBody);
  puts.add(r);
  final reply = putReply;
  if (reply != null) return reply(r);
  return _json(getBody);
});

void _setUp() {
  installFakeSecureStorage();
  SharedPreferences.setMockInitialValues({
    'auth_token': 'a.b.c',
    'user_id': 'driver-1',
  });
  Get.testMode = true;
  puts.clear();
  putReply = null;
  RidenSnackbar.debugSink = (_, _, _) {};
}

Future<void> _tearDown() async {
  RidenSnackbar.debugSink = null;
  await Get.deleteAll(force: true);
  Get.reset();
}

Map<String, dynamic> _body(http.Request r) =>
    json.decode(r.body) as Map<String, dynamic>;

Future<void> _withSheet(
  WidgetTester tester,
  Future<void> Function() body,
) async {
  await http.runWithClient(() async {
    Get.put(AuthController());
    ScreenUtil.configure(
      data: const MediaQueryData(size: Size(390, 844)),
      designSize: const Size(390, 844),
      splitScreenMode: false,
      minTextAdapt: false,
    );
    tester.view.physicalSize = const Size(390 * 3, 1400 * 3);
    tester.view.devicePixelRatio = 3;
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(body: BankDetailsSheet(onComplete: () {})),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    try {
      await body();
    } finally {
      // Toasts animate on Get's overlay: close them before the tree goes.
      Get.closeAllSnackbars();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpWidget(const SizedBox());
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  }, _client);
}

Future<void> _fillBank(WidgetTester tester) async {
  Finder field(String label) => find.widgetWithText(TextFormField, label).first;
  await tester.enterText(field('Account holder name'), 'Sam Driver');
  await tester.enterText(field('Institution'), '003');
  await tester.enterText(field('Transit'), '12345');
  await tester.enterText(field('Account number'), '1234567');
}

Future<void> _tapSave(WidgetTester tester, String text) async {
  final b = find.text(text);
  await tester.ensureVisible(b);
  await tester.tap(b);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  group('format', () {
    test('accepts spaces, dashes and lowercase; normalises', () {
      for (final raw in [
        '123456789RT0001',
        '123456789 RT 0001',
        '123456789 rt 0001',
        '123456789-RT-0001',
        ' 123 456 789 rt-0001 ',
      ]) {
        expect(isValidGstNumber(raw), isTrue, reason: raw);
        expect(normalizeGstNumber(raw), '123456789RT0001', reason: raw);
        expect(formatGstNumber(raw), '123456789 RT 0001', reason: raw);
      }
    });

    test('rejects anything else with the server message', () {
      for (final raw in [
        '12345678RT0001', // 8 digits
        '1234567890RT0001', // 10 digits
        '123456789RC0001', // wrong program
        '123456789RT001',
        '123456789RT00011',
        '123456789',
        'ABCDEFGHIRT0001',
        '123456789 RT 0001 x',
      ]) {
        expect(isValidGstNumber(raw), isFalse, reason: raw);
        expect(validateGstInput(raw, required: false), gstFormatMessage);
      }
      expect(
        gstFormatMessage,
        'Enter your GST/HST number as 9 digits, then RT and 4 digits, '
        'e.g. 123456789 RT 0001.',
      );
    });

    test('empty is allowed unless required', () {
      expect(validateGstInput('', required: false), isNull);
      expect(validateGstInput('   ', required: false), isNull);
      expect(validateGstInput(null, required: false), isNull);
      expect(validateGstInput('', required: true), gstRequiredMessage);
      expect(validateGstInput('123456789 RT 0001', required: true), isNull);
    });
  });

  group('controller', () {
    setUp(_setUp);
    tearDown(_tearDown);

    Future<T> run<T>(Future<T> Function(BankDetailsController c) body) =>
        http.runWithClient(() async {
          Get.put(AuthController());
          return body(Get.put(BankDetailsController()));
        }, _client);

    test('older server: no GST support and no gst_number sent', () async {
      getBody = _view(gst: false);
      await run((c) async {
        await c.fetch();
        expect(c.gstSupported.value, isFalse);
        await c.save(
          holder: 'Sam Driver',
          bank: '',
          institution: '003',
          transit: '12345',
          account: '1234567',
          gst: '123456789 RT 0001',
        );
        expect(_body(puts.single).containsKey('gst_number'), isFalse);
      });
    });

    test('reads the GST keys and sends the number normalised', () async {
      getBody = _view(number: '123456789 RT 0001');
      await run((c) async {
        await c.fetch();
        expect(c.gstSupported.value, isTrue);
        expect(c.hasGstNumber.value, isTrue);
        expect(c.gstNumber.value, '123456789 RT 0001');
        final err = await c.save(
          holder: 'Sam Driver',
          bank: '',
          institution: '003',
          transit: '12345',
          account: '1234567',
          gst: '987654321 rt-0002',
        );
        expect(err, isNull);
        expect(_body(puts.single)['gst_number'], '987654321RT0002');
      });
    });

    test('GST_NUMBER_REQUIRED turns the requirement on', () async {
      getBody = _view(bank: false);
      putReply = (_) => _json({
        'detail': {
          'code': 'GST_NUMBER_REQUIRED',
          'message': 'Add your GST/HST number to save your payout details.',
        },
      }, 422);
      await run((c) async {
        await c.fetch();
        expect(c.gstRequired.value, isFalse);
        final err = await c.save(
          holder: 'Sam Driver',
          bank: '',
          institution: '003',
          transit: '12345',
          account: '1234567',
          gst: '',
        );
        expect(err, 'Add your GST/HST number to save your payout details.');
        expect(c.gstRequired.value, isTrue);
      });
    });

    test('saveGst PUTs only the number to /drivers/bank-details/gst', () async {
      getBody = _view();
      await run((c) async {
        await c.fetch();
        getBody = _view(number: '123456789 RT 0001');
        expect(await c.saveGst('123456789-rt-0001'), isNull);
        final r = puts.single;
        expect(r.url.path, endsWith('/drivers/bank-details/gst'));
        expect(_body(r), {'gst_number': '123456789RT0001'});
        expect(c.gstNumber.value, '123456789 RT 0001');
        expect(c.hasGstNumber.value, isTrue);

        // A bad number never leaves the phone.
        expect(await c.saveGst('12345'), gstFormatMessage);
        expect(puts, hasLength(1));
      });
    });

    test('a server 422 list message is passed through', () async {
      getBody = _view();
      putReply = (_) => _json({
        'detail': [
          {'msg': 'Value error, $gstFormatMessage'},
        ],
      }, 422);
      await run((c) async {
        await c.fetch();
        expect(await c.saveGst('123456789RT0001'), gstFormatMessage);
      });
    });
  });

  group('screens', () {
    setUp(_setUp);
    tearDown(_tearDown);

    testWidgets('older server: no GST field, note or row', (tester) async {
      getBody = _view(bank: false, gst: false);
      await _withSheet(tester, () async {
        expect(find.text('Account holder name'), findsOneWidget);
        expect(find.byKey(const Key('gst_field')), findsNothing);
        expect(find.byKey(const Key('gst_register_link')), findsNothing);
      });
      await Get.deleteAll(force: true);

      getBody = _view(gst: false);
      await _withSheet(tester, () async {
        expect(find.text('Direct deposit is set up'), findsOneWidget);
        expect(find.byKey(const Key('gst_missing_note')), findsNothing);
        expect(find.byKey(const Key('gst_saved_row')), findsNothing);
        expect(find.textContaining('GST'), findsNothing);
      });
    });

    testWidgets('form: field + helper + link, empty allowed, sent normalised', (
      tester,
    ) async {
      Uri? opened;
      final realLauncher = gstLinkLauncher;
      addTearDown(() => gstLinkLauncher = realLauncher);
      gstLinkLauncher = (u) async {
        opened = u;
        return true;
      };
      getBody = _view(bank: false);
      await _withSheet(tester, () async {
        expect(find.byKey(const Key('gst_field')), findsOneWidget);
        expect(find.text('GST/HST number'), findsOneWidget);
        expect(find.text(gstHelpText), findsOneWidget);

        final link = find.byKey(const Key('gst_register_link'));
        await tester.ensureVisible(link);
        await tester.tap(link);
        await tester.pump();
        expect(opened, gstRegisterUrl);

        // Empty is fine when not required: saved without a number.
        await _fillBank(tester);
        await _tapSave(tester, 'Save bank details');
        expect(puts, hasLength(1));
        expect(_body(puts.single)['gst_number'], '');
      });
    });

    testWidgets('form: bad number blocks the save; good one goes normalised', (
      tester,
    ) async {
      getBody = _view(bank: false);
      await _withSheet(tester, () async {
        await _fillBank(tester);
        await tester.enterText(find.byKey(const Key('gst_field')), '12345');
        await _tapSave(tester, 'Save bank details');
        expect(puts, isEmpty);
        expect(find.text(gstFormatMessage), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('gst_field')),
          '123456789 rt-0001',
        );
        await _tapSave(tester, 'Save bank details');
        expect(puts, hasLength(1));
        expect(_body(puts.single)['gst_number'], '123456789RT0001');
      });
    });

    testWidgets('form: empty blocked when the server requires it', (
      tester,
    ) async {
      getBody = _view(bank: false, required: true);
      await _withSheet(tester, () async {
        await _fillBank(tester);
        await _tapSave(tester, 'Save bank details');
        expect(puts, isEmpty);
        expect(find.text(gstRequiredMessage), findsOneWidget);
      });
    });

    testWidgets('Payments: saved number shown in display form', (tester) async {
      getBody = _view(number: '123456789RT0001');
      await _withSheet(tester, () async {
        expect(find.byKey(const Key('gst_saved_row')), findsOneWidget);
        expect(find.text('123456789 RT 0001'), findsOneWidget);
        expect(find.byKey(const Key('gst_missing_note')), findsNothing);
      });
    });

    testWidgets(
      'Payments: missing note opens the sheet that saves the number',
      (tester) async {
        getBody = _view();
        await _withSheet(tester, () async {
          expect(find.byKey(const Key('gst_missing_note')), findsOneWidget);
          expect(find.text('Add your GST/HST number'), findsOneWidget);
          expect(find.byKey(const Key('gst_saved_row')), findsNothing);

          await tester.tap(find.byKey(const Key('gst_add_button')));
          await tester.pumpAndSettle();
          expect(find.byType(GstNumberSheet), findsOneWidget);

          // Empty and bad numbers stay on the phone.
          await _tapSave(tester, 'Save GST/HST number');
          expect(find.text(gstRequiredMessage), findsOneWidget);
          await tester.enterText(
            find.byKey(const Key('gst_sheet_field')),
            '1234 RT',
          );
          await _tapSave(tester, 'Save GST/HST number');
          expect(find.text(gstFormatMessage), findsOneWidget);
          expect(puts, isEmpty);

          getBody = _view(number: '123456789 RT 0001');
          await tester.enterText(
            find.byKey(const Key('gst_sheet_field')),
            '123456789 rt 0001',
          );
          await _tapSave(tester, 'Save GST/HST number');
          await tester.pumpAndSettle();
          expect(puts.single.url.path, endsWith('/drivers/bank-details/gst'));
          expect(_body(puts.single), {'gst_number': '123456789RT0001'});
          expect(find.byType(GstNumberSheet), findsNothing);
          expect(find.byKey(const Key('gst_missing_note')), findsNothing);
          expect(find.byKey(const Key('gst_saved_row')), findsOneWidget);
        });
      },
    );
  });
}
