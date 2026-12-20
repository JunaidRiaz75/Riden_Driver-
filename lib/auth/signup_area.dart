import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/utils/geo_distance.dart';
import 'package:riden_driver_app/widgets/custom_text_field.dart';

/// The city a new driver says they will drive in, as Sign Up and the
/// one-time enrollment step ask for it.
///
/// The driver picks a city (GET /markets: active, never a team-only test
/// market). Each city belongs to a province/state (`jurisdiction_id`), which
/// still sets the driver's documents and licensed boundary, so the app sends
/// both: `market_id` for the city and `jurisdiction_id` for its province.
/// A city the server hasn't linked to a province yet is sent by name
/// (`city`), exactly as before.
class SignupArea {
  /// The city's market id.
  final String id;

  /// What the picker shows: "Winnipeg, MB", or just the city when its
  /// province isn't known.
  final String label;

  /// The city name alone.
  final String city;

  /// The province/state the city is in, when the server links one.
  final String? jurisdictionId;

  final String? jurisdictionName;
  final String? jurisdictionShortName;
  final String? state;

  /// The market's centre point (GET /markets `center_lat`/`center_lng`),
  /// when the server has one — used only to sort the picker by distance.
  final double? lat;
  final double? lng;

  const SignupArea({
    required this.id,
    required this.label,
    String? city,
    this.jurisdictionId,
    this.jurisdictionName,
    this.jurisdictionShortName,
    this.state,
    this.lat,
    this.lng,
  }) : city = city ?? label;

  bool get hasJurisdiction =>
      jurisdictionId != null && jurisdictionId!.isNotEmpty;

  bool get hasCoordinates => lat != null && lng != null;

  /// The province/state's full name for showing back to the driver as a
  /// plain confirmation, falling back to the market's raw `state` code when
  /// the server hasn't linked a jurisdiction — [label] keeps its short form
  /// ("MB") so the picker itself is unaffected.
  String? get provinceName =>
      jurisdictionName ?? (state != null && state!.isNotEmpty ? state : null);
}

class SignupAreas {
  final List<SignupArea> items;

  const SignupAreas({required this.items});

  static const empty = SignupAreas(items: []);

  /// The item whose label is [label], if any.
  SignupArea? find(String? label) {
    if (label == null) return null;
    for (final a in items) {
      if (a.label == label) return a;
    }
    return null;
  }

  /// Puts markets in [provinceName] first, leaving every other market sorted.
  SignupAreas prioritizedByProvince(String? provinceName) {
    final province = _normalizeProvince(provinceName ?? '');
    if (province.isEmpty) return this;

    final sorted = [...items];
    sorted.sort((a, b) {
      final aMatches = _areaMatchesProvince(a, province);
      final bMatches = _areaMatchesProvince(b, province);
      if (aMatches != bMatches) return aMatches ? -1 : 1;
      return a.label.toLowerCase().compareTo(b.label.toLowerCase());
    });
    return SignupAreas(items: sorted);
  }
}

String _normalizeProvince(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

bool _areaMatchesProvince(SignupArea area, String province) {
  final candidates = [
    area.jurisdictionName,
    area.jurisdictionShortName,
    area.state,
    if (area.label.contains(',')) area.label.split(',').last,
  ];
  return candidates.any(
    (candidate) =>
        candidate != null && _normalizeProvince(candidate) == province,
  );
}

/// GET /markets for the cities and GET /jurisdictions for their province
/// names (both public). Never throws: without the city list the picker
/// shows nothing to pick; without the province names each city is shown
/// alone but still carries its `jurisdiction_id`. [near] sorts the result
/// nearest-first (see [signupAreasFromJson]) — omit it for the usual
/// alphabetical order.
Future<SignupAreas> loadSignupAreas({({double lat, double lng})? near}) async {
  final results = await Future.wait([_getList(ApiConstants.marketsEndpoint),
    _getList(ApiConstants.jurisdictionsEndpoint)]);
  return signupAreasFromJson(results[0], results[1], near: near);
}

Future<List> _getList(String url) async {
  try {
    final res =
        await http.get(Uri.parse(url)).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) return const [];
    final data = json.decode(res.body);
    return data is List ? data : const [];
  } catch (_) {
    return const [];
  }
}

