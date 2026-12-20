import 'dart:async';

import 'package:get/get.dart';
import 'package:riden_driver_app/Config/arsb_ui_config.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/matching_hint.dart';
import 'package:riden_driver_app/services/matching_hints_repository.dart';

/// A card on the waiting screen. [exiting] flips when it starts to leave, so
/// the widget can animate it out before the controller drops it.
class HintEntry {
  HintEntry(this.hint);

  final MatchingHint hint;
  final RxBool exiting = false.obs;
}

/// Polls the matching hints and keeps the stack of cards (newest last, at most
/// three).
///
///  * It polls every [interval] (3 minutes), with one immediate read, only
///    while the driver is [online] AND idle (no [booking] - an offer or a
///    ride). The periodic timer starts in onInit / when the driver becomes
///    idle, and is cancelled in onClose or the moment a booking arrives.
///  * Whenever the driver is busy or offline, every card is dropped at once and
///    none can appear: hints are never shown during a ride.
///  * A poll reconciles the cards with the server: new hints are added at the
///    bottom, hints the server no longer lists leave, a fourth card pushes the
///    oldest out, and a hint the driver dismissed does not come back.
class MatchingHintsController extends GetxController {
  MatchingHintsController({
    MatchingHintsRepository? repository,
    RxBool? online,
    Rxn<BookingModel>? booking,
    this.interval = ArsbUiConfig.matchingHintsInterval,
    this.maxCards = ArsbUiConfig.matchingHintsMax,
    this.exitDuration = const Duration(milliseconds: 250),
    Timer Function(Duration, void Function(Timer)) periodic = Timer.periodic,
    Timer Function(Duration, void Function()) once = Timer.new,
  }) : _repository = repository ?? HttpMatchingHintsRepository(),
       online = online ?? true.obs,
       booking = booking ?? Rxn<BookingModel>(),
       _periodic = periodic,
       _once = once;

  final MatchingHintsRepository _repository;

  /// Whether the driver is online (AuthController.isOnline).
  final RxBool online;

  /// The current offer / ride (BookingController.rxCurrentBooking).
  final Rxn<BookingModel> booking;
  final Duration interval;
  final int maxCards;
  final Duration exitDuration;
  final Timer Function(Duration, void Function(Timer)) _periodic;
  final Timer Function(Duration, void Function()) _once;

  /// The cards, oldest first (so the newest is at the bottom of the stack).
  final RxList<HintEntry> cards = <HintEntry>[].obs;

  /// The height the card stack occupies (reported by the widget) so the map
  /// buttons can step above it.
  final RxDouble stackHeight = 0.0.obs;

  Timer? _timer;
  final Set<String> _dismissed = {};
  final List<Timer> _exits = [];
  Worker? _onlineWorker;
  Worker? _bookingWorker;
  bool _fetching = false;

  /// Online and idle.
  bool get active => online.value && booking.value == null;

  /// Polling is running (a test reads this).
  bool get polling => _timer != null;

  @override
  void onInit() {
    super.onInit();
    _onlineWorker = ever<bool>(online, (_) => _sync());
    _bookingWorker = ever<BookingModel?>(booking, (_) => _sync());
    _sync();
  }

  @override
  void onClose() {
    _onlineWorker?.dispose();
    _bookingWorker?.dispose();
    _stopPolling();
    for (final t in _exits) {
      t.cancel();
    }
    _exits.clear();
    super.onClose();
  }

  void _sync() {
    if (active) {
      _startPolling();
    } else {
      _stopPolling();
      _dropAll();
    }
  }

  void _startPolling() {
    if (_timer != null) return;
    _timer = _periodic(interval, (_) => unawaited(poll()));
    unawaited(poll());
  }

  void _stopPolling() {
    _timer?.cancel();
    _timer = null;
  }

  /// A booking arrived (or the driver went offline): the cards go at once.
  void _dropAll() {
    for (final t in _exits) {
      t.cancel();
    }
    _exits.clear();
    cards.clear();
    stackHeight.value = 0;
  }

  /// One read of the endpoint.
  Future<void> poll() async {
    if (_fetching || !active) return;
    _fetching = true;
    try {
      final hints = await _repository.fetch();
      if (isClosed || !active || hints == null) return;
      _reconcile(hints);
    } finally {
      _fetching = false;
    }
  }

  void _reconcile(List<MatchingHint> hints) {
    final live = hints.map((h) => h.id).toSet();

    // Hints the server stopped listing leave.
    for (final entry in cards.toList()) {
      if (!entry.exiting.value && !live.contains(entry.hint.id)) {
        _beginExit(entry);
      }
    }

    // New hints join at the bottom.
    final shown = {for (final e in cards) e.hint.id};
    for (final hint in hints) {
      if (shown.contains(hint.id) || _dismissed.contains(hint.id)) continue;
      cards.add(HintEntry(hint));
      shown.add(hint.id);
    }

    // The newest [maxCards] stay: the oldest are pushed out.
    final visible = cards.where((e) => !e.exiting.value).toList();
    for (var i = 0; i < visible.length - maxCards; i++) {
      _beginExit(visible[i]);
    }
  }

  /// The card's close button.
  void dismiss(HintEntry entry) {
    _dismissed.add(entry.hint.id);
    _beginExit(entry);
  }

  void _beginExit(HintEntry entry) {
    if (entry.exiting.value) return;
    entry.exiting.value = true;
    late Timer t;
    t = _once(exitDuration, () {
      _exits.remove(t);
      cards.remove(entry);
    });
    _exits.add(t);
  }

  /// Called by the widget as the stack's height changes.
  void reportHeight(double height) {
    if ((stackHeight.value - height).abs() > 0.5) stackHeight.value = height;
  }
}
