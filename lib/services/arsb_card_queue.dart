import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:riden_driver_app/utils/timer_factory.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_haptics.dart';

/// What an ARSB card is about. The order of the values IS the priority ladder
/// (design preview, screen 08): the first is shown first.
///
///  1. [anomaly]    a safety / anomaly check
///  2. [request]    a ride request
///  3. [swapOffer]  a wrong-car swap offer ("Pick up Sam instead?"): a ride
///                  request in all but name, so it sits right behind one
///  4. [tripPrompt] an in-trip prompt (auto-arrive, "At destination?")
///  5. [nextRide]   the next ride, queued
///  6. [thrust]     a Thrust alert
///  7. [brief]      the shift brief
///
/// [tripPrompt] sits between a ride request and the next ride: the preview's
/// ladder has no entry for the two trip cards, and they are time-sensitive but
/// never urgent.
enum ArsbCardKind {
  anomaly,
  request,
  swapOffer,
  tripPrompt,
  nextRide,
  thrust,
  brief;

  /// Lower is shown first.
  int get priority => index;

  /// Information cards: nothing to decide, so they go away by themselves after
  /// [ArsbCardQueue.infoAutoDismiss].
  bool get isInfo => this == nextRide || this == brief;

  /// Held back while a trip is active (quiet mode). A safety check, a ride
  /// request and the trip's own prompts always get through.
  bool get heldInQuietMode =>
      this == nextRide || this == thrust || this == brief;

  /// The haptic that goes with the card appearing.
  ArsbCardHaptic get haptic {
    switch (this) {
      case anomaly:
        return ArsbCardHaptic.heavy;
      case request:
      case swapOffer:
        return ArsbCardHaptic.medium;
      case thrust:
        return ArsbCardHaptic.doubleLight;
      case tripPrompt:
      case nextRide:
      case brief:
        return ArsbCardHaptic.none;
    }
  }
}

/// Haptic weights per card type: anomaly heavy, ride request medium, Thrust
/// alert two light taps, information none.
enum ArsbCardHaptic {
  heavy,
  medium,
  doubleLight,
  none;

  void play() {
    switch (this) {
      case heavy:
        ArsbHaptics.heavy();
      case medium:
        ArsbHaptics.confirm();
      case doubleLight:
        ArsbHaptics.doubleLight();
      case none:
        break;
    }
  }
}

/// Why a card left the front without being answered.
enum ArsbDismissReason { swiped, auto }

/// Where on the screen a card sits.
enum ArsbCardPlacement {
  /// Above the bottom action bar (the default; the preview's queue stack).
  dock,

  /// Just above the collapsed ride sheet (auto-arrive).
  aboveSheet,

  /// Flush with the bottom edge, over the sheet and bar ("At destination?").
  bottom,
}

/// One button on a generic card.
@immutable
class ArsbCardAction {
  const ArsbCardAction({
    required this.label,
    required this.onPressed,
    this.primary = false,
    this.destructive = false,
  });

  final String label;
  final VoidCallback onPressed;

  /// The filled, wider button on the right.
  final bool primary;

  /// Red instead of the brand blue (the preview's "Get help").
  final bool destructive;
}

/// A card waiting for, or taking, the one card slot.
@immutable
class ArsbCard {
  const ArsbCard({
    required this.id,
    required this.kind,
    this.eyebrow = '',
    this.title = '',
    this.body = '',
    this.money,
    this.badge,
    this.actions = const [],
    this.builder,
    this.expiresAt,
    this.onDismissed,
    this.placement = ArsbCardPlacement.dock,
    this.swipeDismissible = true,
    this.frameless = false,
  });

  /// Unique across the queue; submitting the same id again replaces the card
  /// (and keeps its place), so a card can be refreshed in place.
  final String id;
  final ArsbCardKind kind;

  /// Small mono line above the title, e.g. "ARSB · safety check".
  final String eyebrow;
  final String title;
  final String body;

  /// A pre-formatted amount shown large on the right (the driver's own money).
  final String? money;

  /// A short label ringed on the left, e.g. the Thrust multiplier "x1.8".
  final String? badge;
  final List<ArsbCardAction> actions;

