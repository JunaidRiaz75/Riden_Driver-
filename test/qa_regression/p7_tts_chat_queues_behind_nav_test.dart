// P7-4: a passenger chat read-out must not cut off a navigation prompt that
// is being spoken; it waits for the prompt to finish.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/tts_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter_tts');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('chat waits for the turn prompt instead of stopping it', () async {
    final calls = <String>[];
    final navDone = Completer<void>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'speak' || call.method == 'stop') {
        calls.add('${call.method}:${call.arguments ?? ''}');
      }
      // With awaitSpeakCompletion the native speak returns when done talking.
      if (call.method == 'speak' && call.arguments == 'Turn left onto Main') {
        await navDone.future;
      }
      return 1;
    });
    final tts = TtsService.forTest();
    final nav = tts.speak('Turn left onto Main');
    await Future<void>.delayed(Duration.zero);
    final chat = tts.speakMessage('Sam', 'Running late');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(calls, ['speak:Turn left onto Main'],
        reason: 'no stop and no chat while the turn prompt is still speaking');
    navDone.complete();
    await nav;
    await chat;
    expect(calls, ['speak:Turn left onto Main', 'speak:Message from Sam: Running late']);
  });

  test('with no navigation prompt playing, chat still cuts off an older chat', () async {
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'speak' || call.method == 'stop') calls.add(call.method);
      return 1;
    });
    await TtsService.forTest().speakMessage('Sam', 'hi');
    expect(calls, ['stop', 'speak']);
  });
}
