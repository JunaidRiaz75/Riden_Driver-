import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/home/home.dart';
import 'package:riden_driver_app/home/sheet_navigation_history.dart';

void main() {
  test('back from Documents opened in Menu returns to Menu', () {
    final history = SheetNavigationHistory<DriverState>()
      ..record(DriverState.offline)
      ..record(DriverState.menu);

    expect(history.popPrevious(), DriverState.menu);
  });

  test('back returns one sheet while dismiss resolves to the home state', () {
    final history = SheetNavigationHistory<DriverState>()
      ..record(DriverState.offline)
      ..record(DriverState.menu)
      ..record(DriverState.aboutUs);

    expect(
      history.homeState((state) => state == DriverState.offline),
      DriverState.offline,
    );
    expect(history.popPrevious(), DriverState.aboutUs);
    expect(history.popPrevious(), DriverState.menu);
    expect(history.popPrevious(), DriverState.offline);
    expect(history.popPrevious(), isNull);
  });
}