  /// A custom body instead of the generic title / body / actions (the trip
  /// prompts). The host still draws the signature frame around it.
  final WidgetBuilder? builder;

  /// After this the card is stale and leaves without ever being shown (a
  /// Thrust alert once that Thrust ends; a ride request once its offer window
  /// closes).
  final DateTime? expiresAt;

  /// Called when the card leaves the front by swipe or by its own timeout (not
  /// when code removes it with [ArsbCardQueue.remove]).
  final void Function(ArsbDismissReason reason)? onDismissed;

  final ArsbCardPlacement placement;

  /// A swipe sideways dismisses it. Off for a card whose action matters.
  final bool swipeDismissible;

  /// Draw [builder] as it is, with no ARSB frame or eyebrow row: the card
  /// brings its own look (the swap offer wears the ride request card's).
  final bool frameless;

  bool get isDecision => kind == ArsbCardKind.anomaly || actions.isNotEmpty;
}

/// The central controller behind "one ARSB card at a time" (design preview,
/// screen 08).
///
///  * One card is the [front]; the rest wait, highest priority first, oldest
///    first among equals. Nothing stacks.
///  * A higher-priority card arriving replaces the front one, which goes back
///    to waiting; a lower one waits its turn.
///  * Quiet mode: while a trip is active ([setTripActive]) next-ride, Thrust
///    and shift-brief cards are held back; a safety check, a ride request and
///    the trip's own prompts still show. They come back when the trip ends.
///  * Information cards go away by themselves [infoAutoDismiss] after they
///    reach the front.
///  * A card past its [ArsbCard.expiresAt] leaves without being shown.
///  * Each card type has its own haptic, played when it takes the front.
///
/// The ride-request card itself is still drawn by the Home screen (its look
/// does not change); the queue only decides WHEN it may show.
class ArsbCardQueue extends ChangeNotifier {
  ArsbCardQueue({
    DateTime Function()? now,
    TimerFactory? timer,
    void Function(ArsbCardKind kind)? haptic,
    this.infoAutoDismiss = const Duration(seconds: 8),
  }) : _now = now ?? DateTime.now,
       _timer = timer ?? Timer.new,
       _haptic = haptic ?? ((k) => k.haptic.play());

  /// The app's queue.
  static final ArsbCardQueue I = ArsbCardQueue();

  final DateTime Function() _now;
  final TimerFactory _timer;
  final void Function(ArsbCardKind kind) _haptic;
  final Duration infoAutoDismiss;

  final List<ArsbCard> _cards = [];
  final Map<String, int> _arrival = {};
  int _seq = 0;
  bool _tripActive = false;

  String? _frontId;
  DateTime? _frontSince;
  Timer? _wake;

  bool get tripActive => _tripActive;

  /// The one card on screen, or null.
  ArsbCard? get front {
    _prune();
    return _pick();
  }

  /// True when a ride request may be on screen: nothing else holds the front,
  /// or the request itself does. A safety check ahead of it makes it wait.
  bool get requestMayShow {
    final f = front;
    return f == null || f.kind == ArsbCardKind.request;
  }

  /// Cards ready to show but behind the front one ("+N waiting").
  int get waitingCount {
    _prune();
    final f = _pick();
    return _cards.where((c) => _eligible(c) && c.id != f?.id).length;
  }

  /// Cards held back by quiet mode.
  int get heldCount {
    _prune();
    return _cards.where((c) => !_eligible(c)).length;
  }

  bool contains(String id) => _cards.any((c) => c.id == id);

  /// Every queued card in the order it would be shown (tests, diagnostics).
  List<ArsbCard> get all {
    _prune();
    final list = _cards.toList()..sort(_compare);
    return List.unmodifiable(list);
  }

  /// Adds [card], or replaces the card with the same id in place.
  void submit(ArsbCard card) {
    final i = _cards.indexWhere((c) => c.id == card.id);
    if (i >= 0) {
      _cards[i] = card;
    } else {
      _cards.add(card);
      _arrival[card.id] = _seq++;
    }
    _changed();
  }

  /// Adds [card] unless one with its id is already queued. Safe to call on
  /// every build.
  void submitIfAbsent(ArsbCard card) {
    if (!contains(card.id)) submit(card);
  }

