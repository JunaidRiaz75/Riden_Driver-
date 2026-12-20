import 'package:flutter/material.dart';
import 'package:riden_driver_app/services/app_update_gate.dart';
import 'package:riden_driver_app/widgets/riden_primary_button.dart';

/// Sits in the GetMaterialApp `builder`, above every route, and shows what
/// [AppUpdateGate] decided: a blocking "Update required" screen below
/// `min_supported_versions`, a dismissible "Update available" banner below
/// `latest_versions`, nothing otherwise. The app underneath stays mounted, so
/// a gate that lifts (ops lowers the minimum) leaves the driver where they
/// were.
class AppUpdateGateLayer extends StatelessWidget {
  const AppUpdateGateLayer({super.key, required this.child, this.gate});

  final Widget child;

  /// Defaults to [AppUpdateGate.I]; tests pass their own.
  final AppUpdateGate? gate;

  @override
  Widget build(BuildContext context) {
    final g = gate ?? AppUpdateGate.I;
    return ListenableBuilder(
      listenable: g,
      child: child,
      builder: (context, app) {
        final blocked = g.blocking;
        return Stack(
          fit: StackFit.expand,
          children: [
            ExcludeSemantics(
              excluding: blocked,
              child: AbsorbPointer(absorbing: blocked, child: app),
            ),
            if (!blocked && g.showBanner)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: UpdateAvailableBanner(
                  onUpdate: g.openStore,
                  onDismiss: g.dismissBanner,
                ),
              ),
            if (blocked)
              Positioned.fill(child: UpdateRequiredScreen(onUpdate: g.openStore)),
          ],
        );
      },
    );
  }
}

/// Full screen, not dismissible: this build is below the server's minimum.
class UpdateRequiredScreen extends StatelessWidget {
  const UpdateRequiredScreen({super.key, required this.onUpdate});

  final VoidCallback onUpdate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: theme.scaffoldBackgroundColor,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 88,
                          height: 88,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              colors: [Color(0xFF5B7CFA), Color(0xFF3A2DB5)],
                            ),
                          ),
                          child: const Icon(Icons.system_update_rounded,
                              size: 44, color: Colors.white),
                        ),
                        const SizedBox(height: 24),
                        Semantics(
                          header: true,
                          child: Text(
                            'Update required',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'This version of Riden Driver is no longer '
                          'supported. Update the app to keep driving.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurface.withValues(alpha: 0.7),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              RidenPrimaryButton(text: 'Update now', onTap: onUpdate),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dismissible strip at the top: a newer build is in the store.
class UpdateAvailableBanner extends StatelessWidget {
  const UpdateAvailableBanner({
    super.key,
    required this.onUpdate,
    required this.onDismiss,
  });

  final VoidCallback onUpdate;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Material(
          color: theme.cardColor,
          elevation: 6,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
            child: Row(
              children: [
                const Icon(Icons.system_update_rounded, color: Color(0xFF5B7CFA)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'A new version of Riden Driver is available.',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: scheme.onSurface),
                  ),
                ),
                TextButton(onPressed: onUpdate, child: const Text('Update')),
                // No tooltip: this sits above the Navigator, where there is
                // no Overlay for one.
                Semantics(
                  button: true,
                  label: 'Dismiss',
                  child: IconButton(
                    onPressed: onDismiss,
                    icon: Icon(Icons.close_rounded,
                        size: 20,
                        color: scheme.onSurface.withValues(alpha: 0.7)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
