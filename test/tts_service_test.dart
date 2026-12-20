// TtsService keeps both of its jobs apart:
//  * speak(text)        - navigation prompts QUEUE behind each other and are never
//                         cut off, and nothing about the audio session changes;
//  * speakMessage(...)  - a passenger's chat message (cuts off what is playing);
//  * speakPrompt(text)  - an ARSB safety check-in prompt: INTERRUPTS, and is the
//                         only path that ducks other audio (shares the speaker
//                         with the driver's navigation app).
// A driver who never hears a voice prompt therefore sees no audio-session change.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/tts_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('flutter_tts');
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return 1;
    });
    TtsService.isIOS = () => false;
    TtsService.isAndroid = () => false;
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  List<String> names() => calls.map((c) => c.method).toList();
  List<String> spoken() =>
      calls.where((c) => c.method == 'speak').map((c) => c.arguments.toString()).toList();
  bool touchedAudioSession() =>
      names().contains('setIosAudioCategory') || names().contains('setAudioAttributesForNavigation');

  // The service is a singleton that configures itself once, so the order of the
  // tests matters: everything that must run before any prompt comes first.
  group('before any voice prompt', () {
    test('speak() queues: it never stops what is playing and never touches the audio session', () async {
      TtsService.isAndroid = () => true; // the platform where the change is observable
      await TtsService().speak('Turn left in 200 metres');
      await TtsService().speak('Then turn right');
      expect(spoken(), ['Turn left in 200 metres', 'Then turn right']);
      expect(names(), isNot(contains('stop')));
      expect(touchedAudioSession(), isFalse);
    });

    test('speak() ignores blank text', () async {
      await TtsService().speak('   ');
      expect(calls, isEmpty);
    });

    test('a chat message cuts off what is playing and does not touch the audio session either', () async {
      TtsService.isAndroid = () => true;
      await TtsService().speakMessage('Sam', 'Running 2 minutes late');
      expect(names(), containsAllInOrder(['stop', 'speak']));
      expect(spoken().single, 'Message from Sam: Running 2 minutes late');
      expect(touchedAudioSession(), isFalse);
    });
  });

  group('voice prompts', () {
    test('speakPrompt interrupts, speaks the text as given, and restores the chat voice', () async {
      await TtsService().speakPrompt('  Riden safety check. Please say maple.  ', language: 'fr-CA');
      expect(spoken().single, 'Riden safety check. Please say maple.');
      final order = names();
      expect(order.indexOf('stop'), lessThan(order.indexOf('speak')));
      final languages = calls.where((c) => c.method == 'setLanguage').map((c) => c.arguments).toList();
      expect(languages.last, 'en-US', reason: 'the chat read-out voice is restored');
      expect(languages, contains('fr-CA'));
    });

    test('blank prompt text says nothing', () async {
      await TtsService().speakPrompt('   ');
      expect(calls, isEmpty);
    });

    test('iOS: navigation prompts leave the audio session alone and a prompt still speaks', () async {
      // (flutter_tts only sends setIosAudioCategory when it runs on an iPhone, so
      // the ducking call itself cannot be observed from a desktop test host.)
      final tts = TtsService.forTest();
      TtsService.isIOS = () => true;
      await tts.speak('Turn left');
      expect(touchedAudioSession(), isFalse, reason: 'navigation prompts leave the session alone');
      await tts.speakPrompt('Please say maple');
      expect(spoken(), ['Turn left', 'Please say maple']);
    });

    test('Android: the first prompt is tagged as navigation guidance (once)', () async {
      final tts = TtsService.forTest();
      TtsService.isAndroid = () => true;
      await tts.speakMessage('Sam', 'hello');
      expect(touchedAudioSession(), isFalse);
      await tts.speakPrompt('Please say maple');
      await tts.speakPrompt('Please say maple again');
      expect(calls.where((c) => c.method == 'setAudioAttributesForNavigation'), hasLength(1));
      expect(calls.where((c) => c.method == 'setIosAudioCategory'), isEmpty);
    });
  });
}
