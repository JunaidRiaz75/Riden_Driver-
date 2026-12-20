import 'package:flutter/foundation.dart';
import 'package:riden_driver_app/models/booking_model.dart';

/// One reason a driver can report (`GET /trip-issues/categories?role=driver`
/// rows: `{value, label, severity}`).
@immutable
class TripIssueCategory {
  const TripIssueCategory(this.value, this.label, {this.high = false});

  final String value;
  final String label;

  /// `severity: high` — the report raises safety dispatch, and the driver
  /// sees the SOS prompt straight away.
  final bool high;

  static TripIssueCategory? fromJson(Object? json) {
    if (json is! Map) return null;
    final value = json['value']?.toString().trim() ?? '';
    if (value.isEmpty) return null;
    final label = json['label']?.toString().trim() ?? '';
    return TripIssueCategory(
      value,
      label.isEmpty ? value.replaceAll('_', ' ') : label,
      high: json['severity']?.toString() == 'high',
    );
  }

  /// The categories in a response body: a bare list or `{items: [...]}`.
  /// Null when the body has none (the caller falls back).
  static List<TripIssueCategory>? listFrom(Object? body) {
    final raw = body is List
        ? body
        : (body is Map && body['items'] is List ? body['items'] as List : null);
    if (raw == null) return null;
    final list = raw.map(fromJson).whereType<TripIssueCategory>().toList();
    return list.isEmpty ? null : list;
  }

  /// The driver's categories as the API defines them (DESIGN §2.1), used when
  /// the categories call fails.
  static const List<TripIssueCategory> driverFallback = [
    TripIssueCategory('unsafe_passenger', 'Unsafe passenger', high: true),
    TripIssueCategory('passenger_behaviour', 'Passenger behaviour'),
    TripIssueCategory('harassment', 'Harassment', high: true),
    TripIssueCategory('wrong_pickup', 'Wrong pickup spot'),
    TripIssueCategory('route_problem', 'Route problem'),
    TripIssueCategory('vehicle_issue', 'Vehicle issue'),
    TripIssueCategory('app_problem', 'App problem'),
    TripIssueCategory('other', 'Something else'),
  ];

  @override
  bool operator ==(Object other) =>
      other is TripIssueCategory && other.value == value;

  @override
  int get hashCode => value.hashCode;
}

/// A report the driver filed (`TripIssueView`).
@immutable
class TripIssue {
  const TripIssue({
    required this.id,
    this.issueNumber,
    this.rideId,
    this.category = '',
    this.categoryLabel = '',
    this.high = false,
    this.urgent = false,
    this.status = 'open',
    this.createdAt,
    this.resolvedAt,
    this.resolutionMessage,
    this.showSosPrompt = false,
  });

  final String id;
  final String? issueNumber;
  final String? rideId;
  final String category;
  final String categoryLabel;
  final bool high;
  final bool urgent;

  /// `open` | `acknowledged` | `resolved`.
  final String status;
  final DateTime? createdAt;
  final DateTime? resolvedAt;

  /// What Riden wrote back when resolving it, if anything.
  final String? resolutionMessage;

  /// The server says: show "If you're in danger, use SOS" now.
  final bool showSosPrompt;

  bool get isResolved => status == 'resolved';

  String get statusLabel => switch (status) {
    'resolved' => 'Resolved',
    'acknowledged' => 'In review',
    _ => 'Received',
  };

  String get title => categoryLabel.isNotEmpty
      ? categoryLabel
      : (category.isEmpty ? 'Report' : category.replaceAll('_', ' '));

  static TripIssue? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = _text(json['id']) ?? _text(json['_id']);
    if (id == null) return null;
    return TripIssue(
      id: id,
      issueNumber: _text(json['issue_number']),
      rideId: _text(json['ride_id']),
      category: _text(json['category']) ?? '',
      categoryLabel: _text(json['category_label']) ?? '',
      high: json['severity']?.toString() == 'high',
      urgent: json['urgent'] == true,
      status: _text(json['status']) ?? 'open',
      createdAt: _date(json['created_at']),
      resolvedAt: _date(json['resolved_at']),
      resolutionMessage: _text(json['resolution_message']),
      showSosPrompt: json['show_sos_prompt'] == true,
    );
  }

  /// `{items: [...]}` or a bare list; null when the body isn't either.
  static List<TripIssue>? listFrom(Object? body) {
    final raw = body is List
        ? body
        : (body is Map && body['items'] is List ? body['items'] as List : null);
    return raw?.map(fromJson).whereType<TripIssue>().toList();
  }

  static String? _text(Object? v) {
    final s = v?.toString().trim() ?? '';
    return s.isEmpty || s == 'null' ? null : s;
  }

  /// The API writes UTC; a timestamp without a zone is read as UTC.
  static DateTime? _date(Object? v) {
    final s = _text(v);
    if (s == null) return null;
    final zoned = RegExp(r'(Z|[+-]\d\d:?\d\d)$').hasMatch(s);
    return DateTime.tryParse(zoned || !s.contains('T') ? s : '${s}Z');
  }
}

/// When a ride can be reported (DESIGN §1.4): from DRIVER_ASSIGNED through
/// COMPLETED, and up to [window] after it ended. The server enforces the same
/// rule (409 TRIP_ISSUE_WINDOW_CLOSED); this only decides whether to offer it.
class TripIssueWindow {
  const TripIssueWindow._();

  static const Duration window = Duration(hours: 24);

  static const Set<String> _live = {
    'driver_assigned',
    'driver_arrived',
    'started',
    'accepted',
    'ongoing',
    'active',
  };

  static const Set<String> _ended = {'completed', 'ended_early'};

  /// Cancelled rides. The server (trip_issue_service._window_open) accepts a
  /// report on one that had a driver assigned, for [window] after
  /// `cancelled_at` (else `updated_at`). A ride the driver sees as cancelled
  /// was assigned to them; the server still checks.
  static const Set<String> _cancelled = {'cancelled', 'canceled'};

  static bool isLive(BookingModel ride) => _live.contains(ride.status);

  /// True while the ride is live, or ended / was cancelled at most [window]
  /// ago. A finished or cancelled ride with no end time is offered (the
  /// server decides).
  static bool isOpen(BookingModel ride, {DateTime? now}) {
    if (isLive(ride)) return true;
    final DateTime? ended;
    if (_ended.contains(ride.status)) {
      ended = ride.endedAt;
    } else if (_cancelled.contains(ride.status)) {
      ended = ride.cancelledAt;
    } else {
      return false;
    }
    if (ended == null) return true;
    return (now ?? DateTime.now()).toUtc().difference(ended.toUtc()) <= window;
  }
}
