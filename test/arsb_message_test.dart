import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/arsb_message.dart';

String frame(Map<String, dynamic> m) => jsonEncode(m);

ArsbCheckInRequest checkIn(Object? raw) {
  final m = ArsbMessage.tryParse(raw);
  expect(m, isA<ArsbCheckInRequest>());
  return m as ArsbCheckInRequest;
}

void main() {
  group('CHECK_IN_REQUEST', () {
    test('parses every field', () {
      final r = checkIn(frame({
        'type': 'CHECK_IN_REQUEST',
        'ride_id': 'r1',
        'text': 'Riden safety check. Please say maple.',
        'audio_b64': 'QUJD',
        'challenge_word': 'maple',
        'respond_within_s': 45,
      }));
      expect(r.rideId, 'r1');
      expect(r.text, 'Riden safety check. Please say maple.');
      expect(r.audioB64, 'QUJD');
      expect(r.challengeWord, 'maple');
      expect(r.respondWithinS, 45);
      expect(r.respondWithin, const Duration(seconds: 45));
      expect(r.audioMime, 'audio/mpeg', reason: 'MP3 unless the message says otherwise');
    });

    test('respond_within_s defaults to 30 when missing or unusable', () {
      for (final v in [null, 0, -5, 'soon', double.nan, true]) {
        final r = checkIn(frame({
          'type': 'CHECK_IN_REQUEST',
          'text': 'hi',
          'challenge_word': 'maple',
          if (v != null) 'respond_within_s': v is double && v.isNaN ? 'NaN' : v,
        }));
        expect(r.respondWithinS, 30, reason: 'respond_within_s=$v');
      }
    });

    test('respond_within_s accepts numeric strings and floats', () {
      expect(
        checkIn(frame({'type': 'CHECK_IN_REQUEST', 'text': 'x', 'respond_within_s': '40'}))
            .respondWithinS,
        40,
      );
      expect(
        checkIn(frame({'type': 'CHECK_IN_REQUEST', 'text': 'x', 'respond_within_s': 25.6}))
            .respondWithinS,
        26,
      );
    });

    test('respond_within_s is clamped so a bad server value cannot pin the overlay', () {
      expect(
        checkIn(frame({'type': 'CHECK_IN_REQUEST', 'text': 'x', 'respond_within_s': 1}))
            .respondWithinS,
        kArsbMinRespondWithinS,
      );
      expect(
        checkIn(frame({'type': 'CHECK_IN_REQUEST', 'text': 'x', 'respond_within_s': 999999}))
            .respondWithinS,
        kArsbMaxRespondWithinS,
      );
    });

    test('audio_b64 may be empty or absent', () {
      final r = checkIn(frame({
        'type': 'CHECK_IN_REQUEST',
        'text': 'Please say maple',
        'audio_b64': '',
        'challenge_word': 'maple',
      }));
      expect(r.audioB64, isEmpty);
      final r2 = checkIn(frame({'type': 'CHECK_IN_REQUEST', 'text': 'Please say maple'}));
      expect(r2.audioB64, isEmpty);
    });

    test('a null audio_b64 is empty, not the string "null"', () {
      final r = checkIn(frame({
        'type': 'CHECK_IN_REQUEST',
        'text': 'x',
        'audio_b64': null,
        'challenge_word': null,
      }));
      expect(r.audioB64, isEmpty);
      expect(r.challengeWord, isEmpty);
    });

    test('audio_mime (or mime) overrides the MP3 default', () {
      expect(
        checkIn(frame({
          'type': 'CHECK_IN_REQUEST',
          'text': 'x',
          'audio_b64': 'QUJD',
          'audio_mime': 'audio/mpeg',
        })).audioMime,
        'audio/mpeg',
      );
      expect(
        checkIn(frame({'type': 'CHECK_IN_REQUEST', 'text': 'x', 'mime': 'audio/aac'})).audioMime,
        'audio/aac',
      );
      expect(
        checkIn(frame({'type': 'CHECK_IN_REQUEST', 'text': 'x', 'audio_mime': 'audio/ogg'})).audioMime,
        'audio/ogg',
      );
      expect(
        ArsbMessage.tryParse(frame({'type': 'NUDGE', 'text': 'x'})) is ArsbNudge &&
            (ArsbMessage.tryParse(frame({'type': 'NUDGE', 'text': 'x'})) as ArsbNudge).audioMime == 'audio/mpeg',
        isTrue,
      );
    });

    test('text alone or the challenge word alone is enough to show a check-in', () {
      expect(
        ArsbMessage.tryParse(frame({'type': 'CHECK_IN_REQUEST', 'text': 'Are you OK?'})),
        isA<ArsbCheckInRequest>(),
      );
      expect(
        ArsbMessage.tryParse(frame({'type': 'CHECK_IN_REQUEST', 'challenge_word': 'maple'})),
        isA<ArsbCheckInRequest>(),
      );
    });

    test('with neither text nor a word there is nothing to show', () {
      expect(ArsbMessage.tryParse(frame({'type': 'CHECK_IN_REQUEST'})), isNull);
      expect(
        ArsbMessage.tryParse(frame({'type': 'CHECK_IN_REQUEST', 'text': '  ', 'challenge_word': ''})),
        isNull,
      );
    });

    test('trims whitespace and tolerates a missing ride_id', () {
      final r = checkIn(frame({
        'type': 'CHECK_IN_REQUEST',
        'text': '  Say maple  ',
        'challenge_word': ' maple ',
      }));
      expect(r.text, 'Say maple');
      expect(r.challengeWord, 'maple');
      expect(r.rideId, isEmpty);
    });
  });

  group('NUDGE', () {
    test('parses text and audio', () {
      final m = ArsbMessage.tryParse(frame({
        'type': 'NUDGE',
        'text': 'Everything okay?',
        'audio_b64': 'QUJD',
      })) as ArsbNudge;
      expect(m.text, 'Everything okay?');
      expect(m.audioB64, 'QUJD');
      expect(m.isEmpty, isFalse);
    });

    test('an empty nudge is still a nudge (the server\'s acknowledgement)', () {
      final m = ArsbMessage.tryParse(frame({'type': 'NUDGE'})) as ArsbNudge;
      expect(m.isEmpty, isTrue);
    });
  });

  group('NUDGE retry / replay', () {
    test('retry and replay flags are read (bool or "true")', () {
      final m = ArsbMessage.tryParse(frame({'type': 'NUDGE', 'text': 'Sorry?', 'retry': true})) as ArsbNudge;
      expect(m.retry, isTrue);
      expect(m.replay, isFalse);
      final r = ArsbMessage.tryParse(frame({'type': 'NUDGE', 'text': 'Again', 'replay': 'true'})) as ArsbNudge;
      expect(r.replay, isTrue);
      final plain = ArsbMessage.tryParse(frame({'type': 'NUDGE', 'text': 'Hi'})) as ArsbNudge;
      expect(plain.retry, isFalse);
      expect(plain.replay, isFalse);
      final junk = ArsbMessage.tryParse(frame({'type': 'NUDGE', 'retry': 'yes', 'replay': 1})) as ArsbNudge;
      expect(junk.retry, isFalse);
      expect(junk.replay, isFalse);
    });
  });

  group('ERROR frames', () {
    test('the code is read and lower-cased', () {
      final m = ArsbMessage.tryParse(frame({'type': 'ERROR', 'code': 'BAD_AUDIO', 'message': 'too short'}))
          as ArsbServerError;
      expect(m.code, ArsbErrorCode.badAudio);
      expect(m.message, 'too short');
    });

    test('every known code, and the type in any case', () {
      for (final code in [
        ArsbErrorCode.badAudio,
        ArsbErrorCode.rateLimited,
        ArsbErrorCode.voiceConsentRequired,
        ArsbErrorCode.noOpenCheckin,
      ]) {
        final m = ArsbMessage.tryParse(frame({'type': 'error', 'code': code})) as ArsbServerError;
        expect(m.code, code);
      }
    });

    test('code may arrive as error/reason, detail as the message', () {
      expect((ArsbMessage.tryParse(frame({'type': 'ERROR', 'error': 'rate_limited'})) as ArsbServerError).code,
          'rate_limited');
      expect((ArsbMessage.tryParse(frame({'type': 'ERROR', 'reason': 'no_open_checkin'})) as ArsbServerError).code,
          'no_open_checkin');
      expect((ArsbMessage.tryParse(frame({'type': 'ERROR', 'code': 'x', 'detail': 'why'})) as ArsbServerError)
          .message, 'why');
    });

    test('an ERROR with no code is still an error (generic handling)', () {
      expect((ArsbMessage.tryParse(frame({'type': 'ERROR'})) as ArsbServerError).code, isEmpty);
    });
  });

  group('COACHING', () {
    test('parses the tip', () {
      final m = ArsbMessage.tryParse(frame({'type': 'COACHING', 'text': 'Smooth braking.'}))
          as ArsbCoaching;
      expect(m.text, 'Smooth braking.');
    });

    test('an empty tip is dropped', () {
      expect(ArsbMessage.tryParse(frame({'type': 'COACHING', 'text': ''})), isNull);
      expect(ArsbMessage.tryParse(frame({'type': 'COACHING'})), isNull);
    });
  });

  group('GEOFENCE_ALERT', () {
    test('parses every field', () {
      final m = ArsbMessage.tryParse(frame({
        'type': 'GEOFENCE_ALERT',
        'zone_name': 'Richardson Airport',
        'restriction': 'airport_tnc',
        'distance_m': 120.5,
        'severity': 'WARNING',
      })) as ArsbGeofenceAlert;
      expect(m.zoneName, 'Richardson Airport');
      expect(m.restriction, 'airport_tnc');
      expect(m.distanceM, 120.5);
      expect(m.severity, 'warning'); // normalised
    });

    test('distance may arrive as a string; severity is optional', () {
      final m = ArsbMessage.tryParse(frame({
        'type': 'GEOFENCE_ALERT',
        'zone_name': 'School',
        'restriction': 'school',
        'distance_m': '80',
      })) as ArsbGeofenceAlert;
      expect(m.distanceM, 80);
      expect(m.severity, isNull);
    });

    test('a missing, negative or junk distance is unknown, not zero', () {
      for (final d in [null, -3, 'far', double.infinity.toString()]) {
        final m = ArsbMessage.tryParse(frame({
          'type': 'GEOFENCE_ALERT',
          'zone_name': 'Z',
          'distance_m': ?d,
        })) as ArsbGeofenceAlert;
        expect(m.distanceM, isNull, reason: 'distance_m=$d');
      }
    });

    test('needs a zone name or a restriction', () {
      expect(ArsbMessage.tryParse(frame({'type': 'GEOFENCE_ALERT', 'distance_m': 5})), isNull);
      expect(
        ArsbMessage.tryParse(frame({'type': 'GEOFENCE_ALERT', 'restriction': 'no_stopping'})),
        isA<ArsbGeofenceAlert>(),
      );
    });
  });

  group('malformed and unknown frames', () {
    test('type matching is case-insensitive', () {
      expect(
        ArsbMessage.tryParse(frame({'type': 'coaching', 'text': 'hi'})),
        isA<ArsbCoaching>(),
      );
    });

    test('an unknown type is reported as such, never an error', () {
      final m = ArsbMessage.tryParse(frame({'type': 'SOMETHING_NEW', 'x': 1}));
      expect(m, isA<ArsbUnknownMessage>());
      expect((m as ArsbUnknownMessage).type, 'SOMETHING_NEW');
    });

    test('anything that is not a usable JSON object is dropped', () {
      for (final raw in <Object?>[
        null,
        '',
        '   ',
        'not json',
        '{"type": ',
        '[]',
        '[{"type":"NUDGE"}]',
        '"NUDGE"',
        '42',
        'true',
        42,
        true,
        <int>[1, 2, 3], // a binary frame
        frame({'text': 'no type'}),
        frame({'type': ''}),
        frame({'type': '   '}),
        frame({'type': null}),
      ]) {
        expect(ArsbMessage.tryParse(raw), isNull, reason: 'raw=$raw');
      }
    });

    test('a non-string type does not crash', () {
      expect(ArsbMessage.tryParse(frame({'type': 123})), isA<ArsbUnknownMessage>());
    });

    test('an already-decoded map is accepted', () {
      expect(
        ArsbMessage.tryParse({'type': 'COACHING', 'text': 'Nice.'}),
        isA<ArsbCoaching>(),
      );
    });

    test('wrongly-typed fields never throw', () {
      expect(
        ArsbMessage.tryParse(frame({
          'type': 'CHECK_IN_REQUEST',
          'text': ['not', 'a', 'string'],
          'challenge_word': {'a': 1},
          'respond_within_s': [1],
        })),
        isA<ArsbCheckInRequest>(),
      );
    });
  });

  group('encodeArsbConfirmFrame', () {
    test('is exactly {"type":"CONFIRM"}', () {
      expect(encodeArsbConfirmFrame(), '{"type":"CONFIRM"}');
      expect(jsonDecode(encodeArsbConfirmFrame()), {'type': 'CONFIRM'});
    });
  });

  group('encodeArsbAudioFrame', () {
    test('wraps the WAV exactly as the contract says', () {
      final wav = Uint8List.fromList(List<int>.generate(300, (i) => i % 256));
      final decoded = jsonDecode(encodeArsbAudioFrame(wav)) as Map<String, dynamic>;
      expect(decoded.keys.toSet(), {'type', 'audio_b64', 'mime'});
      expect(decoded['type'], 'AUDIO');
      expect(decoded['mime'], 'audio/wav');
      expect(base64Decode(decoded['audio_b64'] as String), wav);
    });
  });

  group('decodeArsbAudio', () {
    test('decodes valid base64', () {
      expect(decodeArsbAudio(base64Encode([1, 2, 3, 4])), Uint8List.fromList([1, 2, 3, 4]));
    });

    test('empty, blank or invalid base64 is null (so the text is spoken instead)', () {
      expect(decodeArsbAudio(''), isNull);
      expect(decodeArsbAudio('   '), isNull);
      expect(decodeArsbAudio('!!!not base64!!!'), isNull);
    });
  });
}
