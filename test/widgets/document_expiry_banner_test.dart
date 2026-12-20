import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/controllers/document_expiry_banner_controller.dart';
import 'package:riden_driver_app/models/driver_document_status.dart';
import 'package:riden_driver_app/services/arsb_store.dart';
import 'package:riden_driver_app/services/document_status_repository.dart';
import 'package:riden_driver_app/widgets/arsb/arsb.dart';
import 'package:riden_driver_app/widgets/document_expiry_banner.dart';

import '../support/arsb_test_app.dart';
import '../support/fake_periodic.dart';

final _now = DateTime(2026, 10, 4, 9);

DriverDocumentStatus _doc(String type, int daysAhead, {String label = '', String? vehicleId}) {
  final day = DateTime(_now.year, _now.month, _now.day + daysAhead, 23, 59, 59);
  return DriverDocumentStatus.tryParse(
    {'key': type, 'label': label, 'expiry_date': day.toIso8601String()},
    now: _now,
    vehicleId: vehicleId,
  )!;
}

class _Repo implements DocumentStatusRepository {
  _Repo(this.rows);
  final List<DriverDocumentStatus>? rows;
  @override
  Future<List<DriverDocumentStatus>?> fetch({required DateTime now}) async => rows;
}

void main() {
  arsbTestSetUp();
  tearDown(Get.reset);

  late MemoryArsbStore store;
  late List<DriverDocumentStatus> opened;

  Future<DocumentExpiryBannerController> pumpBanners(
    WidgetTester tester,
    List<DriverDocumentStatus> rows, {
    bool dark = false,
    double textScale = 1,
    Size size = const Size(390, 844),
    bool disableAnimations = false,
  }) async {
    store = MemoryArsbStore();
    ArsbStores.instance = store;
    opened = [];
    useSurface(tester, size: size);
    final c = Get.put(
      DocumentExpiryBannerController(
        repository: _Repo(rows),
        store: store,
        clock: () => _now,
        ownerId: () => 'd1',
        periodic: FakePeriodicFactory().call,
      ),
    );
    await tester.pumpWidget(
      arsbTestApp(
        Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: DocumentExpiryBanners(controller: c, onOpen: opened.add),
          ),
        ),
        dark: dark,
        textScale: textScale,
        size: size,
        disableAnimations: disableAnimations,
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    return c;
  }

  group('copy', () {
    testWidgets('amber: plural days', (tester) async {
      await pumpBanners(tester, [_doc('drivers_license', 12, label: "Driver's licence")]);
      expect(find.text("Driver's licence expires in 12 days - tap to update"), findsOneWidget);
    });

    testWidgets('singular day', (tester) async {
      await pumpBanners(tester, [_doc('insurance', 1, label: 'Insurance')]);
      expect(find.text('Insurance expires in 1 day - tap to update'), findsOneWidget);
    });

    testWidgets('on the last valid day', (tester) async {
      await pumpBanners(tester, [_doc('insurance', 0, label: 'Insurance')]);
      expect(find.text('Insurance expires today - tap to update'), findsOneWidget);
    });

    testWidgets('expired', (tester) async {
      await pumpBanners(tester, [_doc('insurance', -2, label: 'Insurance')]);
      expect(find.text('Insurance has expired - tap to update'), findsOneWidget);
    });

    testWidgets('a missing label falls back to the tidied key', (tester) async {
      await pumpBanners(tester, [_doc('drivers_license', 9)]);
      expect(find.text('Drivers license expires in 9 days - tap to update'), findsOneWidget);
    });
  });

  group('amber vs red', () {
    testWidgets('amber: warning icon and a 48x48 dismiss button', (tester) async {
      await pumpBanners(tester, [_doc('a', 20, label: 'A')]);
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
      expect(find.byIcon(Icons.error_rounded), findsNothing);
      expect(find.byIcon(Icons.close_rounded), findsOneWidget);
      final close = find.ancestor(of: find.byIcon(Icons.close_rounded), matching: find.byType(SizedBox)).first;
      expect(tester.getSize(close).width, 48);
      expect(tester.getSize(close).height, greaterThanOrEqualTo(48));
      expect(find.bySemanticsLabel('Dismiss reminder'), findsOneWidget);
    });

    testWidgets('red (7 days or fewer): error icon, no dismiss, announced as urgent', (tester) async {
      await pumpBanners(tester, [_doc('a', 7, label: 'A')]);
      expect(find.byIcon(Icons.error_rounded), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
      expect(find.byIcon(Icons.close_rounded), findsNothing);
      expect(find.bySemanticsLabel('Urgent: A expires in 7 days - tap to update'), findsOneWidget);
    });

    testWidgets('the accent is the warning / error colour', (tester) async {
      final c = await pumpBanners(tester, [_doc('a', 20, label: 'A'), _doc('b', 3, label: 'B')]);
      expect(c.banners, hasLength(2));
      final p = ArsbPalette.of(tester.element(find.byType(DocumentExpiryBanners)));
      final bars = tester.widgetList<Container>(find.byType(Container)).where((w) => w.color == p.warning || w.color == p.error);
      expect(bars.map((b) => b.color), containsAll([p.warning, p.error]));
    });
  });

  group('behaviour', () {
    testWidgets('tapping the body hands over that document', (tester) async {
      await pumpBanners(tester, [_doc('insurance', 20, label: 'Insurance', vehicleId: 'v9')]);
      await tester.tap(find.textContaining('Insurance expires'));
      expect(opened.single.type, 'insurance');
      expect(opened.single.vehicleId, 'v9');
    });

    testWidgets('dismissing an amber banner removes it and remembers the dismissal', (tester) async {
      final c = await pumpBanners(tester, [_doc('a', 20, label: 'A')]);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('expires in'), findsNothing);
      expect(c.banners, isEmpty);
      expect(store.keys.where((k) => k.startsWith('dismissed_doc_a_')), hasLength(1));
      expect(opened, isEmpty); // the close button is not a tap on the body
    });

    testWidgets('no documents due: nothing in the tree', (tester) async {
      await pumpBanners(tester, [_doc('far', 90, label: 'Far')]);
      expect(find.byType(AccentBanner), findsNothing);
      expect(tester.getSize(find.byType(DocumentExpiryBanners)).height, 0);
    });

    testWidgets('two banners max, stacked with a 4 dp gap, most urgent first', (tester) async {
      await pumpBanners(tester, [_doc('a', 25, label: 'Aaa'), _doc('b', 2, label: 'Bbb'), _doc('c', 10, label: 'Ccc')]);
      expect(find.byType(DocumentExpiryBanner), findsNWidgets(2));
      final first = find.textContaining('Bbb');
      final second = find.textContaining('Ccc');
      expect(first, findsOneWidget);
      expect(second, findsOneWidget);
      expect(find.textContaining('Aaa'), findsNothing);
      final banners = find.byType(DocumentExpiryBanner);
      final a = tester.getRect(banners.at(0));
      final b = tester.getRect(banners.at(1));
      expect(b.top - a.bottom, closeTo(4 + 2, 3)); // 4 dp gap (+ the hairline borders)
      expect(a.top, lessThan(b.top));
    });

    testWidgets('each banner is at least 56 dp tall and full width', (tester) async {
      await pumpBanners(tester, [_doc('a', 20, label: 'A')]);
      final r = tester.getRect(find.byType(DocumentExpiryBanner));
      expect(r.height, greaterThanOrEqualTo(56));
      expect(r.width, 390 - 32);
    });

    testWidgets('slides in from above', (tester) async {
      store = MemoryArsbStore();
      final c = Get.put(
        DocumentExpiryBannerController(
          repository: _Repo([_doc('a', 20, label: 'A')]),
          store: store,
          clock: () => _now,
          ownerId: () => 'd1',
          periodic: FakePeriodicFactory().call,
        ),
      );
      await tester.pumpWidget(arsbTestApp(DocumentExpiryBanners(controller: c, onOpen: (_) {})));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      final early = tester.getTopLeft(find.textContaining('expires in')).dy;
      await tester.pump(const Duration(milliseconds: 400));
      final settled = tester.getTopLeft(find.textContaining('expires in')).dy;
      expect(settled - early, greaterThan(20));
    });
  });

  group('looks right everywhere', () {
    for (final dark in [false, true]) {
      testWidgets('0.85x and 1.3x text on a 320 px phone (dark=$dark)', (tester) async {
        for (final scale in [0.85, 1.3]) {
          await pumpBanners(
            tester,
            [_doc('drivers_license', 20, label: "Driver's licence and vehicle permit"), _doc('b', 3, label: 'Insurance certificate')],
            dark: dark,
            textScale: scale,
            size: const Size(320, 640),
          );
          expect(tester.takeException(), isNull, reason: 'scale $scale');
          Get.reset();
          await tester.pumpWidget(const SizedBox());
        }
      });
    }

    testWidgets('reduced motion', (tester) async {
      await pumpBanners(tester, [_doc('a', 20, label: 'A')], disableAnimations: true);
      expect(find.byType(DocumentExpiryBanner), findsOneWidget);
    });
  });

  group('DocumentExpiryBannerShell', () {
    testWidgets('flag off: just the child, no controller', (tester) async {
      await tester.pumpWidget(
        arsbTestApp(
          DocumentExpiryBannerShell(onOpen: (_) {}, child: const Text('overlay')),
          scaffold: false,
        ),
      );
      expect(find.text('overlay'), findsOneWidget);
      expect(find.byType(DocumentExpiryBanners), findsNothing);
      expect(Get.isRegistered<DocumentExpiryBannerController>(), isFalse);
    });

    testWidgets('flag on: banners over the child, and the child is pushed down to clear them', (tester) async {
      ArsbUiFlags.documentExpiryBanner = true;
      store = MemoryArsbStore();
      final c = Get.put(
        DocumentExpiryBannerController(
          repository: _Repo([_doc('a', 20, label: 'A'), _doc('b', 3, label: 'B')]),
          store: store,
          clock: () => _now,
          ownerId: () => 'd1',
          periodic: FakePeriodicFactory().call,
        ),
      );
      await tester.pumpWidget(
        arsbTestApp(
          DocumentExpiryBannerShell(
            controller: c,
            onOpen: opened.add,
            child: const Align(
              alignment: Alignment.topLeft,
              child: Padding(padding: EdgeInsets.only(top: 50), child: Text('overlay')),
            ),
          ),
          scaffold: false,
        ),
      );
      final before = tester.getTopLeft(find.text('overlay')).dy;
      expect(before, 50);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      await tester.pump();
      expect(find.byType(DocumentExpiryBanner), findsNWidgets(2));
      final banners = tester.getRect(find.byType(DocumentExpiryBanners));
      final overlayTop = tester.getTopLeft(find.text('overlay')).dy;
      expect(c.reservedHeight.value, closeTo(banners.height, 1));
      expect(overlayTop, greaterThanOrEqualTo(banners.bottom - 1));
    });

    testWidgets('flag on, nothing due: the child is not moved', (tester) async {
      ArsbUiFlags.documentExpiryBanner = true;
      final c = Get.put(
        DocumentExpiryBannerController(
          repository: _Repo([]),
          store: MemoryArsbStore(),
          clock: () => _now,
          ownerId: () => 'd1',
          periodic: FakePeriodicFactory().call,
        ),
      );
      await tester.pumpWidget(
        arsbTestApp(
          DocumentExpiryBannerShell(
            controller: c,
            onOpen: (_) {},
            child: const Align(
              alignment: Alignment.topLeft,
              child: Padding(padding: EdgeInsets.only(top: 50), child: Text('overlay')),
            ),
          ),
          scaffold: false,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(tester.getTopLeft(find.text('overlay')).dy, 50);
    });
  });

  // TODO: integration - tapping a banner on the real Home opens the Documents
  // sheet at that document's upload (HomeScreen._openDocumentFromBanner ->
  // DocumentsSheet.focusDocumentKey); needs the auth + market + checklist
  // stack, so it is covered on a device / staging.
  test('integration stub', () {}, skip: 'needs a signed-in session against staging');
}