  /// Removes a card because the thing it was about is over (the ride request
  /// was answered or timed out). Does not call [ArsbCard.onDismissed].
  bool remove(String id) {
    final before = _cards.length;
    _cards.removeWhere((c) => c.id == id);
    _arrival.remove(id);
    if (_cards.length == before) return false;
    _changed();
    return true;
  }

  /// Removes every card of [kind].
  void removeKind(ArsbCardKind kind) {
    final ids = _cards.where((c) => c.kind == kind).map((c) => c.id).toList();
    if (ids.isEmpty) return;
    _cards.removeWhere((c) => c.kind == kind);
    ids.forEach(_arrival.remove);
    _changed();
  }

  /// The driver swiped the front card away.
  void dismissFront() => _dismiss(front, ArsbDismissReason.swiped);

  void dismiss(String id) {
    final i = _cards.indexWhere((c) => c.id == id);
    if (i >= 0) _dismiss(_cards[i], ArsbDismissReason.swiped);
  }

  /// A trip started or ended. Quiet mode follows.
  void setTripActive(bool active) {
    if (_tripActive == active) return;
    _tripActive = active;
    _changed();
  }

  /// Empties the queue (sign-out, tests).
  void clear() {
    if (_cards.isEmpty) return;
    _cards.clear();
    _arrival.clear();
    _changed();
  }

  @override
  void dispose() {
    _wake?.cancel();
    super.dispose();
  }

  // ---- internals ----------------------------------------------------------

  bool _eligible(ArsbCard c) => !(_tripActive && c.kind.heldInQuietMode);

  int _compare(ArsbCard a, ArsbCard b) {
    final byPriority = a.kind.priority.compareTo(b.kind.priority);
    if (byPriority != 0) return byPriority;
    return (_arrival[a.id] ?? 0).compareTo(_arrival[b.id] ?? 0);
  }

  ArsbCard? _pick() {
    ArsbCard? best;
    for (final c in _cards) {
      if (!_eligible(c)) continue;
      if (best == null || _compare(c, best) < 0) best = c;
    }
    return best;
  }

  void _prune() {
    final now = _now();
    final stale = _cards
        .where((c) => c.expiresAt != null && !now.isBefore(c.expiresAt!))
        .toList();
    if (stale.isEmpty) return;
    for (final c in stale) {
      _cards.remove(c);
      _arrival.remove(c.id);
    }
  }

  void _dismiss(ArsbCard? card, ArsbDismissReason reason) {
    if (card == null) return;
    _cards.removeWhere((c) => c.id == card.id);
    _arrival.remove(card.id);
    _changed();
    card.onDismissed?.call(reason);
  }

  /// Recomputes the front: starts its haptic and timeout when it changed, and
  /// re-arms the single wake-up timer.
  void _changed() {
    _prune();
    final f = _pick();
    if (f?.id != _frontId) {
      _frontId = f?.id;
      _frontSince = f == null ? null : _now();
      if (f != null) _haptic(f.kind);
    }
    _arm();
    notifyListeners();
  }

  /// The next moment anything on the queue changes by itself: the front info
  /// card's auto-dismiss, or the earliest expiry.
  void _arm() {
    _wake?.cancel();
    _wake = null;
    DateTime? next;
    void consider(DateTime t) {
      if (next == null || t.isBefore(next!)) next = t;
    }

    final f = _pick();
    if (f != null && f.kind.isInfo && _frontSince != null) {
      consider(_frontSince!.add(infoAutoDismiss));
    }
    for (final c in _cards) {
      if (c.expiresAt != null) consider(c.expiresAt!);
    }
    if (next == null) return;
    var delay = next!.difference(_now());
    if (delay < Duration.zero) delay = Duration.zero;
    _wake = _timer(delay, _onWake);
  }

  void _onWake() {
    _wake = null;
    final f = _pick();
    final since = _frontSince;
    if (f != null &&
        f.kind.isInfo &&
        since != null &&
        !_now().isBefore(since.add(infoAutoDismiss))) {
      _dismiss(f, ArsbDismissReason.auto);
      return;
    }
    _changed();
  }
}
