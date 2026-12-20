import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/services/airport_queue_service.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';

const Color _accent = Color(0xFF22D3EE);

/// The pill on the idle home map: shown only inside an airport zone (or while
/// the driver holds a queue spot), hidden otherwise and on any 404 / failure.
/// Tapping it opens [AirportQueueScreen].
class AirportQueuePill extends StatefulWidget {
  const AirportQueuePill({super.key});

  @override
  State<AirportQueuePill> createState() => _AirportQueuePillState();
}

class _AirportQueuePillState extends State<AirportQueuePill> {
  final _svc = AirportQueueService.I;

  @override
  void initState() {
    super.initState();
    _svc.watch();
  }

  @override
  void dispose() {
    _svc.unwatch();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final s = _svc.status.value;
      if (!s.visible) return const SizedBox.shrink();
      final spot = s.spot;
      final label = spot != null
          ? '${spot.zoneName} queue · #${spot.position}'
          : '${s.zone!.name} · Join the queue';
      return Semantics(
        button: true,
        label: label,
        child: GestureDetector(
          key: const ValueKey('airport_queue_pill'),
          onTap: () => Get.to(() => const AirportQueueScreen()),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xF0121212),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: _accent.withValues(alpha: 0.6)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.local_airport_rounded, color: _accent, size: 18),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.label(Colors.white).copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }
}

/// Airport queue: join (check in), see your place and how long you've waited,
/// leave. Same routes as ops' console queue (`/airport-queue/...`).
class AirportQueueScreen extends StatefulWidget {
  const AirportQueueScreen({super.key});

  @override
  State<AirportQueueScreen> createState() => _AirportQueueScreenState();
}

class _AirportQueueScreenState extends State<AirportQueueScreen> {
  final _svc = AirportQueueService.I;
  Timer? _tick;
  String? _error;

  @override
  void initState() {
    super.initState();
    _svc.watch();
    // The "Waiting N min" line moves on without a new read.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _svc.unwatch();
    super.dispose();
  }

  Future<void> _run(Future<String?> Function() action) async {
    final err = await action();
    if (mounted) setState(() => _error = err);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = isDark ? Colors.white : AppColors.textDark;
    final secondary = isDark ? RidenColors.textSecondary : AppColors.textLight;

    return Scaffold(
      appBar: AppBar(title: const Text('Airport queue')),
      body: SafeArea(
        child: Obx(() {
          final s = _svc.status.value;
          final busy = _svc.busy.value;
          final spot = s.spot;
          final zone = s.zone;

          Widget body;
          if (spot != null) {
            body = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(spot.zoneName, style: AppTypography.h3(secondary)),
                const SizedBox(height: 12),
                Text('#${spot.position}',
                    key: const ValueKey('airport_queue_position'),
                    style: AppTypography.h1(primary).copyWith(fontSize: 56)),
                const SizedBox(height: 4),
                Text(airportPositionLabel(spot), style: AppTypography.bodyLarge(primary)),
                const SizedBox(height: 4),
                Text(airportWaitLabel(spot, DateTime.now()),
                    style: AppTypography.bodyMedium(secondary)),
                const SizedBox(height: 24),
                Text(
                  "Stay in the lot. When you're dispatched the ride opens on its own.",
                  style: AppTypography.bodySmall(secondary),
                ),
                const Spacer(),
                OutlinedButton(
                  key: const ValueKey('airport_queue_leave'),
                  onPressed: busy ? null : () => _run(() => _svc.leave(spot.zoneId)),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  child: const Text('Leave the queue'),
                ),
              ],
            );
          } else if (zone != null) {
            body = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.local_airport_rounded, color: _accent, size: 48),
                const SizedBox(height: 12),
                Text(zone.name, style: AppTypography.h2(primary)),
                const SizedBox(height: 8),
                Text(
                  "You're in the airport zone. Join the queue to get airport rides in turn.",
                  style: AppTypography.bodyMedium(secondary),
                ),
                const Spacer(),
                ElevatedButton(
                  key: const ValueKey('airport_queue_join'),
                  onPressed: busy ? null : () => _run(() => _svc.checkIn(zone.id)),
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    backgroundColor: _accent,
                    foregroundColor: Colors.black,
                  ),
                  child: const Text('Join the queue'),
                ),
              ],
            );
          } else {
            body = Center(
              child: Text(
                'The airport queue is available inside an airport zone.',
                textAlign: TextAlign.center,
                style: AppTypography.bodyMedium(secondary),
              ),
            );
          }

          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: body),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_error!,
                        key: const ValueKey('airport_queue_error'),
                        style: AppTypography.bodySmall(RidenColors.brandRed)),
                  ),
              ],
            ),
          );
        }),
      ),
    );
  }
}
