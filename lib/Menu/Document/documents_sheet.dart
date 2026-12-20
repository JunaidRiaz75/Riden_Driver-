import 'dart:async';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'dart:convert';
import 'package:get/get.dart';
import 'package:flutter/material.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/utils/authed_http.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/glass_container.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/widgets/swipe_down_dismissible.dart';
import 'package:riden_driver_app/Registration/document_guideline_sheet.dart';
import 'package:riden_driver_app/Registration/document_pages_sheet.dart';
import 'package:riden_driver_app/Menu/Document/document_checklist.dart';
import 'package:riden_driver_app/Menu/Document/onboarding_document_card.dart';
import 'package:riden_driver_app/models/onboarding_checklist.dart';
import 'package:riden_driver_app/services/document_check_service.dart';
import 'package:riden_driver_app/services/driver_activation_service.dart';

class DocumentsSheet extends StatefulWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  final VoidCallback onActionPressed;
  final String currentActionText;

  /// When set (a tap on an expiring-document banner), the upload for this
  /// document starts as soon as the list has loaded. [focusVehicleId] picks a
  /// vehicle's document rather than the driver's own.
  final String? focusDocumentKey;
  final String? focusVehicleId;

  /// False (a review push): scroll to and highlight the document's card
  /// instead of starting its upload.
  final bool focusStartsUpload;

  /// Opens the Approval status screen from the onboarding strip.
  final VoidCallback? onViewStatus;

  const DocumentsSheet({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.onActionPressed,
    required this.currentActionText,
    this.focusDocumentKey,
    this.focusVehicleId,
    this.focusStartsUpload = true,
    this.onViewStatus,
  });

  @override
  State<DocumentsSheet> createState() => _DocumentsSheetState();
}

class _DocumentsSheetState extends State<DocumentsSheet> {
  bool _loading = true;
  // True when the requirements or checklist call failed, so an empty list means
  // "couldn't load" rather than "nothing uploaded".
  bool _loadFailed = false;
  // True when the checklist loaded but the server says the account has no
  // market yet, so there is nothing to retry.
  bool _marketUnassigned = false;
  List<Map<String, dynamic>> _documents = [];
  // One section per registered vehicle: {'vehicle': {...}, 'documents': [...]}
  List<Map<String, dynamic>> _vehicleSections = [];
  // Captured once: Home passes the banner's target on the first build only.
  // (Assigned in initState: a lazy initializer would read whatever the
  // widget says by the time the list has loaded.)
  late final String? _focusKey;
  late final String? _focusVehicleId;
  late final bool _focusStartsUpload;
  bool _focusHandled = false;
  final GlobalKey<SwipeDownDismissibleState> _dismissKey =
      GlobalKey<SwipeDownDismissibleState>();

  /// The card a push pointed at, highlighted for a few seconds.
  String? _highlightCard;
  Timer? _highlightTimer;
  final Map<String, GlobalKey> _cardKeys = {};

  /// Re-reads the checklist just before the signed thumbnail links expire.
  Timer? _linksTimer;
  DateTime? _lastLoadAt;
  bool _loadInFlight = false;

  @override
  void initState() {
    super.initState();
    _focusKey = widget.focusDocumentKey;
    _focusVehicleId = widget.focusVehicleId;
    _focusStartsUpload = widget.focusStartsUpload;
    DocumentChecklistSignal.changes.addListener(_onChecklistChanged);
    _load();
  }

  @override
  void dispose() {
    DocumentChecklistSignal.changes.removeListener(_onChecklistChanged);
    _highlightTimer?.cancel();
    _linksTimer?.cancel();
    super.dispose();
  }

  /// A review push (or an upload elsewhere) changed the checklist.
  void _onChecklistChanged() {
    if (mounted) _load();
  }

