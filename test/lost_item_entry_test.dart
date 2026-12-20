import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/lost_item.dart';
import 'package:riden_driver_app/screens/lost_item/lost_item_chat_entry.dart';
import 'package:riden_driver_app/services/lost_item_repository.dart';

const _thread = {
  'case_id': 'c1',
  'case_number': 'LI-1',
  'ride_id': 'r1',
  'status': 'open',
  'description': 'Umbrella',
  'expires_at': '2026-10-05T12:00:00Z',
  'chat': {
    'enabled': false,
    'firebase_path': 'lost_items/r1',
    'database_url': null,
  },
  'messages': <Object>[],
};

({LostItemRepository repo, List<String> urls}) _repo(
  Future<http.Response> Function() reply,
) {
  final urls = <String>[];
  return (
    repo: LostItemRepository(
      send: (method, url, {body}) {
        urls.add('$method ${url.path}');
        return reply();
      },
    ),
    urls: urls,
  );
}

void main() {
  group('history entry visibility', () {
    test('shown (a thread comes back) when a completed trip has one', () async {
      final t = _repo(() async => http.Response(jsonEncode(_thread), 200));
      final c = await lostItemThreadForTrip(
        repo: t.repo,
        rideId: 'r1',
        tripCompleted: true,
      );
      expect(c, isNotNull);
      expect(c!.status, 'open');
      expect(t.urls.single, startsWith('GET '));
      expect(t.urls.single, endsWith('/rides/r1/lost-item'));
    });

    test('hidden when the trip has no thread (404)', () async {
      final t = _repo(() async => http.Response('{"detail":"none"}', 404));
      expect(
        await lostItemThreadForTrip(
          repo: t.repo,
          rideId: 'r1',
          tripCompleted: true,
        ),
        isNull,
      );
      expect(t.urls, hasLength(1));
    });

    test('hidden when it is not this driver\'s trip (403)', () async {
      final t = _repo(() async => http.Response('{"detail":"no"}', 403));
      expect(
        await lostItemThreadForTrip(
          repo: t.repo,
          rideId: 'r1',
          tripCompleted: true,
        ),
        isNull,
      );
    });

    test(
      'hidden, quietly, when the lookup fails (offline, server error)',
      () async {
        for (final reply in <Future<http.Response> Function()>[
          () async => throw const SocketException('offline'),
          () async => http.Response('boom', 500),
        ]) {
          final t = _repo(reply);
          expect(
            await lostItemThreadForTrip(
              repo: t.repo,
              rideId: 'r1',
              tripCompleted: true,
            ),
            isNull,
          );
        }
      },
    );

    test('only completed trips are even asked about', () async {
      final t = _repo(() async => http.Response(jsonEncode(_thread), 200));
      expect(
        await lostItemThreadForTrip(
          repo: t.repo,
          rideId: 'r1',
          tripCompleted: false,
        ),
        isNull,
      );
      expect(
        await lostItemThreadForTrip(
          repo: t.repo,
          rideId: '',
          tripCompleted: true,
        ),
        isNull,
      );
      expect(
        t.urls,
        isEmpty,
        reason: 'no request for a cancelled trip or a missing id',
      );
    });

    test('a closed thread is still offered (read-only transcript)', () async {
      final t = _repo(
        () async =>
            http.Response(jsonEncode({..._thread, 'status': 'resolved'}), 200),
      );
      final c = await lostItemThreadForTrip(
        repo: t.repo,
        rideId: 'r1',
        tripCompleted: true,
      );
      expect(c, isA<LostItemCase>());
      expect(c!.status, 'resolved');
    });

    test(
      '"completed" follows the booking model: completed and ended-early only',
      () {
        BookingModel withStatus(String s) =>
            BookingModel.fromJson({'status': s, 'id': 1});
        expect(withStatus('completed').isCompletedTrip, isTrue);
        expect(withStatus('ended_early').isCompletedTrip, isTrue);
        expect(withStatus('cancelled').isCompletedTrip, isFalse);
        expect(withStatus('started').isCompletedTrip, isFalse);
      },
    );
  });
}
