import 'package:flutter/material.dart';
import 'package:riden_driver_app/services/arsb_card_queue.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_entrance.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_signature_card.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_tokens.dart';

/// Draws the [ArsbCardQueue]'s front card on top of the Home screen: one card,
/// the others waiting behind it as stacked edges with a "+N waiting" hint
/// (design preview, screen 08).
///
/// Put it in the Home [Stack] as a sibling of the screen's overlays. It takes
/// no space and no touches except on the card itself.
///
/// A ride-request card is the one exception: Home keeps drawing the request
/// card exactly as before, so for a request at the front the host only adds the
/// small "+N waiting" hint.
class ArsbCardQueueHost extends StatelessWidget {
  const ArsbCardQueueHost({
    super.key,
    required this.queue,
    this.dockBottom = 104,
  });

  final ArsbCardQueue queue;

  /// Distance of the default (dock) placement from the bottom edge: above the
  /// bottom action bar.
  final double dockBottom;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: ListenableBuilder(
        listenable: queue,
        builder: (context, _) {
          final card = queue.front;
          if (card == null) return const SizedBox.shrink();
          final waiting = queue.waitingCount;
          if (card.kind == ArsbCardKind.request) {
            return _RequestWaitingHint(waiting: waiting);
          }
          return LayoutBuilder(
            builder: (context, box) => Padding(
              padding: EdgeInsets.only(
                left: 12,
                right: 12,
                bottom: _bottomFor(context, card, box.maxHeight),
              ),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: _FrontCard(
                  key: ValueKey<String>('arsb-queue-${card.id}'),
                  card: card,
                  waiting: waiting,
                  onSwiped: () => queue.dismiss(card.id),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  double _bottomFor(BuildContext context, ArsbCard card, double height) {
    switch (card.placement) {
      case ArsbCardPlacement.dock:
        return dockBottom;
      case ArsbCardPlacement.aboveSheet:
        // The ride sheets rest at 24 % of the screen when collapsed.
        return height * 0.24 + 12;
      case ArsbCardPlacement.bottom:
        return 12 + MediaQuery.paddingOf(context).bottom;
    }
  }
}

/// "+N waiting" beside a ride request that has other cards queued behind it.
class _RequestWaitingHint extends StatelessWidget {
  const _RequestWaitingHint({required this.waiting});

  final int waiting;

  @override
  Widget build(BuildContext context) {
    if (waiting <= 0) return const SizedBox.shrink();
    return Stack(
      children: [
        Positioned(
          top: MediaQuery.paddingOf(context).top + 24,
          left: 20,
          child: IgnorePointer(
            child: Container(
              key: const Key('arsb-waiting-hint'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: ArsbSignature.panel,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: ArsbSignature.panelBorder),
              ),
              child: Text(
                '+$waiting waiting',
                style: ArsbSignature.mono(const Color(0xFFA9B0D6), size: 11),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FrontCard extends StatelessWidget {
  const _FrontCard({
    super.key,
    required this.card,
    required this.waiting,
    required this.onSwiped,
  });

  final ArsbCard card;
  final int waiting;
  final VoidCallback onSwiped;

  @override
  Widget build(BuildContext context) {
    Widget body = Stack(
      clipBehavior: Clip.none,
      children: [
        if (waiting >= 2) _ghost(scale: 0.88, dy: 16, opacity: 0.55),
        if (waiting >= 1) _ghost(scale: 0.94, dy: 8, opacity: 0.8),
        _framed(context),
      ],
    );
    if (card.swipeDismissible) {
      body = Dismissible(
        key: ValueKey<String>('dismiss-${card.id}'),
        direction: DismissDirection.horizontal,
        onDismissed: (_) => onSwiped(),
        child: body,
      );
    }
    // A live region: a screen reader announces the card when it appears.
    return Semantics(
      container: true,
      liveRegion: true,
      child: ArsbEntrance(child: body),
    );
  }

  Widget _ghost({
    required double scale,
    required double dy,
    required double opacity,
  }) {
    return Positioned.fill(
      child: Transform.translate(
        offset: Offset(0, dy),
        child: Transform.scale(
          scale: scale,
          alignment: Alignment.bottomCenter,
          child: Opacity(
            opacity: opacity,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFF1E1A4D),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: ArsbSignature.panelBorder),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _framed(BuildContext context) {
    if (card.frameless && card.builder != null) {
      return Builder(builder: card.builder!);
    }
    final alert = card.kind == ArsbCardKind.anomaly;
    return ArsbSignatureCard(
      borderColor: alert ? ArsbSignature.alert.withValues(alpha: 0.45) : null,
      child: card.builder != null
          ? _WithWaiting(
              waiting: waiting,
              eyebrow: card.eyebrow,
              child: Builder(builder: card.builder!),
            )
          : _GenericBody(card: card, waiting: waiting),
    );
  }
}

/// A custom body under the standard eyebrow row.
class _WithWaiting extends StatelessWidget {
  const _WithWaiting({
    required this.waiting,
    required this.eyebrow,
    required this.child,
  });

  final int waiting;
  final String eyebrow;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _EyebrowRow(label: eyebrow, waiting: waiting),
        const SizedBox(height: 8),
        child,
      ],
    );
  }
}

class _EyebrowRow extends StatelessWidget {
  const _EyebrowRow({required this.label, required this.waiting});

  final String label;
  final int waiting;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(child: Align(alignment: Alignment.centerLeft, child: ArsbEyebrow(label))),
        if (waiting > 0)
          Text(
            '+$waiting waiting',
            key: const Key('arsb-waiting-count'),
            style: ArsbSignature.mono(const Color(0xFFA9B0D6), size: 10.5),
          ),
      ],
    );
  }
}

class _GenericBody extends StatelessWidget {
  const _GenericBody({required this.card, required this.waiting});

  final ArsbCard card;
  final int waiting;

  static const Color _mute = Color(0xFFA9B0D6);

  @override
  Widget build(BuildContext context) {
    final reduced = ArsbMotion.reduced(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _EyebrowRow(label: card.eyebrow, waiting: waiting),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (_leading() case final Widget leading) ...[
              leading,
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    card.title,
                    style: AppTypography.bodyLarge(Colors.white)
                        .copyWith(fontWeight: FontWeight.w600),
                  ),
                  if (card.body.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(card.body, style: AppTypography.bodySmall(_mute)),
                  ],
                ],
              ),
            ),
            if (card.money != null)
              Text(
                card.money!,
                key: const Key('arsb-card-money'),
                style: ArsbSignature.mono(RidenColors.moneyOrange, size: 22),
              ),
          ],
        ),
        if (card.actions.isNotEmpty) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              for (var i = 0; i < card.actions.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  flex: card.actions[i].primary ? 14 : 10,
                  child: _ActionButton(
                    action: card.actions[i],
                    animate: !reduced,
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }

  Widget? _leading() {
    switch (card.kind) {
      case ArsbCardKind.anomaly:
        return _tile(Icons.shield_outlined, ArsbSignature.alert);
      case ArsbCardKind.thrust:
        final badge = card.badge;
        if (badge == null) return _tile(Icons.bolt_rounded, ArsbSignature.thrust);
        return Container(
          key: const Key('arsb-card-badge'),
          width: 48,
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: ArsbSignature.thrust, width: 3),
          ),
          child: Text(
            badge,
            style: ArsbSignature.mono(ArsbSignature.thrust, size: 14),
          ),
        );
      default:
        return null;
    }
  }

  Widget _tile(IconData icon, Color color) => Container(
    width: 38,
    height: 38,
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.15),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Icon(icon, color: color, size: 20),
  );
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.action, required this.animate});

  final ArsbCardAction action;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final fill = !action.primary
        ? null
        : action.destructive
        ? ArsbSignature.alert
        : RidenColors.primaryBlue;
    return Semantics(
      button: true,
      label: action.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: action.onPressed,
        child: Container(
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(22),
            border: fill == null
                ? Border.all(color: Colors.white.withValues(alpha: 0.2))
                : null,
          ),
          child: Text(
            action.label,
            style: AppTypography.label(Colors.white)
                .copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}