  /// A thumbnail failed (its signed link expired → 403): fetch fresh links,
  /// at most once every 20 s so a file that is really gone can't loop.
  void _onThumbnailError() {
    if (!mounted || _loadInFlight) return;
    final last = _lastLoadAt;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 20)) {
      return;
    }
    _load();
  }

  void _scheduleLinksRefresh() {
    _linksTimer?.cancel();
    final items = [
      ...OnboardingChecklist.items(_documents),
      for (final section in _vehicleSections)
        ...OnboardingChecklist.items(
            (section['documents'] as List).cast<Map<String, dynamic>>()),
    ];
    final exp = OnboardingChecklist.linksExpireAt(items);
    if (exp == null) return;
    var wait =
        exp.difference(DateTime.now().toUtc()) - const Duration(seconds: 30);
    if (wait < const Duration(seconds: 20)) wait = const Duration(seconds: 20);
    _linksTimer = Timer(wait, () {
      if (mounted) _load();
    });
  }

  /// Starts the upload for the document a banner pointed at, once — or, for
  /// a review push, scrolls to its card and highlights it.
  void _startFocusedUpload() {
    final key = _focusKey;
    if (key == null || _focusHandled || !mounted) return;
    _focusHandled = true;
    Map<String, dynamic>? target;
    if (_focusVehicleId != null) {
      for (final section in _vehicleSections) {
        for (final d in (section['documents'] as List).cast<Map<String, dynamic>>()) {
          if (d['key'] == key && d['_vehicle_id'] == _focusVehicleId) target = d;
        }
      }
    } else {
      for (final d in _documents) {
        if (d['key'] == key) target = d;
      }
    }
    if (target == null) return;
    // A submitted document or one Riden says this driver doesn't need is
    // read-only: point at its card, never start another upload.
    if (_focusStartsUpload &&
        OnboardingItem.fromRow(target).canUpload(DateTime.now())) {
      _startUpload(target);
      return;
    }
    _highlight(key, _focusVehicleId);
  }

  void _highlight(String key, String? vehicleId) {
    final String group;
    if (vehicleId != null) {
      group = key;
    } else {
      group = OnboardingChecklist.cards(_documents)
              .where((c) => c.contains(key))
              .firstOrNull
              ?.groupKey ??
          key;
    }
    final id = _cardId(group, vehicleId);
    setState(() => _highlightCard = id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _cardKeys[id]?.currentContext;
      if (ctx != null && ctx.mounted) {
        Scrollable.ensureVisible(ctx,
            duration: const Duration(milliseconds: 300), alignment: 0.2);
      }
    });
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _highlightCard = null);
    });
  }

  static String _cardId(String group, String? vehicleId) =>
      vehicleId == null ? 'driver:$group' : 'vehicle:$vehicleId:$group';

  /// The driver's documents come straight from the checklist endpoint,
  /// which the server scopes to the market on the driver's profile — the
  /// same `key`/`label`/`description` registration shows, with each one's
  /// upload/review status. It used to be built from
  /// /markets/{id}/document-requirements with a market id cached on the
  /// phone, and logout wipes that cache, so after any re-login the list came
  /// up empty ("market unassigned") and a rejected document couldn't be
  /// re-uploaded.
  Future<void> _load() async {
    // One read at a time; a change that lands mid-read reads again after.
    if (_loadInFlight) {
      _reloadQueued = true;
      return;
    }
    _loadInFlight = true;
    try {
      await _loadOnce();
    } finally {
      _loadInFlight = false;
      _lastLoadAt = DateTime.now();
    }
    if (_reloadQueued && mounted) {
      _reloadQueued = false;
      unawaited(_load());
    }
  }

  bool _reloadQueued = false;

  Future<void> _loadOnce() async {
    // The spinner only on the first read: a refresh (push, fresh thumbnail
    // links) keeps the cards on screen.
    final firstLoad = _documents.isEmpty && _vehicleSections.isEmpty;
    if (mounted) {
      setState(() {
      _loading = firstLoad;
      _loadFailed = false;
      _marketUnassigned = false;
    });
    }
    var loadFailed = false;
    var marketUnassigned = false;
    final authController = Get.find<AuthController>();
    await authController.ready;

    List<Map<String, dynamic>> merged = [];
    try {
      final res = await authedGet(Uri.parse(ApiConstants.driverDocumentsChecklistEndpoint));
      final checklist = res.statusCode == 200
          ? DriverDocumentChecklist.parse(json.decode(res.body))
          : null;
      if (checklist == null) {
        loadFailed = true;
      } else {
        merged = checklist.documents;
        marketUnassigned = !checklist.marketAssigned;
      }
    } catch (_) {
      loadFailed = true;
    }

    // Vehicle paperwork lives on each vehicle, not the driver — one
    // checklist per registered vehicle, shown in this same window so the
    // driver sees everything they still owe in one place.
    final vehicleSections = <Map<String, dynamic>>[];
    try {
      final res = await authedGet(Uri.parse(ApiConstants.myVehiclesAllEndpoint));
      if (res.statusCode == 200) {
        final data = json.decode(res.body) as Map<String, dynamic>;
        final vehicles = ((data['items'] as List?) ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e));
        for (final v in vehicles) {
          final vid = v['id']?.toString() ?? '';
          if (vid.isEmpty) continue;
          try {
            final ck = await authedGet(
                Uri.parse(ApiConstants.vehicleDocumentsChecklistEndpoint(vid)));
            if (ck.statusCode == 200) {
              final ckData = json.decode(ck.body) as Map<String, dynamic>;
              final docs = ((ckData['documents'] as List?) ?? [])
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e)..['_vehicle_id'] = vid)
                  .toList();
              vehicleSections.add({
                'vehicle': ckData['vehicle'] ?? v,
                'documents': docs,
              });
            }
          } catch (_) {}
        }
      }
    } catch (_) {}

    // Admin-issued ad-hoc requests (e.g. "your licence expired, upload a new
    // one"). The checklist lists them too, but only this inbox says which
    // are still open and carries the reviewer's note for a re-upload of a
    // document that is already on the list.
    try {
      final res = await authedGet(Uri.parse(ApiConstants.driverDocumentRequestsEndpoint));
      if (res.statusCode == 200) {
        merged = DriverDocumentChecklist.withRequests(merged, json.decode(res.body));
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _documents = merged;
        _vehicleSections = vehicleSections;
        _loadFailed = loadFailed && merged.isEmpty;
        _marketUnassigned = marketUnassigned && merged.isEmpty && !_loadFailed;
        _loading = false;
      });
      _scheduleLinksRefresh();
      _startFocusedUpload();
    }
  }

  /// Same guideline → pick photo → confirm → submit flow as registration,
  /// reused here for uploading a missing document or re-uploading one the
  /// admin rejected or that has expired.
  void _startUpload(Map<String, dynamic> doc) {
    if (!OnboardingItem.fromRow(doc).canUpload(DateTime.now())) return;
    final vehicleId = doc['_vehicle_id']?.toString();
    final key = doc['key']?.toString() ?? '';
    final label = doc['label']?.toString() ?? key;
    final rejectionReason = doc['rejection_reason']?.toString();
    final baseDescription = doc['description']?.toString().isNotEmpty == true
        ? doc['description'].toString()
        : 'Please ensure your document is clear, well-lit, and all four corners are visible for a successful verification.';
    // Why a new photo is needed (the reviewer's reason or the photo check's
    // message) leads, so the retake fixes the right thing.
    final why = doc['_why']?.toString();
    final description = (why != null && why.isNotEmpty)
        ? '$why\n\n$baseDescription'
        : (doc['status']?.toString() == 'rejected' &&
                rejectionReason != null &&
                rejectionReason.isNotEmpty)
            ? 'Previously rejected: $rejectionReason\n\n$baseDescription'
            : baseDescription;

    Get.bottomSheet(
      DocumentGuidelineSheet(
        title: label,
        description: description,
        buttonText: 'Continue',
        onContinue: () {
          Get.back();
          _showUploadStep(key, label, doc, vehicleId: vehicleId);
        },
      ),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      enableDrag: false,
    );
  }

  /// Every page of the document (Front and Back first when the requirement
  /// names them), one Submit. Page 1 goes through the instant check (advice
  /// only); a driver document's upload carries its `qc_token`.
  void _showUploadStep(String key, String label, Map<String, dynamic> doc, {String? vehicleId}) {
    final authController = Get.find<AuthController>();
    showDocumentPagesSheet(
      title: 'Upload $label',
      documentType: key,
      row: doc,
      upload: (s) => vehicleId != null
          ? authController.uploadVehicleDocumentPages(vehicleId, key, s.pages, pageLabels: s.labels, expiryDate: s.expiryDate)
          : authController.uploadDocumentPages(key, s.pages, qcToken: s.qcToken, pageLabels: s.labels, expiryDate: s.expiryDate),
      onUploaded: () {
        RidenSnackbar.success(title: 'Uploaded', message: "$label is in. We'll review it shortly.");
        _load();
        unawaited(DriverActivationService.I.refresh());
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Map Top Bar
        Positioned(
          top: 30.h,
          left: 0,
          right: 0,
          child: SafeArea(
            child: RidenTopBar(
              onBack: widget.onBackPressed,
            ),
          ),
        ),

        // Bottom Sheet
        SwipeDownDismissible(
          key: _dismissKey,
          handleOnly: true,
          onDismiss: widget.onHomePressed,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.8,
              // Tablets: the same phone-width column as the rest of the app.
              maxWidth: TabletLayout.sheetMaxWidth(context),
            ),
            child: MediaQuery.removePadding(context: context, removeLeft: true, removeRight: true, child: Container(
              decoration: BoxDecoration(
                color: context.sheetBackground,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(30.r),
                  topRight: Radius.circular(30.r),
                ),
              ),
              child: CustomPaint(
                painter: ConicBorderPainter(radius: 30, onlyTop: true, lightMode: Theme.of(context).brightness != Brightness.dark),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Drag Handle
                    RidenDragHandle(
                      onDismiss: widget.onHomePressed,
                      onDragUpdate: (details) => _dismissKey.currentState
                          ?.handleExternalDragUpdate(details.primaryDelta!),
                      onDragEnd: (details) => _dismissKey.currentState
                          ?.handleExternalDragEnd(
                            details.primaryVelocity ?? 0,
                          ),
                    ),

                    // Scrollable Content
                    Flexible(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 20.h),
                        child: Column(
                          children: [
                            Center(
                              child: Text(
                                "Documents",
                                style: AppTypography.h1(
                                  Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black,
                                ),
                              ),
                            ),
                            SizedBox(height: 30.h),
                            _onboardingStrip(),

                            if (_loading)
                              Padding(
                                padding: EdgeInsets.all(40.r),
                                child: const Center(child: CircularProgressIndicator()),
                              )
                            else if (_documents.isEmpty)
                              Padding(
                                padding: EdgeInsets.all(20.r),
                                child: Column(
                                  children: [
                                    Text(
                                      _loadFailed
                                          ? "Couldn't load your documents. Check your connection and try again."
                                          : _marketUnassigned
                                              ? "A city hasn't been assigned to your account yet. Your required documents will appear here once it is."
                                              : "No documents on file yet.",
                                      textAlign: TextAlign.center,
                                      style: AppTypography.bodyMedium(
                                        Theme.of(context).brightness == Brightness.dark ? Colors.white70 : Colors.black87,
                                      ),
                                    ),
                                    if (_loadFailed)
                                      TextButton(
                                        onPressed: _load,
                                        child: const Text('Try again'),
                                      ),
                                  ],
                                ),
                              )
                            else ...[
                              if (_documents.isNotEmpty) ...[
                                _sectionHeader('Driver documents'),
                                _cardList(
                                  OnboardingChecklist.cards(_documents),
                                  vehicleId: null,
                                ),
                              ],
                              // Vehicle paperwork — same window, one card
                              // per registered vehicle, labeled with the
                              // vehicle's own info so drivers with several
                              // cars know exactly which one still needs what.
                              for (final section in _vehicleSections) ...[
                                SizedBox(height: 22.h),
                                _sectionHeader(_vehicleTitle(section['vehicle'])),
                                if ((section['documents'] as List).isEmpty)
                                  GlassContainer(
                                    radius: 24,
                                    backgroundColor: RidenColors.containerGray.withValues(alpha: 0.4),
                                    child: Padding(
                                      padding: EdgeInsets.all(18.r),
                                      child: Text(
                                        'No vehicle documents required in your city yet.',
                                        style: AppTypography.bodyMedium(
                                          Theme.of(context).brightness == Brightness.dark
                                              ? Colors.white70
                                              : Colors.black87,
                                        ),
                                      ),
                                    ),
                                  )
                                else
                                  _cardList(
                                    // A vehicle's paperwork: one card each.
                                    [
                                      for (final item in OnboardingChecklist.items(
                                          (section['documents'] as List).cast<Map<String, dynamic>>()))
                                        OnboardingCard(groupKey: item.key, label: item.label, slots: [item]),
                                    ],
                                    vehicleId: (section['documents'] as List).isEmpty
                                        ? null
                                        : ((section['documents'] as List).first as Map)['_vehicle_id']?.toString(),
                                  ),
                              ],
                            ],
                            SizedBox(height: 20.h),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )),
          ),
        ),
        ),
      ],
    );
  }

  /// The onboarding cards (Phase K Item 4) in the existing glass panel:
  /// ✅ ⏳ ❌ per card, the licence front and back in one card, thumbnails,
  /// and the button each slot needs.
  Widget _cardList(List<OnboardingCard> cards, {required String? vehicleId}) {
    final now = DateTime.now();
    return GlassContainer(
      radius: 24,
      backgroundColor: RidenColors.containerGray.withValues(alpha: 0.4),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 4.h),
        child: Column(
          children: [
            for (int i = 0; i < cards.length; i++) ...[
              OnboardingDocumentCard(
                key: _cardKeys.putIfAbsent(
                    _cardId(cards[i].groupKey, vehicleId), GlobalKey.new),
                card: cards[i],
                now: now,
                highlighted:
                    _highlightCard == _cardId(cards[i].groupKey, vehicleId),
                onSlotAction: _onSlotAction,
                onThumbnailError: _onThumbnailError,
              ),
              if (i < cards.length - 1) _buildDivider(),
            ],
          ],
        ),
      ),
    );
  }

  /// Upload / Retake / Replace on one slot.
  void _onSlotAction(OnboardingItem item) {
    final rows = item.vehicleId != null
        ? [
            for (final section in _vehicleSections)
              ...(section['documents'] as List).cast<Map<String, dynamic>>(),
          ]
        : _documents;
    final row = rows.firstWhere(
      (d) =>
          d['key'] == item.key &&
          (item.vehicleId == null || d['_vehicle_id'] == item.vehicleId),
      orElse: () => const <String, dynamic>{},
    );
    if (row.isEmpty) return;
    final now = DateTime.now();
    // The reason a new photo is needed leads the guideline sheet.
    final why = switch (item.state(now)) {
      DocState.needsNewUpload => item.rejectionReason ?? item.qcMessage,
      DocState.inReview => item.qcAdvisesRetake(now) ? item.qcMessage : null,
      _ => null,
    };
    final label = item.slot != null
        ? '${OnboardingChecklist.cards(_documents).where((c) => c.contains(item.key)).firstOrNull?.label ?? item.label} (${OnboardingCard.slotLabel(item).toLowerCase()})'
        : item.label;
    _startUpload({...row, 'label': label, '_why': why});
  }

  /// "Where am I" while not yet active: the onboarding status, what's next,
  /// and the way to the Approval status screen.
  Widget _onboardingStrip() {
    return Obx(() {
      final s = DriverActivationService.I.status.value;
      if (s == null || (s.canGoOnline && s.photoCheck == null)) {
        return const SizedBox.shrink();
      }
      final dark = Theme.of(context).brightness == Brightness.dark;
      final muted = dark ? Colors.white70 : Colors.black54;
      final next = s.nextStepRow;
      return Padding(
        key: const Key('documents-onboarding-strip'),
        padding: EdgeInsets.only(bottom: 18.h),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.onboardingHeadline,
                    style: AppTypography.bodyMedium(dark ? Colors.white : AppColors.textDark)
                        .copyWith(fontWeight: FontWeight.w600),
                  ),
                  if (next != null)
                    Text(
                      next.needsDriver ? 'Next: ${next.label}' : 'In review: ${next.label}',
                      style: AppTypography.label(muted),
                    ),
                ],
              ),
            ),
            if (widget.onViewStatus != null)
              TextButton(
                onPressed: widget.onViewStatus,
                child: Text('View status',
                    style: AppTypography.label(RidenColors.accentCyan)
                        .copyWith(fontWeight: FontWeight.w600)),
              ),
          ],
        ),
      );
    });
  }

  Widget _sectionHeader(String text) {
    return Padding(
      padding: EdgeInsets.only(bottom: 10.h),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          text,
          style: AppTypography.bodyLarge(
            Theme.of(context).brightness == Brightness.dark ? Colors.white : AppColors.textDark,
          ),
        ),
      ),
    );
  }

  String _vehicleTitle(dynamic vehicle) {
    final v = vehicle is Map ? vehicle : const {};
    final model = v['model']?.toString().trim() ?? '';
    final plate = v['plate_number']?.toString().trim() ?? '';
    if (model.isEmpty && plate.isEmpty) return 'Vehicle documents';
    return [model, plate].where((x) => x.isNotEmpty).join(' · ');
  }

  Widget _buildDivider() {
    return Divider(
      height: 1,
      thickness: 1,
      color: Theme.of(context).brightness == Brightness.dark
          ? Colors.white.withValues(alpha: 0.08)
          : Colors.black.withValues(alpha: 0.07),
      indent: 20,
      endIndent: 20,
    );
  }
}
