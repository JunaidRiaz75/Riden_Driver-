import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';

void main() {
  group('TabletLayout', () {
    test('keeps the phone design size on phones', () {
      expect(
        TabletLayout.designSizeFor(const Size(390, 844)),
        TabletLayout.designSize,
      );
    });

    test('caps tablet scaling in both orientations', () {
      for (final screen in const [Size(1024, 1366), Size(1366, 1024)]) {
        final design = TabletLayout.designSizeFor(screen);
        expect(screen.width / design.width, closeTo(1.15, 0.001));
        expect(screen.height / design.height, closeTo(1.15, 0.001));
      }
    });
  });

  testWidgets('TabletContentWidth fills phones and caps tablet sheets', (
    tester,
  ) async {
    Future<void> pumpAt(Size size) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(size: size),
            child: Scaffold(
              body: TabletContentWidth(
                child: SizedBox.expand(key: const Key('sheet')),
              ),
            ),
          ),
        ),
      );
    }

    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpAt(const Size(390, 844));
    expect(tester.getSize(find.byKey(const Key('sheet'))).width, 390);

    await pumpAt(const Size(1024, 1366));
    expect(
      tester.getSize(find.byKey(const Key('sheet'))).width,
      TabletLayout.contentMaxWidth,
    );

    await pumpAt(const Size(1366, 1024));
    expect(
      tester.getSize(find.byKey(const Key('sheet'))).width,
      TabletLayout.landscapeContentMaxWidth,
    );
  });

  testWidgets('TabletSafeAreaColumn widens content in landscape', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1366, 1024);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: Size(1366, 1024)),
          child: Scaffold(
            body: TabletSafeAreaColumn(
              child: SafeArea(
                child: SizedBox.expand(key: const Key('content')),
              ),
            ),
          ),
        ),
      ),
    );

    expect(
      tester.getSize(find.byKey(const Key('content'))).width,
      TabletLayout.landscapeContentMaxWidth,
    );
  });

  testWidgets('TabletSheetWidth avoids applying tablet side insets twice', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1024, 1366);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(1024, 1366),
            padding: EdgeInsets.only(left: 232, right: 232),
          ),
          child: Scaffold(
            body: TabletSheetWidth(
              child: SafeArea(child: SizedBox.expand(key: const Key('sheet'))),
            ),
          ),
        ),
      ),
    );

    expect(
      tester.getSize(find.byKey(const Key('sheet'))).width,
      TabletLayout.contentMaxWidth,
    );

    tester.view.physicalSize = const Size(1366, 1024);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: Size(1366, 1024)),
          child: Scaffold(
            body: TabletSheetWidth(
              child: SafeArea(child: SizedBox.expand(key: const Key('sheet'))),
            ),
          ),
        ),
      ),
    );
    expect(
      tester.getSize(find.byKey(const Key('sheet'))).width,
      TabletLayout.landscapeContentMaxWidth,
    );
  });
}
