import 'package:flutter/material.dart';
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/controllers/ai_status_controller.dart';
import 'package:riden_driver_app/controllers/document_expiry_banner_controller.dart';
import 'package:riden_driver_app/controllers/earnings_forecast_row_controller.dart';
import 'package:riden_driver_app/controllers/liveness_flow_controller.dart';
import 'package:riden_driver_app/controllers/matching_hints_controller.dart';
import 'package:riden_driver_app/dev/arsb_gallery_fakes.dart';
import 'package:riden_driver_app/models/ai_supervision_status.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/driver_document_status.dart';
import 'package:riden_driver_app/models/liveness_result.dart';
import 'package:riden_driver_app/models/matching_hint.dart';
import 'package:riden_driver_app/services/arsb_store.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/ai_status_pill.dart';
import 'package:riden_driver_app/widgets/arsb/arsb.dart';
import 'package:riden_driver_app/widgets/document_expiry_banner.dart';
import 'package:riden_driver_app/widgets/earnings_forecast_row.dart';
import 'package:riden_driver_app/widgets/liveness_feedback.dart';
import 'package:riden_driver_app/widgets/matching_hints_overlay.dart';
import 'package:riden_driver_app/widgets/otp_pin_input.dart';
import 'package:riden_driver_app/widgets/request_card.dart';
import 'package:riden_driver_app/widgets/risk_challenge.dart';

/// Every ARSB UI widget in every state, on fake data, so the designs can be
/// looked at without a backend. Debug / profile builds only - see
/// `arsb_gallery_main.dart`. Nothing here is used by the app itself.
class ArsbUiGallery extends StatelessWidget {
  const ArsbUiGallery({super.key});

  /// Light / dark / system, switchable from the app bar.
  static final ValueNotifier<ThemeMode> themeMode = ValueNotifier(
    ThemeMode.system,
  );

  /// The gallery shows every feature, so it switches every flag on (the real
  /// app keeps them all off). Debug / profile builds only.
  static void enableAllFlags() {
    ArsbUiFlags.aiStatusIndicator = true;
    ArsbUiFlags.livenessFeedback = true;
    ArsbUiFlags.documentExpiryBanner = true;
    ArsbUiFlags.riskChallenge = true;
    ArsbUiFlags.earningsForecastRow = true;
    ArsbUiFlags.matchingHints = true;
  }

  /// One entry per ARSB item; each builds its own demo section.
  static final List<GallerySection> sections = [
    GallerySection('Shared UI kit', (c) => const _KitDemo()),
    GallerySection('D-1 AI status pill', (c) => const _AiStatusDemo()),
    GallerySection('D-2 Voice liveness feedback', (c) => const _LivenessDemo()),
    GallerySection('D-3 Document expiry banners', (c) => const _DocBannerDemo()),
    GallerySection('D-4 Risk challenge', (c) => const _RiskDemo()),
    GallerySection('D-5 Earnings forecast row', (c) => const _ForecastDemo()),
    GallerySection('D-6 Matching hints', (c) => const _HintsDemo()),
  ];

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text('ARSB UI gallery', style: AppTypography.h3(p.onSurface)),
        actions: [
          ValueListenableBuilder<ThemeMode>(
            valueListenable: themeMode,
            builder: (context, mode, _) => SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: ThemeMode.light, icon: Icon(Icons.light_mode_outlined)),
                ButtonSegment(value: ThemeMode.system, icon: Icon(Icons.brightness_auto_outlined)),
                ButtonSegment(value: ThemeMode.dark, icon: Icon(Icons.dark_mode_outlined)),
              ],
              selected: {mode},
              onSelectionChanged: (s) => themeMode.value = s.first,
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      // Everything is built up front (a handful of demos), so nothing depends
      // on scroll position and tests can see every section.
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 48),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final s in sections) ...[
              Padding(
                padding: const EdgeInsets.only(top: 24, bottom: 8),
                child: Text(s.title, style: AppTypography.h2(p.onSurface)),
              ),
              s.builder(context),
            ],
          ],
        ),
      ),
    );
  }
}

