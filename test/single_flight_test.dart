import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/utils/single_flight.dart';

void main() {
  test('concurrent callers share one execution and one result', () async {
    final flight = SingleFlight<int>();
    final gate = Completer<int>();
    var runs = 0;

    Future<int> task() {
      runs++;
      return gate.future;
    }

    final a = flight.run(task);
    final b = flight.run(task);
    final c = flight.run(task);
    expect(identical(a, b), isTrue);
    expect(identical(b, c), isTrue);

    gate.complete(42);
    expect(await Future.wait([a, b, c]), [42, 42, 42]);
    expect(runs, 1);
  });

  test('a call after completion starts a fresh execution', () async {
    final flight = SingleFlight<int>();
    var runs = 0;

    Future<int> task() async => ++runs;

    expect(await flight.run(task), 1);
    expect(await flight.run(task), 2);
    expect(runs, 2);
  });

  test('a new call made as the first one resumes is not swallowed', () async {
    final flight = SingleFlight<int>();
    var runs = 0;
    Future<int> task() async => ++runs;

    final second = flight.run(task).then((_) => flight.run(task));
    expect(await second, 2);
    expect(runs, 2);
  });

  test('an error reaches every waiter and does not stick', () async {
    final flight = SingleFlight<int>();
    final gate = Completer<int>();
    var runs = 0;

    Future<int> failing() {
      runs++;
      return gate.future;
    }

    final results = <Object?>[];
    final waiters = [
      for (var i = 0; i < 3; i++)
        flight.run(failing).then<void>((_) => results.add('ok'),
            onError: (Object e) => results.add(e)),
    ];
    gate.completeError(StateError('boom'));
    await Future.wait(waiters);

    expect(runs, 1);
    expect(results, hasLength(3));
    expect(results.every((r) => r is StateError), isTrue);

    // The failed run must not be cached: the next call runs again and works.
    expect(await flight.run(() async => 7), 7);
  });

  test('a task that throws synchronously is reported and does not stick',
      () async {
    final flight = SingleFlight<int>();

    await expectLater(
      flight.run(() => throw StateError('sync boom')),
      throwsA(isA<StateError>()),
    );
    expect(await flight.run(() async => 9), 9);
  });
}
