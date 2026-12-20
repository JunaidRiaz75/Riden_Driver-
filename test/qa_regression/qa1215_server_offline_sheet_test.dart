// QA 2026-12-15 (P2-3): the server takes the driver offline (HOS limit /
// jurisdiction) while a menu sheet is open. The sheet history (bfde359)
// still held `online`, and both Home (_dismissAllSheets -> _homeDestination)
// and Back (_backToPreviousSheet) read it first -> the driver landed on the
// Online screen while offline. A copy of HomeScreen's setState override and
// _homeDestination, driving the REAL SheetNavigationHistory,
// serverOfflineStates and stateForOnlineFlag the way the worker does.
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/home/home.dart';
import 'package:riden_driver_app/home/sheet_navigation_history.dart';

const _home = {
  DriverState.offline,
  DriverState.online,
  DriverState.moving,
  DriverState.requesting,
  DriverState.arriving,
  DriverState.pickup,
  DriverState.activeRide,
  DriverState.review,
  DriverState.rating,
}; // home.dart:182-192

class _Home {
  DriverState state = DriverState.online;
  DriverState? previous;
  bool isOnline = true;
  final history = SheetNavigationHistory<DriverState>();
  void set(DriverState next) {
    // home.dart:277-286
    final prev = state;
    state = next;
    if (state == prev) return;
    _home.contains(state) ? history.clear() : history.record(prev);
  }

  DriverState homeDestination() => // home.dart:288-298
      history.homeState(_home.contains) ??
      (previous != null && _home.contains(previous) ? previous! : null) ??
      (isOnline ? DriverState.online : DriverState.offline);
}

void main() {
  for (final close in ['Home (dismiss all)', 'Back']) {
    test('server offline under a menu sheet, then $close: lands offline', () {
      final h = _Home();
      h.previous = h.state;
      h.set(DriverState.menu); // _toggleMenu, 1760-1762
      h.set(DriverState.earnings); // Menu > Earnings
      // ServerOfflineService flips the flag; the worker, home.dart:588-596:
      h.isOnline = false;
      final next = serverOfflineStates(h.state, h.previous);
      h.set(next.state);
      h.previous = next.previous;
      h.history.updateAll((s) => stateForOnlineFlag(s, false));
      final DriverState landed;
      if (close == 'Back') {
        h.history.popPrevious(); // Earnings -> Menu
        landed = h.history.popPrevious() ?? h.homeDestination(); // Menu -> ?
      } else {
        landed = h.homeDestination();
      }
      expect(
        landed,
        DriverState.offline,
        reason:
            'driver is offline server-side but Home shows the Online screen',
      );
    });
  }

  test('Go Online from the car under an open sheet: closing lands online', () {
    final h = _Home()
      ..state = DriverState.offline
      ..isOnline = false;
    h.previous = h.state;
    h.set(DriverState.menu);
    h.set(DriverState.earnings);
    // _onCarOnlineChanged(true) while a sheet is open:
    h.isOnline = true;
    h.previous = stateForOnlineFlag(h.previous!, true);
    h.history.updateAll((s) => stateForOnlineFlag(s, true));
    expect(h.homeDestination(), DriverState.online);
  });

  test('stateForOnlineFlag only touches the online / offline screens', () {
    expect(stateForOnlineFlag(DriverState.online, false), DriverState.offline);
    expect(stateForOnlineFlag(DriverState.moving, false), DriverState.offline);
    expect(stateForOnlineFlag(DriverState.offline, true), DriverState.online);
    expect(stateForOnlineFlag(DriverState.menu, false), DriverState.menu);
    expect(stateForOnlineFlag(DriverState.pickup, false), DriverState.pickup);
  });
}