class GallerySection {
  const GallerySection(this.title, this.builder);

  final String title;
  final Widget Function(BuildContext context) builder;
}

/// A labelled frame around one demo.
class GalleryFrame extends StatelessWidget {
  const GalleryFrame({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(label, style: AppTypography.caption(p.onSurfaceVariant)),
          ),
          child,
        ],
      ),
    );
  }
}

class _KitDemo extends StatefulWidget {
  const _KitDemo();

  @override
  State<_KitDemo> createState() => _KitDemoState();
}

class _KitDemoState extends State<_KitDemo> {
  int _seconds = 90;
  int _replay = 0;

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GalleryFrame(
          label: 'CountdownRing (tap to tick down 10 s)',
          child: GestureDetector(
            onTap: () => setState(() => _seconds = _seconds <= 10 ? 90 : _seconds - 10),
            child: Row(
              children: [
                CountdownRing(secondsRemaining: _seconds, totalSeconds: 90),
                const SizedBox(width: 16),
                CountdownRing(
                  secondsRemaining: _seconds ~/ 3,
                  totalSeconds: 30,
                  size: 56,
                  strokeWidth: 4,
                  color: p.warning,
                ),
              ],
            ),
          ),
        ),
        GalleryFrame(
          label: 'SuccessTick (tap to replay)',
          child: GestureDetector(
            onTap: () => setState(() => _replay++),
            child: SuccessTick(key: ValueKey(_replay), holdAtEnd: true, haptic: false),
          ),
        ),
        GalleryFrame(
          label: 'AccentBanner: amber, red, info',
          child: Column(
            spacing: 4,
            children: [
              AccentBanner(
                accent: p.warning,
                icon: Icons.warning_amber_rounded,
                animate: false,
                child: Text('A warning banner', style: ArsbType.bodyMedium(p.onSurface)),
              ),
              AccentBanner(
                accent: p.error,
                icon: Icons.error_rounded,
                animate: false,
                child: Text('An error banner', style: ArsbType.bodyMedium(p.onSurface)),
              ),
              AccentBanner(
                accent: p.info,
                icon: Icons.info_outline_rounded,
                animate: false,
                child: Text('An info banner', style: ArsbType.bodyMedium(p.onSurface)),
              ),
            ],
          ),
        ),
        GalleryFrame(
          label: 'ArsbButton tones (the last one carries the press weight)',
          child: Column(
            spacing: 8,
            children: [
              ArsbButton(label: 'Primary', onPressed: () {}),
              ArsbButton(label: 'Success', tone: ArsbTone.success, onPressed: () {}),
              ArsbButton(label: 'Warning', tone: ArsbTone.warning, onPressed: () {}),
              ArsbButton(label: 'Loading', loading: true, onPressed: () {}),
              const ArsbButton(label: 'Disabled', onPressed: null),
              ArsbButton(
                label: 'I need help',
                tone: ArsbTone.error,
                highStakes: true,
                onPressed: () {},
              ),
            ],
          ),
        ),
        GalleryFrame(
          label: 'Shimmer skeleton',
          child: const ArsbShimmer(
            child: Row(
              children: [
                ArsbSkeletonBox(width: 40, height: 40, radius: 20),
                SizedBox(width: 12),
                Expanded(child: ArsbSkeletonBox(height: 16)),
              ],
            ),
          ),
        ),
        GalleryFrame(
          label: 'ArsbSheet',
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ArsbButton(
                label: 'Dismissible',
                expand: false,
                onPressed: () => showArsbSheet<void>(
                  context: context,
                  builder: (_) => Text('A dismissible sheet.', style: ArsbType.bodyMedium(p.onSurface)),
                ),
              ),
              ArsbButton(
                label: 'Not dismissible',
                expand: false,
                tone: ArsbTone.warning,
                onPressed: () => showArsbSheet<void>(
                  context: context,
                  dismissible: false,
                  accent: p.warning,
                  builder: (sheet) => Column(
                    children: [
                      Text('Not dismissible', style: ArsbType.titleMedium(p.onSurface)),
                      const SizedBox(height: 12),
                      ArsbButton(label: 'Close', onPressed: () => Navigator.of(sheet).pop()),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AiStatusDemo extends StatelessWidget {
  const _AiStatusDemo();

  @override
  Widget build(BuildContext context) {
    AiStatusController make(AiSupervisionState? s) => AiStatusController(
      repository: FixedAiStatusRepository(s == null ? null : AiSupervisionStatus(s)),
      store: MemoryArsbStore(),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GalleryFrame(
          label: 'AI Active (tap the pill for the sheet)',
          child: MapBackdrop(
            child: Center(child: AiStatusPill(controller: make(AiSupervisionState.active))),
          ),
        ),
        GalleryFrame(
          label: 'Manual Mode',
          child: MapBackdrop(
            child: Center(child: AiStatusPill(controller: make(AiSupervisionState.manual))),
          ),
        ),
        GalleryFrame(
          label: 'Unknown (a failed or forbidden read): nothing is drawn',
          child: MapBackdrop(
            height: 72,
            child: Center(child: AiStatusPill(controller: make(null))),
          ),
        ),
      ],
    );
  }
}

class _LivenessDemo extends StatefulWidget {
  const _LivenessDemo();

  @override
  State<_LivenessDemo> createState() => _LivenessDemoState();
}

class _LivenessDemoState extends State<_LivenessDemo> {
  late LivenessFlowController _flow;
  String _log = 'Pick a verdict from the check-in.';

  @override
  void initState() {
    super.initState();
    _flow = _make();
  }

  LivenessFlowController _make() => LivenessFlowController(
    onVerified: () => setState(() => _log = 'Flow continues (verified).'),
    onRetryRequested: () => setState(() => _log = 'Recorder re-opened (attempt ${_flow.attempt.value}).'),
    onEscalate: () => setState(() => _log = 'Navigated to the escalation screen.'),
  );

  void _restart() {
    _flow.reset();
    setState(() => _log = 'Pick a verdict from the check-in.');
  }

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GalleryFrame(
          label: 'A stand-in for the check-in screen, wrapped in LivenessFeedbackHost',
          child: SizedBox(
            height: 320,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: LivenessFeedbackHost(
                controller: _flow,
                child: MapBackdrop(
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.mic_rounded, size: 48, color: p.primary),
                        const SizedBox(height: 8),
                        Text('Say: maple', style: ArsbType.titleMedium(p.onSurface)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ArsbButton(
              label: 'pass',
              expand: false,
              tone: ArsbTone.success,
              onPressed: () => _flow.submit(const LivenessResult(LivenessVerdict.pass)),
            ),
            ArsbButton(
              label: 'retry',
              expand: false,
              tone: ArsbTone.warning,
              onPressed: () => _flow.submit(
                const LivenessResult(
                  LivenessVerdict.retry,
                  reason: 'Too much background noise - find a quieter spot',
                ),
              ),
            ),
            ArsbButton(
              label: 'fail',
              expand: false,
              tone: ArsbTone.error,
              onPressed: () => _flow.submit(const LivenessResult(LivenessVerdict.fail)),
            ),
            ArsbButton(label: 'restart', expand: false, onPressed: _restart),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(_log, style: ArsbType.bodySmall(p.onSurfaceVariant)),
        ),
      ],
    );
  }
}

class _DocBannerDemo extends StatelessWidget {
  const _DocBannerDemo();

  @override
  Widget build(BuildContext context) {
    Widget scenario(String label, List<int> days, {List<String>? names}) {
      final docs = [
        for (var i = 0; i < days.length; i++)
          fakeDocument(
            'doc_$i',
            names != null ? names[i] : ['Driver licence', 'Vehicle insurance', 'Vehicle registration'][i % 3],
            days[i],
          ),
      ];
      return GalleryFrame(
        label: label,
        child: MapBackdrop(child: _BannerStack(docs: docs)),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        scenario('Amber, 12 days: dismissible (the x)', [12]),
        scenario('Red, 3 days: no dismiss', [3]),
        scenario('Expired', [-2], names: ['Vehicle insurance']),
        scenario('Three due: the two most urgent, stacked 4 dp apart', [25, 3, 12]),
        scenario('Nothing within 30 days: nothing in the tree', [90]),
      ],
    );
  }
}

class _BannerStack extends StatefulWidget {
  const _BannerStack({required this.docs});

  final List<DriverDocumentStatus> docs;

  @override
  State<_BannerStack> createState() => _BannerStackState();
}

class _BannerStackState extends State<_BannerStack> {
  late final DocumentExpiryBannerController _controller;
  String _tapped = '';

  @override
  void initState() {
    super.initState();
    _controller = DocumentExpiryBannerController(
      repository: FixedDocumentStatusRepository(widget.docs),
      store: MemoryArsbStore(),
      ownerId: () => '',
    )..check();
  }

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DocumentExpiryBanners(
          controller: _controller,
          onOpen: (s) => setState(() => _tapped = 'Opens the upload for "${s.displayLabel}".'),
        ),
        if (_tapped.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(_tapped, style: ArsbType.bodySmall(p.onSurfaceVariant)),
          ),
      ],
    );
  }
}

class _RiskDemo extends StatefulWidget {
  const _RiskDemo();

  @override
  State<_RiskDemo> createState() => _RiskDemoState();
}

class _RiskDemoState extends State<_RiskDemo> {
  String _value = '';
  int _shake = 0;

  BookingModel _booking(String action) => BookingModel.fromJson({
    'id': 'demo-ride',
    'pickup_address': '1055 Canada Pl, Vancouver',
    'dropoff_address': 'YVR Airport, Richmond',
    'estimated_distance_km': 14.2,
    'estimated_duration_min': 21,
    'risk_action': action,
    'risk_reason': 'Unusual pickup pattern - confirm the passenger code',
  });

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GalleryFrame(
          label: 'The interstitial: a full screen before the offer card. The code is 1234.',
          child: ArsbButton(
            label: 'Open the challenge',
            expand: false,
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => _ChallengePage(booking: _booking('challenge')),
              ),
            ),
          ),
        ),
        GalleryFrame(
          label: 'OTP pin input (type; "shake" simulates a wrong code)',
          child: Column(
            children: [
              OtpPinInput(
                value: _value,
                autofocus: false,
                shakeTrigger: _shake,
                onChanged: (v) => setState(() => _value = v),
              ),
              ArsbButton(
                label: 'shake (a wrong code)',
                expand: false,
                onPressed: () => setState(() {
                  _shake++;
                  _value = '';
                }),
              ),
            ],
          ),
        ),
        GalleryFrame(
          label: 'A flagged offer: the amber dot top right (long-press it)',
          child: RequestCard(remainingSeconds: 8, progress: 0.8, booking: _booking('flag')),
        ),
        GalleryFrame(
          label: 'allow / block / no risk: the offer card is unchanged',
          child: Text(
            'No dot, no screen.',
            style: ArsbType.bodySmall(p.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

class _ChallengePage extends StatelessWidget {
  const _ChallengePage({required this.booking});

  final BookingModel booking;

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    return RiskChallengeGate(
      rideId: 'demo-ride',
      risk: booking.risk,
      repository: DemoRiskChallengeRepository(),
      onDeclined: (reason) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Offer declined: ${reason.name}')),
        );
      },
      child: Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.check_circle_rounded, size: 64, color: p.success),
              const SizedBox(height: 12),
              Text('Verified - the offer card shows here', style: ArsbType.titleMedium(p.onSurface)),
            ],
          ),
        ),
      ),
    );
  }
}