/// [markets] (GET /markets rows) as picker items, labelled with the short
/// name of their province from [jurisdictions] (GET /jurisdictions rows),
/// else the market's own state, and sorted by label — or, when [near] is
/// given (the driver's current GPS fix), sorted nearest-first instead, using
/// each market's own `center_lat`/`center_lng`. A market with no coordinates
/// sorts to the end. Never changes the alphabetical order when [near] is
/// omitted, so every existing caller is unaffected.
SignupAreas signupAreasFromJson(
  List markets,
  List jurisdictions, {
  ({double lat, double lng})? near,
}) {
  final province = <String, String>{};
  final provinceName = <String, String>{};
  final provinceShortName = <String, String>{};
  for (final j in jurisdictions.whereType<Map>()) {
    final id = j['id']?.toString() ?? '';
    final short = (j['short_name']?.toString() ?? '').trim();
    final name = (j['name']?.toString() ?? '').trim();
    if (id.isNotEmpty && (short.isNotEmpty || name.isNotEmpty)) {
      province[id] = short.isNotEmpty ? short : name;
      provinceName[id] = name;
      provinceShortName[id] = short;
    }
  }
  final items = <SignupArea>[];
  final seen = <String>{};
  for (final m in markets.whereType<Map>()) {
    final id = m['id']?.toString() ?? '';
    final city = (m['city']?.toString() ?? '').trim();
    if (id.isEmpty || city.isEmpty) continue;
    final jid = m['jurisdiction_id']?.toString();
    final where = province[jid] ?? (m['state']?.toString() ?? '').trim();
    var label = where.isEmpty ? city : '$city, $where';
    // Labels are the dropdown values, so they must be unique.
    if (!seen.add(label)) {
      label = '$label ($id)';
      seen.add(label);
    }
    items.add(SignupArea(
      id: id,
      label: label,
      city: city,
      jurisdictionId: (jid == null || jid.isEmpty) ? null : jid,
      jurisdictionName: provinceName[jid],
      jurisdictionShortName: provinceShortName[jid],
      state: (m['state']?.toString() ?? '').trim(),
      lat: (m['center_lat'] as num?)?.toDouble(),
      lng: (m['center_lng'] as num?)?.toDouble(),
    ));
  }
  if (near != null) {
    items.sort((a, b) {
      if (!a.hasCoordinates && !b.hasCoordinates) return 0;
      if (!a.hasCoordinates) return 1;
      if (!b.hasCoordinates) return -1;
      final da = geoDistanceMeters(near.lat, near.lng, a.lat!, a.lng!);
      final db = geoDistanceMeters(near.lat, near.lng, b.lat!, b.lng!);
      return da.compareTo(db);
    });
  } else {
    items.sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
  }
  return SignupAreas(items: items);
}

/// The "City" picker. [value] is the picked label.
class SignupAreaField extends StatelessWidget {
  final SignupAreas areas;
  final bool loading;
  final String? value;
  final ValueChanged<String?> onChanged;

  const SignupAreaField({
    super.key,
    required this.areas,
    required this.loading,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return CustomDropdownField(
      label: 'City',
      hintText: loading ? 'Loading…' : 'Select the city you will drive in',
      value: areas.find(value) != null ? value : null,
      items: areas.items
          .map((a) => DropdownMenuItem(value: a.label, child: Text(a.label)))
          .toList(),
      onFieldTap: () async {
        if (loading || areas.items.isEmpty) return;
        final selected = await showDialog<String>(
          context: context,
          builder: (_) => _SignupAreaDialog(areas: areas),
        );
        if (selected != null) onChanged(selected);
      },
    );
  }
}

/// The searchable "Select your city" picker. [areas.items] is already in the
/// order the caller wants (nearest-first when [loadSignupAreas] was given a
/// GPS fix, else alphabetical) — this only filters that order by the typed
/// text, never re-sorts it.
class _SignupAreaDialog extends StatefulWidget {
  const _SignupAreaDialog({required this.areas});

  final SignupAreas areas;

  @override
  State<_SignupAreaDialog> createState() => _SignupAreaDialogState();
}

class _SignupAreaDialogState extends State<_SignupAreaDialog> {
  final _searchController = TextEditingController();
  String _query = '';

  List<SignupArea> get _filteredAreas {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return widget.areas.items;
    return widget.areas.items
        .where((area) => area.label.toLowerCase().contains(query))
        .toList();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final areas = _filteredAreas;
    final listHeight = math.min(
      areas.length * 56.0,
      math.min(320.0, MediaQuery.sizeOf(context).height * 0.4),
    );
    return AlertDialog(
      title: const Text('Select your city'),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('signupAreaSearch'),
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Search cities',
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: 12),
            if (areas.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text('No matching locations'),
              )
            else
              SizedBox(
                height: listHeight,
                child: ListView.separated(
                  primary: false,
                  itemCount: areas.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) => ListTile(
                    title: Text(areas[index].label),
                    onTap: () => Navigator.of(context).pop(areas[index].label),
                  ),
                ),
              ),
            const SizedBox(height: 12),
            Text(
              'If your city is not available, select your nearest city.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

/// The message shown when no city is picked yet.
const String signupAreaMissingMessage = 'Please select your city';
