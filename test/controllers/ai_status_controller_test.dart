import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/ai_status_controller.dart';
import 'package:riden_driver_app/models/ai_supervision_status.dart';
import 'package:riden_driver_app/services/ai_status_repository.dart';
import 'package:riden_driver_app/services/arsb_store.dart';

class FakeAiStatusRepository implements AiStatusRepository {
  FakeAiStatusRepository(this.reply);

  Future<AiSupervisionStatus?> Function() reply;
  int calls = 0;

  @override
  Future<AiSupervisionStatus?> fetch() {
    calls++;
    return reply();
  }
}

const _active = AiSupervisionStatus(AiSupervisionState.active);
const _manual = AiSupervisionStatus(AiSupervisionState.manual);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late MemoryArsbStore store;
  late DateTime now;

  setUp(() {
    store = MemoryArsbStore();
    now = DateTime(2026, 10, 4, 12);
  });
  tearDown(Get.reset);

  AiStatusController make(FakeAiStatusRepository repo) => Get.put(
    AiStatusController(repository: repo, store: store, clock: () => now),
  );

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('reads the status once on creation', () async {
    final repo = FakeAiStatusRepository(() async => _active);
    final c = make(repo);
    expect(c.status.value, AiSupervisionState.unknown);
    await settle();
    expect(c.status.value, AiSupervisionState.active);
    expect(repo.calls, 1);
  });

  test('manual mode', () async {
    final c = make(FakeAiStatusRepository(() async => _manual));
    await settle();
    expect(c.status.value, AiSupervisionState.manual);
  });

  test('a failed read leaves it unknown, silently', () async {
    final c = make(FakeAiStatusRepository(() async => null));
    await settle();
    expect(c.status.value, AiSupervisionState.unknown);
  });

  test('a fresh cache answers without the network (5 minutes)', () async {
    final repo = FakeAiStatusRepository(() async => _active);
    final c = make(repo);
    await settle();
    expect(repo.calls, 1);

    now = now.add(const Duration(minutes: 4, seconds: 59));
    await c.refreshStatus();
    expect(repo.calls, 1);
    expect(c.status.value, AiSupervisionState.active);

    now = now.add(const Duration(seconds: 2)); // 5 min 1 s since the read
    repo.reply = () async => _manual;
    await c.refreshStatus();
    expect(repo.calls, 2);
    expect(c.status.value, AiSupervisionState.manual);
  });

  test('force skips the cache', () async {
    final repo = FakeAiStatusRepository(() async => _active);
    final c = make(repo);
    await settle();
    await c.refreshStatus(force: true);
    expect(repo.calls, 2);
  });

  test('unknown is remembered too, so a forbidden endpoint is asked once per window', () async {
    final repo = FakeAiStatusRepository(() async => null);
    final c = make(repo);
    await settle();
    await c.refreshStatus();
    await c.refreshStatus();
    expect(repo.calls, 1);
    now = now.add(const Duration(minutes: 6));
    await c.refreshStatus();
    expect(repo.calls, 2);
  });

  test('the cache survives a new controller (an app restart)', () async {
    final repo = FakeAiStatusRepository(() async => _manual);
    make(repo);
    await settle();
    Get.reset();

    final second = FakeAiStatusRepository(() async => _active);
    final c = make(second);
    await settle();
    expect(second.calls, 0);
    expect(c.status.value, AiSupervisionState.manual);
  });

  test('a corrupt or future-dated cache entry is ignored', () async {
    await store.write(AiStatusController.cacheKey, 'garbage');
    final repo = FakeAiStatusRepository(() async => _active);
    make(repo);
    await settle();
    expect(repo.calls, 1);

    Get.reset();
    await store.write(AiStatusController.cacheKey, {
      'state': 'manual',
      'at': now.add(const Duration(hours: 1)).millisecondsSinceEpoch,
    });
    final repo2 = FakeAiStatusRepository(() async => _active);
    make(repo2);
    await settle();
    expect(repo2.calls, 1);
  });

  test('coming back to the foreground refreshes, subject to the cache', () async {
    final repo = FakeAiStatusRepository(() async => _active);
    make(repo);
    await settle();
    expect(repo.calls, 1);

    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle();
    expect(repo.calls, 1); // still fresh

    now = now.add(const Duration(minutes: 6));
    repo.reply = () async => _manual;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle();
    expect(repo.calls, 2);
    expect(Get.find<AiStatusController>().status.value, AiSupervisionState.manual);
  });

  test('concurrent refreshes share one request', () async {
    final repo = FakeAiStatusRepository(() async => _active);
    final c = make(repo);
    await Future.wait([c.refreshStatus(force: true), c.refreshStatus(force: true), c.refreshStatus(force: true)]);
    expect(repo.calls, lessThanOrEqualTo(2)); // onInit's + the shared one
  });

  test('closing the controller stops listening for lifecycle changes', () async {
    final repo = FakeAiStatusRepository(() async => _active);
    make(repo);
    await settle();
    Get.delete<AiStatusController>(); // runs onClose
    now = now.add(const Duration(minutes: 6));
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle();
    expect(repo.calls, 1);
  });
}
