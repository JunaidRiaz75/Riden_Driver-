// P4-01: a pending reconnect timer is not cancelled when ensureConnected()
// succeeds in the meantime; the timer then opens a SECOND /ws/driver socket,
// replacing _socket without closing the first, which keeps delivering frames.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/services/driver_socket_service.dart';
import 'package:riden_driver_app/services/lost_found_service.dart';

import '../support/device_harness.dart';

class FakeSocket extends Stream<dynamic> implements WebSocket {
  final _in = StreamController<dynamic>();
  bool closed = false;
  void addFromServerForTest(String f) => _in.add(f);
  @override
  StreamSubscription<dynamic> listen(void Function(dynamic)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      _in.stream.listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  void add(dynamic data) {}
  @override
  Future<dynamic> close([int? code, String? reason]) async => closed = true;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  installFakeSecureStorage();
  Get.testMode = true;

  test('one live driver socket after fail -> ensureConnected -> timer', () async {
    resetDeviceState();
    Get.reset();
    final auth = Get.put(AuthController());
    await auth.ready;
    auth.userId.value = 'driver-1';
    auth.token.value = 'a.b.c';

    final sockets = <FakeSocket>[];
    var calls = 0;
    DriverSocketService.connector = (u, {Map<String, dynamic>? headers}) async {
      calls++;
      if (calls == 1) throw const SocketException('offline (test)');
      final s = FakeSocket();
      sockets.add(s);
      return s;
    };
    DriverSocketService.I.ensureConnected(); // fails -> reconnect in 3 s
    await pumpEventQueue(times: 20);
    DriverSocketService.I.ensureConnected(); // e.g. refreshProfile: succeeds
    await pumpEventQueue(times: 20);
    expect(sockets, hasLength(1));
    await Future<void>.delayed(const Duration(milliseconds: 3300));
    await pumpEventQueue(times: 20);

    // After logout no socket may route frames. (Moved below disconnect():
    // with the fix sockets.first IS the one live socket, which legitimately
    // routes frames until logout.)
    DriverSocketService.I.disconnect();
    final before = LostFoundService.changes.value;
    sockets.first.addFromServerForTest('{"event":"lost_found_update"}');
    await pumpEventQueue(times: 20);
    final leakedStillRoutes = LostFoundService.changes.value != before;
    expect(
      (calls, sockets.length, sockets.first.closed, leakedStillRoutes),
      (2, 1, true, false),
      reason: '(connector calls, sockets opened, first closed?, leaked socket routes frames?)',
    );
  });
}
