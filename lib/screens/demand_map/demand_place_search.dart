import 'dart:async';

import 'package:flutter/material.dart';

import 'package:riden_driver_app/services/place_search_service.dart';

/// Place / address search on the demand map: a debounced field with a
/// results list under it. A picked result is resolved to a coordinate and
/// handed to [onPicked].
class DemandPlaceSearch extends StatefulWidget {
  const DemandPlaceSearch({
    super.key,
    required this.service,
    required this.onPicked,
    this.near,
    this.debounce = const Duration(milliseconds: 400),
  });

  final PlaceSearchService service;
  final void Function(PlaceResult place) onPicked;

  /// The driver's position, to bias results ({lat, lng}); may be null.
  final ({double lat, double lng})? Function()? near;
  final Duration debounce;

  @override
  State<DemandPlaceSearch> createState() => _DemandPlaceSearchState();
}

class _DemandPlaceSearchState extends State<DemandPlaceSearch> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;
  List<PlaceResult> _results = const [];
  bool _searching = false;
  bool _resolving = false;
  String? _message;
  int _seq = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    if (q.trim().length < PlaceSearchService.minQuery) {
      _seq++;
      setState(() {
        _results = const [];
        _searching = false;
        _message = null;
      });
      return;
    }
    _debounce = Timer(widget.debounce, () => _search(q));
  }

  Future<void> _search(String q) async {
    final seq = ++_seq;
    setState(() {
      _searching = true;
      _message = null;
    });
    final near = widget.near?.call();
    final results = await widget.service.search(
      q,
      nearLat: near?.lat,
      nearLng: near?.lng,
    );
    if (!mounted || seq != _seq) return; // a newer query is in flight
    setState(() {
      _searching = false;
      _results = results;
      _message = results.isEmpty ? 'No places found' : null;
    });
  }

  Future<void> _pick(PlaceResult r) async {
    if (_resolving) return;
    _debounce?.cancel(); // a pending search must not re-open the list
    setState(() => _resolving = true);
    final resolved = await widget.service.resolve(r);
    if (!mounted) return;
    setState(() => _resolving = false);
    if (resolved == null) {
      setState(() => _message = "Couldn't find that place on the map");
      return;
    }
    _seq++;
    _focus.unfocus();
    setState(() {
      _results = const [];
      _message = null;
      _text.text = resolved.name;
    });
    widget.onPicked(resolved);
  }

  void _clear() {
    _debounce?.cancel();
    _seq++;
    _text.clear();
    setState(() {
      _results = const [];
      _message = null;
      _searching = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Same surface as the demand map's back button.
    final surface = isDark ? const Color(0xEB1C1A40) : Colors.white;
    final tp = isDark ? Colors.white : Colors.black;
    final ts = isDark ? Colors.white60 : Colors.black54;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(16),
            border: isDark ? Border.all(color: Colors.white.withValues(alpha: 0.08)) : null,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.14),
                blurRadius: 20,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: [
              Icon(Icons.search_rounded, color: ts, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  key: const Key('demand-search-field'),
                  controller: _text,
                  focusNode: _focus,
                  onChanged: _onChanged,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (q) {
                    _debounce?.cancel();
                    if (q.trim().length >= PlaceSearchService.minQuery) {
                      _search(q);
                    }
                  },
                  style: TextStyle(
                    color: tp,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    hintText: 'Search a place or address',
                    hintStyle: TextStyle(color: ts, fontSize: 14),
                  ),
                ),
              ),
              if (_searching || _resolving)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else if (_text.text.isNotEmpty)
                GestureDetector(
                  onTap: _clear,
                  child: Icon(Icons.close_rounded, color: ts, size: 20),
                ),
            ],
          ),
        ),
        if (_results.isNotEmpty || _message != null)
          Container(
            margin: const EdgeInsets.only(top: 6),
            constraints: const BoxConstraints(maxHeight: 280),
            decoration: const BoxDecoration(
              borderRadius: BorderRadius.all(Radius.circular(16)),
              boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 16)],
            ),
            // The list's own Material, so the tiles' ink shows.
            child: Material(
              color: surface,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: _message != null && _results.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(14),
                      child: Text(_message!, style: TextStyle(color: ts)),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      itemCount: _results.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        color: isDark ? Colors.white12 : Colors.black12,
                      ),
                      itemBuilder: (_, i) {
                        final r = _results[i];
                        return ListTile(
                          key: Key('demand-search-result-$i'),
                          dense: true,
                          leading: Icon(Icons.place_outlined, color: ts),
                          title: Text(
                            r.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: tp,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: r.address != r.name
                              ? Text(
                                  r.address,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: ts, fontSize: 12),
                                )
                              : null,
                          onTap: () => _pick(r),
                        );
                      },
                    ),
            ),
          ),
      ],
    );
  }
}
