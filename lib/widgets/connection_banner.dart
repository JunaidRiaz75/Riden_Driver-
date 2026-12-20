import 'dart:async';

import 'package:flutter/material.dart';
import 'package:riden_driver_app/services/connection_monitor.dart';
import 'package:riden_driver_app/services/offline_action_queue.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/timer_factory.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_entrance.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_tokens.dart';
import 'package:riden_driver_app/widgets/arsb/live_dot.dart';

/// The mid-ride connection banner (design preview, screen 04). A system
/// banner, not an ARSB card (no citron bar).
///
///  * Offline: amber, "Connection lost - your taps are saved and will send
///    when you're back online", a chip with how many taps are queued and
///    which, and a pulsing "Retrying".
///  * Back online (after being shown offline): green, "Back online", how many
///    saved taps were sent; it hides itself after [linger].
///
/// Shown only while [active] (a ride is in progress, or taps are still
/// saved); otherwise it takes no space.
class ConnectionBanner extends StatefulWidget {
  const ConnectionBanner({
    super.key,
    required this.monitor,
    required this.queue,
    required this.active,
    this.linger = const Duration(seconds: 4),
    this.timer,
  });

  final ConnectionMonitor monitor;
  final OfflineActionQueue queue;
  final bool active;
  final Duration linger;
  final TimerFactory? timer;

  @override
  State<ConnectionBanner> createState() => _ConnectionBannerState();
}

class _ConnectionBannerState extends State<ConnectionBanner> {
  bool _wasOffline = false;
  bool _showBack = false;
  int _sent = 0;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    widget.monitor.addListener(_onChange);
    widget.queue.addListener(_onChange);
    _evaluate();
  }

  @override
  void didUpdateWidget(covariant ConnectionBanner old) {
    super.didUpdateWidget(old);
    if (old.monitor != widget.monitor) {
      old.monitor.removeListener(_onChange);
      widget.monitor.addListener(_onChange);
    }
    if (old.queue != widget.queue) {
      old.queue.removeListener(_onChange);
      widget.queue.addListener(_onChange);
    }
  }

  @override
  void dispose() {
    widget.monitor.removeListener(_onChange);
    widget.queue.removeListener(_onChange);
    _hide?.cancel();
    super.dispose();
  }

  bool get _showOffline =>
      widget.monitor.isOffline && (widget.active || widget.queue.hasActions);

  void _onChange() {
    _evaluate();
    if (mounted) setState(() {});
  }

  void _evaluate() {
    if (_showOffline) {
      _wasOffline = true;
      _hide?.cancel();
      _showBack = false;
    } else if (_wasOffline && !widget.monitor.isOffline) {
      final settled = !widget.queue.hasActions && !widget.queue.isFlushing;
      if (settled) {
        _wasOffline = false;
        _sent = widget.queue.lastSentCount;
        _showBack = true;
        _hide?.cancel();
        _hide = (widget.timer ?? Timer.new)(widget.linger, () {
          if (mounted) setState(() => _showBack = false);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final Widget? banner = _showOffline
        ? _OfflineCard(actions: widget.queue.actions)
        : _showBack
        ? _BackOnlineCard(sent: _sent)
        : null;
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        child: banner == null
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: ArsbEntrance.banner(child: banner),
              ),
      ),
    );
  }
}

const Color _mute = Color(0xFFA9B0D6);
const Color _fill = Color(0xE6100D30);

class _BannerFrame extends StatelessWidget {
  const _BannerFrame({required this.border, required this.child});

  final Color border;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          color: _fill,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: border),
          boxShadow: const [
            BoxShadow(
              color: Color(0x66000000),
              blurRadius: 30,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: child,
      ),
    );
  }
}

class _IconTile extends StatelessWidget {
  const _IconTile({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, size: 18, color: color),
    );
  }
}

class _OfflineCard extends StatelessWidget {
  const _OfflineCard({required this.actions});

  final List<QueuedItem> actions;

  @override
  Widget build(BuildContext context) {
    final amber = ArsbSignature.thrust;
    return _BannerFrame(
      border: amber.withValues(alpha: 0.45),
      child: Column(
        key: const Key('connection-offline'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _IconTile(icon: Icons.wifi_off_rounded, color: amber),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Connection lost',
                      style: AppTypography.bodyLarge(Colors.white)
                          .copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      "Your taps are saved and will send when you're back online.",
                      style: AppTypography.bodySmall(_mute).copyWith(height: 1.45),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 10, left: 46),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (actions.isNotEmpty) _queuedChip(amber),
                _retryChip(amber),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _queuedChip(Color amber) {
    final labels = actions.map((a) => a.kind.label).join(', ');
    return _Chip(
      key: const Key('connection-queued'),
      fill: amber.withValues(alpha: 0.14),
      border: amber.withValues(alpha: 0.35),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '${actions.length}',
              style: ArsbSignature.mono(amber, size: 11.5),
            ),
            TextSpan(
              text: ' queued · $labels',
              style: AppTypography.caption(amber)
                  .copyWith(fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }

  Widget _retryChip(Color amber) => _Chip(
    border: const Color(0x21FFFFFF),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        LiveDot(color: amber, size: 6),
        const SizedBox(width: 6),
        Text('Retrying', style: AppTypography.caption(_mute)),
      ],
    ),
  );
}

class _Chip extends StatelessWidget {
  const _Chip({super.key, required this.child, required this.border, this.fill});

  final Widget child;
  final Color border;
  final Color? fill;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: border),
      ),
      child: child,
    );
  }
}

class _BackOnlineCard extends StatelessWidget {
  const _BackOnlineCard({required this.sent});

  final int sent;

  @override
  Widget build(BuildContext context) {
    const go = ArsbSignature.go;
    return _BannerFrame(
      border: go.withValues(alpha: 0.45),
      child: Row(
        key: const Key('connection-back'),
        children: [
          const _IconTile(icon: Icons.wifi_rounded, color: go),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Back online',
                  style: AppTypography.bodyLarge(Colors.white)
                      .copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    children: [
                      if (sent > 0) ...[
                        TextSpan(
                          text: '$sent',
                          style: ArsbSignature.mono(go, size: 12),
                        ),
                        TextSpan(
                          text: sent == 1
                              ? ' saved tap sent ✓ · trip is in sync'
                              : ' saved taps sent ✓ · trip is in sync',
                        ),
                      ] else
                        const TextSpan(text: 'Trip is in sync'),
                    ],
                  ),
                  style: AppTypography.bodySmall(_mute),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
