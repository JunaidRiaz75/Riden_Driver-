import 'package:flutter/material.dart';
import 'package:riden_driver_app/services/smart_routing.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';

/// The two-option route preview (Phase K Item 5), shown at the start of a
/// leg only when the fastest route needs a U-turn:
///
///   Fastest · U-turn required        12 min
///   Avoid U-turn · +2 min            14 min
///
/// One tap picks a route. The highlighted one (the driver's last choice
/// this session, else Fastest) starts by itself when the bar runs out, so a
/// driver who is already moving never has to touch the phone.
class RouteChoiceCard extends StatelessWidget {
  const RouteChoiceCard({
    super.key,
    required this.prompt,
    required this.onChoose,
    this.timeout = const Duration(seconds: 10),
  });

  final RouteChoicePrompt prompt;
  final ValueChanged<RouteOption> onChoose;
  final Duration timeout;

  static String _minutes(double seconds) {
    final m = (seconds / 60).round();
    return m < 1 ? '<1 min' : '$m min';
  }

  @override
  Widget build(BuildContext context) {
    final o = prompt.options;
    return Semantics(
      container: true,
      liveRegion: true,
      label: 'Choose a route',
      child: Material(
        key: const Key('route-choice-card'),
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF231E5C), Color(0xFF100D30)],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: RidenColors.primaryBlue.withValues(alpha: 0.55),
            ),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x59000000),
                  blurRadius: 12,
                  offset: Offset(0, 4)),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.alt_route_rounded,
                      color: RidenColors.accentCyan, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Choose your route',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.label(Colors.white),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _OptionTile(
                key: const Key('route-choice-fastest'),
                icon: Icons.u_turn_left_rounded,
                title: RouteChoicePrompt.fastestTitle,
                trailing: _minutes(o.fastest.durationS),
                selected: prompt.selected == RouteOption.fastest,
                onTap: () => onChoose(RouteOption.fastest),
              ),
              const SizedBox(height: 8),
              _OptionTile(
                key: const Key('route-choice-avoid'),
                icon: Icons.turn_right_rounded,
                title: prompt.avoidTitle,
                trailing: _minutes(o.avoid?.durationS ?? o.fastest.durationS),
                selected: prompt.selected == RouteOption.avoidUturn,
                onTap: () => onChoose(RouteOption.avoidUturn),
              ),
              const SizedBox(height: 10),
              // The highlighted route starts when this runs out.
              TweenAnimationBuilder<double>(
                key: ValueKey(prompt.legKey),
                tween: Tween(begin: 1, end: 0),
                duration: timeout,
                builder: (context, v, _) => ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: v,
                    minHeight: 3,
                    backgroundColor: Colors.white.withValues(alpha: 0.08),
                    valueColor: const AlwaysStoppedAnimation(
                        RidenColors.accentCyan),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'The highlighted route starts on its own.',
                maxLines: 2,
                style: AppTypography.caption(RidenColors.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    super.key,
    required this.icon,
    required this.title,
    required this.trailing,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String trailing;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '$title, $trailing',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            // The app's double-shade button when highlighted; glass otherwise.
            gradient: selected
                ? const LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [Color(0xFF5B7CFA), Color(0xFF3A2DB5)],
                  )
                : null,
            color: selected ? null : RidenColors.glassSurface,
            border: Border.all(
              color: selected
                  ? Colors.white.withValues(alpha: 0.35)
                  : RidenColors.glassBorder,
            ),
          ),
          child: Row(
            children: [
              Icon(icon,
                  color: selected ? Colors.white : RidenColors.textSecondary,
                  size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.label(Colors.white),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                trailing,
                style: AppTypography.caption(
                    selected ? Colors.white : RidenColors.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