class _ForecastDemo extends StatelessWidget {
  const _ForecastDemo();

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    Widget card(String label, EarningsForecastRowController c, {bool hidden = false}) => GalleryFrame(
      label: label,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        decoration: BoxDecoration(
          color: p.sheet,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: p.outline),
        ),
        child: EarningsForecastRow(controller: c, amountsHidden: () => hidden),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        card('Data (CAD, the response\'s currency); tap (i)', fakeForecastRow(json: fakeForecastJson('CAD', 420.2, 579.4))),
        card('Another currency (EUR): never a hard-coded symbol', fakeForecastRow(json: fakeForecastJson('EUR', 1190, 1310))),
        card('Amounts hidden (the app\'s privacy toggle)', fakeForecastRow(json: fakeForecastJson('CAD', 420.2, 579.4)), hidden: true),
        card('Loading: a shimmer row of the same height', fakeForecastRow(never: true)),
        GalleryFrame(
          label: 'No forecast (404 / error / too little history): the row is not in the tree',
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            decoration: BoxDecoration(
              color: p.sheet,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: p.outline),
            ),
            child: Column(
              children: [
                Text('Weekly Earning  \u2022\u2022\u2022\u2022', style: ArsbType.bodySmall(p.onSurfaceVariant)),
                EarningsForecastRow(controller: fakeForecastRow(), amountsHidden: () => false),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _HintsDemo extends StatefulWidget {
  const _HintsDemo();

  @override
  State<_HintsDemo> createState() => _HintsDemoState();
}

class _HintsDemoState extends State<_HintsDemo> {
  final ManualMatchingHintsRepository _repo = ManualMatchingHintsRepository();
  late final MatchingHintsController _controller;
  int _n = 0;

  static const _messages = [
    ('Busy near Kitsilano - about 12 min to a ride', 'Kitsilano'),
    ('Demand is building downtown for the next 20 minutes', 'Downtown'),
    ('Long airport queue right now - expect a 40 minute wait', 'YVR'),
    ('Quieter than usual here - try moving toward Main St', 'Mount Pleasant'),
  ];

  @override
  void initState() {
    super.initState();
    // Two hints are already there when the section opens.
    _repo.hints = [
      for (var i = 0; i < 2; i++)
        MatchingHint(
          id: 'demo-${_n++}',
          message: _messages[i].$1,
          zoneLabel: _messages[i].$2,
          severity: i == 1 ? MatchingHintSeverity.warning : MatchingHintSeverity.info,
        ),
    ];
    _controller = MatchingHintsController(repository: _repo)..onInit();
  }

  @override
  void dispose() {
    _controller.onClose();
    super.dispose();
  }

  Future<void> _add({required bool warning}) async {
    final m = _messages[_n % _messages.length];
    _repo.hints = [
      ..._repo.hints,
      MatchingHint(
        id: 'demo-${_n++}',
        message: m.$1,
        zoneLabel: m.$2,
        severity: warning ? MatchingHintSeverity.warning : MatchingHintSeverity.info,
      ),
    ];
    await _controller.poll();
  }

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ArsbButton(label: 'add info hint', expand: false, onPressed: () => _add(warning: false)),
            ArsbButton(
              label: 'add warning hint',
              expand: false,
              tone: ArsbTone.warning,
              onPressed: () => _add(warning: true),
            ),
            ArsbButton(
              label: 'server clears them',
              expand: false,
              onPressed: () {
                _repo.hints = [];
                _controller.poll();
              },
            ),
            ArsbButton(
              label: 'an offer arrives / ends',
              expand: false,
              tone: ArsbTone.error,
              onPressed: () => _controller.booking.value =
                  _controller.booking.value == null ? BookingModel.fromJson({'id': 'demo'}) : null,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'At most three cards; a fourth pushes the oldest out. An offer clears them at once.',
          style: ArsbType.bodySmall(p.onSurfaceVariant),
        ),
        const SizedBox(height: 8),
        MapBackdrop(
          height: 360,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: MatchingHintsOverlay(controller: _controller),
          ),
        ),
      ],
    );
  }
}
