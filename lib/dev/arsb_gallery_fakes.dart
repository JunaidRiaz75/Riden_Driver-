// Fake data for the debug gallery. Nothing here is used by the app.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/earnings_forecast_row_controller.dart';
import 'package:riden_driver_app/services/earnings_forecast_repository.dart';
import 'package:riden_driver_app/models/ai_supervision_status.dart';
import 'package:riden_driver_app/models/driver_document_status.dart';
import 'package:riden_driver_app/services/document_status_repository.dart';
import 'package:riden_driver_app/models/matching_hint.dart';
import 'package:riden_driver_app/services/matching_hints_repository.dart';
import 'package:riden_driver_app/services/risk_challenge_repository.dart';
import 'package:riden_driver_app/services/ai_status_repository.dart';

/// A repository that answers [status] (null = a failed read).
class FixedAiStatusRepository implements AiStatusRepository {
  FixedAiStatusRepository(this.status);

  final AiSupervisionStatus? status;

  @override
  Future<AiSupervisionStatus?> fetch() async => status;
}

/// A stand-in for the map under a header: a dark/light wash so the demos sit
/// on something like the real screen.
class MapBackdrop extends StatelessWidget {
  const MapBackdrop({super.key, required this.child, this.height});

  final Widget child;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      height: height,
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0xFF1E1A4D), Color(0xFF0C0923)]
              : const [Color(0xFF87CEEB), Color(0xFFE0F2FE)],
        ),
      ),
      child: child,
    );
  }
}

/// Documents that expire [daysAhead] days from now.
DriverDocumentStatus fakeDocument(String type, String label, int daysAhead, {DateTime? now}) {
  final base = now ?? DateTime.now();
  final day = DateTime(base.year, base.month, base.day + daysAhead, 23, 59, 59);
  return DriverDocumentStatus(
    type: type,
    label: label,
    expiresAt: day,
    daysRemaining: daysAhead,
  );
}

class FixedDocumentStatusRepository implements DocumentStatusRepository {
  FixedDocumentStatusRepository(this.rows);

  final List<DriverDocumentStatus> rows;

  @override
  Future<List<DriverDocumentStatus>?> fetch({required DateTime now}) async => rows;
}

/// Accepts the code 1234 and nothing else.
class DemoRiskChallengeRepository implements RiskChallengeRepository {
  @override
  Future<RiskVerifyOutcome> verify({required String rideId, required String code}) async {
    await Future<void>.delayed(const Duration(milliseconds: 600));
    return code == '1234' ? RiskVerifyOutcome.verified : RiskVerifyOutcome.incorrect;
  }
}

/// A forecast row controller wired to a fake response: [json] (null = a 404,
/// the backend flag being off) or, with [never], a request that never answers
/// (the loading skeleton).
EarningsForecastRowController fakeForecastRow({
  Map<String, dynamic>? json,
  bool never = false,
}) {
  return EarningsForecastRowController(
    locale: 'en_CA',
    repository: EarningsForecastRepository(
      send: (_) {
        if (never) return Completer<http.Response>().future;
        return Future.value(
          json == null
              ? http.Response('{"detail":"Not Found"}', 404)
              : http.Response(jsonEncode(json), 200),
        );
      },
    ),
  );
}

Map<String, dynamic> fakeForecastJson(String currency, double low, double high) => {
  'currency': currency,
  'week_start': '2026-09-28T00:00:00-05:00',
  'earned_so_far': 142.5,
  'estimated_week': {'low': low, 'high': high},
  'based_on_days': 40,
  'history_weeks': 8,
  'confidence': 'medium',
  'high_demand_windows': const [],
  'reason': null,
};

/// A repository whose answer the demo edits by hand.
class ManualMatchingHintsRepository implements MatchingHintsRepository {
  List<MatchingHint> hints = [];

  @override
  Future<List<MatchingHint>?> fetch() async => List.of(hints);
}
