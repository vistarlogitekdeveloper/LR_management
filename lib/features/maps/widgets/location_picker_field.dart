import '../../../shared/widgets/popup.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';
import 'package:uuid/uuid.dart';

import '../../../core/theme/app_colors.dart';
import '../../../shared/models/route_master.dart';
import '../../../shared/widgets/app_button.dart';
import '../data/maps_repository.dart';
import '../utils/google_maps_link.dart';
import 'picker_map.dart';
import '../../../core/theme/app_type.dart';
import '../../../core/theme/glass.dart';

/// What the panel under the search box is showing.
///
/// It is a four-state surface, not a list that happens to be empty sometimes.
/// Rendering it only when rows existed is what made a 502, a rejected API key
/// and a genuine "no such place" pixel-identical — the user typed a real
/// company name, saw nothing move, and had no way to tell which had happened.
enum _SearchPhase { idle, loading, results, empty, error }

/// A form-field-styled control that opens a map picker (place search +
/// move-the-map centre pin) and returns a [PickedLocation] — place_id, lat/lng,
/// address and label.
///
/// The basemap is Google where this build has a browser key and the SDK loads,
/// and OpenStreetMap otherwise; see PickerMap. Neither choice changes what comes
/// back, and no key is required to get an exact pin.
class LocationPickerField extends StatelessWidget {
  final PickedLocation? value;
  final ValueChanged<PickedLocation> onPicked;
  final String hintText;

  const LocationPickerField({
    super.key,
    required this.value,
    required this.onPicked,
    this.hintText = 'Pick location on map',
  });

  @override
  Widget build(BuildContext context) {
    final v = value;
    // A pin counts as set when it has usable COORDINATES, not an address.
    // Nominatim names very few plant gates, and /maps/reverse turns any upstream
    // failure into an empty string, so keying this off the address made a
    // perfectly good pasted-link pin render as the untouched grey hint.
    final has = v != null && RouteMaster.isUsableCoord(v.lat, v.lng);
    final label = has ? v.displayName : '';
    // Something real to show underneath even when the address came back empty.
    final detail = !has
        ? ''
        : (v.address.isNotEmpty
              ? v.address
              : '${v.lat.toStringAsFixed(5)}, ${v.lng.toStringAsFixed(5)}');
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () async {
        final result = await showAppDialog<PickedLocation>(
          context: context,
          builder: (_) => _MapPickerDialog(initial: v),
        );
        if (result != null) onPicked(result);
      },
      child: InputDecorator(
        isEmpty: !has,
        decoration: const InputDecoration(
          suffixIcon: Icon(
            Icons.place_outlined,
            color: AppColors.plum,
            size: 20,
          ),
        ),
        child: (has && label.isNotEmpty && label != detail)
            // The short label reads first; the full address stays as context.
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppType.body,
                      fontWeight: FontWeight.w600,
                      color: AppColors.ink,
                    ),
                  ),
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppType.small,
                      color: AppColors.slate,
                    ),
                  ),
                ],
              )
            : Text(
                has ? detail : hintText,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppType.body,
                  color: has ? AppColors.ink : AppColors.slate,
                ),
              ),
      ),
    );
  }
}

class _MapPickerDialog extends ConsumerStatefulWidget {
  final PickedLocation? initial;
  const _MapPickerDialog({this.initial});

  @override
  ConsumerState<_MapPickerDialog> createState() => _MapPickerDialogState();
}

class _MapPickerDialogState extends ConsumerState<_MapPickerDialog> {
  static const _default = LatLng(18.5204, 73.8567); // Pune

  final _mapCtrl = PickerMapController();
  final _searchCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  Timer? _searchDebounce;
  Timer? _reverseDebounce;
  List<MapsSuggestion> _suggestions = [];

  // What the results panel is showing, and why.
  _SearchPhase _phase = _SearchPhase.idle;
  // The query the current rows answer — quoted back in the empty state, because
  // "No places match X" is only reassuring if X is what they actually typed.
  String _resultsFor = '';
  String _searchError = '';
  // The server served these from the free fallback rather than the configured
  // geocoder. Worth saying: the fallback indexes places, not businesses, so
  // "no results" means something different under it.
  bool _searchDegraded = false;
  // Every search takes a ticket. Autocomplete responses are unordered, so an
  // older, slower query could otherwise land last and replace the newer one's
  // rows — or blank them — while the user was still reading them.
  int _searchSeq = 0;
  // Once the user types their own label we stop overwriting it on every move.
  bool _nameEdited = false;
  // Shown under the search box rather than in a snackbar: the dialog is modal,
  // so a snackbar behind it is easy to miss.
  String _linkHint = '';
  // Which map actually drew, and why it is not the one this build asked for.
  // Both are pushed up from PickerMap, because the answer is only known after
  // an async SDK load and can still change if Google refuses the key.
  PickerMapSurface _surface = PickerMapSurface.loading;
  String _mapNotice = '';
  // Every action that moves the pin takes a ticket. Reverse-geocodes are slow
  // and unordered, so without this an older pan's response lands after a newer
  // suggestion or pasted link and writes ITS address next to the new
  // coordinates — the saved from_address would then describe a different point
  // than from_lat/from_lng.
  int _pinSeq = 0;

  // Groups the keystrokes of ONE search with the details call that ends it.
  // Google bills that pair as a single session; without it every keystroke is
  // billed on its own. A fresh token is minted after each pick, because the
  // session is over the moment the user chooses — reusing it would silently
  // merge the next search into a session Google has already closed.
  //
  // Sending it is ALSO how this build tells the server it can handle a
  // suggestion that carries no coordinates. A client that sends no token is
  // served from the free provider instead, which is what keeps older deployed
  // builds working rather than dropping their pins at 0,0.
  String _sessionToken = const Uuid().v4();

  // A picked suggestion that has no pin yet has to be fetched before the map
  // can move. Held so the list can show which row is being resolved and refuse
  // a second tap while it is in flight.
  String _resolvingPlaceId = '';

  late LatLng _center;
  String _address = '';
  String _placeId = '';
  late PickedLocationSource _source;

  // Legacy rows hold projected metres (lat ~25,555,074) instead of degrees;
  // centring on one flies the map off the world, so it counts as "no initial".
  static bool _usableCoords(double lat, double lng) =>
      lat.abs() <= 90 && lng.abs() <= 180 && !(lat == 0 && lng == 0);

  @override
  void initState() {
    super.initState();
    final i = widget.initial;
    _center = (i != null && _usableCoords(i.lat, i.lng))
        ? LatLng(i.lat, i.lng)
        : _default;
    _address = i?.address ?? '';
    _placeId = i?.placeId ?? '';
    _source = i?.source ?? PickedLocationSource.stored;
    _searchCtrl.text = _address;
    _nameCtrl.text = i == null ? '' : i.displayName;
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _reverseDebounce?.cancel();
    _searchCtrl.dispose();
    _nameCtrl.dispose();
    _mapCtrl.dispose();
    super.dispose();
  }

  // Keeps the label in step with the location until the user takes it over.
  void _prefillName(String address) {
    if (_nameEdited) return;
    final label = PickedLocation.shortLabel(address);
    if (label.isEmpty) return;
    _nameCtrl.text = label;
  }

  void _onSearchChanged(String q) {
    _searchDebounce?.cancel();
    final raw = q.trim();

    // A shortened link hides its coordinates behind a redirect we cannot follow
    // from the client, so ask for the expanded URL instead of failing silently.
    if (isShortGoogleMapsLink(raw)) {
      setState(() {
        _suggestions = [];
        _phase = _SearchPhase.idle;
        _linkHint =
            "That's a shortened Google link. Open it once, then paste the "
            'full URL.';
      });
      return;
    }
    if (looksLikeGoogleMapsLink(raw)) {
      final link = parseGoogleMapsLink(raw);
      if (link == null) {
        setState(() {
          _suggestions = [];
          _phase = _SearchPhase.idle;
          _linkHint = "Couldn't find coordinates in that link.";
        });
        return;
      }
      setState(() {
        _suggestions = [];
        _phase = _SearchPhase.idle;
        _linkHint = '';
      });
      // Debounced like the search path. Typed rather than pasted, "18.5204,
      // 73.8567" matches as early as "18.5204,7" — applying on every keystroke
      // would fling the pin to Nigeria and burn a reverse-geocode per character
      // against Nominatim's 1 req/s policy.
      _searchDebounce = Timer(const Duration(milliseconds: 400), () {
        if (mounted) unawaited(_applyLink(link));
      });
      return;
    }

    if (_linkHint.isNotEmpty) {
      setState(() => _linkHint = '');
    }
    if (raw.length < 3) {
      // Below the server's minimum, so nothing is pending and nothing failed —
      // the panel goes away rather than claiming "no matches" for half a word.
      setState(() {
        _suggestions = [];
        _phase = _SearchPhase.idle;
        _searchError = '';
      });
      return;
    }
    _searchDebounce = Timer(
      const Duration(milliseconds: 400),
      () => unawaited(_runSearch(raw)),
    );
  }

  Future<void> _runSearch(String query) async {
    final seq = ++_searchSeq;
    setState(() => _phase = _SearchPhase.loading);
    try {
      final result = await ref
          .read(mapsRepositoryProvider)
          .autocomplete(
            query,
            sessionToken: _sessionToken,
            // Bias towards what the user is looking at, so "gate 2" finds the
            // one in this city rather than the highest-ranked one in India.
            lat: _center.latitude,
            lng: _center.longitude,
          );
      // A newer keystroke already owns the panel; this answer is stale.
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _suggestions = result.suggestions;
        _resultsFor = query;
        _searchDegraded = result.degraded;
        _searchError = '';
        _phase = result.isEmpty ? _SearchPhase.empty : _SearchPhase.results;
      });
    } catch (e) {
      if (!mounted || seq != _searchSeq) return;
      // This used to be a bare `catch (_) {}`, which left the previous query's
      // rows on screen and rendered a 502, a rejected key and a genuine miss
      // identically. A search that failed must say so and offer to try again.
      setState(() {
        _suggestions = [];
        _resultsFor = query;
        _searchError = _searchFailureMessage(e);
        _phase = _SearchPhase.error;
      });
    }
  }

  // Deliberately short and non-technical: the dispatcher can act on "try again"
  // or "check your connection", never on a Dio status code. The detail belongs
  // in the server's logs and in /maps/health, not in a modal over a map.
  static String _searchFailureMessage(Object e) {
    final text = e.toString().toLowerCase();
    if (text.contains('timeout') ||
        text.contains('socket') ||
        text.contains('connection')) {
      return "Couldn't reach the search service. Check your connection.";
    }
    return "Place search isn't responding right now.";
  }

  // Coordinates pasted as a Google Maps URL: the pin is exact, so it moves at
  // once and the address is filled in behind it, best-effort.
  Future<void> _applyLink(GoogleMapsLink link) async {
    _reverseDebounce?.cancel();
    final seq = ++_pinSeq;
    final c = LatLng(link.lat, link.lng);
    setState(() {
      _center = c;
      _placeId = ''; // a pasted link is not a Nominatim place
      _source = PickedLocationSource.googleLink;
      // Drop the old address with the old pin. Keeping it until the reverse
      // returns means a failed or empty lookup leaves the PREVIOUS location's
      // address sitting next to these coordinates, and "Use this" would save
      // that mismatched pair.
      _address = '';
    });
    _mapCtrl.move(c, 16);
    try {
      final addr = await ref
          .read(mapsRepositoryProvider)
          .reverse(c.latitude, c.longitude);
      if (!mounted || seq != _pinSeq) return;
      if (addr.isNotEmpty) {
        setState(() {
          _address = addr;
          _searchCtrl.text = addr;
        });
        _prefillName(addr);
      }
    } catch (_) {
      // keep the pasted coords even if reverse-geocode fails
    }
  }

  Future<void> _selectSuggestion(MapsSuggestion s) async {
    FocusScope.of(context).unfocus();
    // Panning does not clear the suggestion list, so a pan reverse-geocode can
    // still be pending (or in flight) when a suggestion is tapped. Take a fresh
    // ticket and cancel the pending one so the older answer cannot overwrite
    // this more authoritative pick.
    _reverseDebounce?.cancel();
    _searchDebounce?.cancel();
    final seq = ++_pinSeq;

    var address = s.text;
    var placeId = s.placeId;
    double lat;
    double lng;

    if (s.hasCoords) {
      // Already a pin: every saved gate and every Nominatim match. Free, and
      // instant — no round-trip before the map moves.
      lat = s.lat!;
      lng = s.lng!;
    } else {
      // Google returns no coordinates with a search result, so the pin has to be
      // fetched. Nothing moves until it arrives: moving first and correcting
      // afterwards would show the user a wrong location as if it were right.
      setState(() => _resolvingPlaceId = s.placeId);
      final place = await ref
          .read(mapsRepositoryProvider)
          .details(s, sessionToken: _sessionToken);
      if (!mounted) return;
      setState(() => _resolvingPlaceId = '');
      // A newer pick or pan happened while this was in flight — that one is
      // more recent and must win.
      if (seq != _pinSeq) return;
      if (place == null) {
        setState(
          () => _linkHint =
              "Couldn't get the exact location for that result. "
              'Try another one, or drop the pin yourself.',
        );
        return;
      }
      lat = place.lat;
      lng = place.lng;
      // Prefer the resolved address: the suggestion text is a display label
      // ("Vistar Logitek Pvt Ltd"), while details returns the full postal
      // address, which is what a driver needs.
      if (place.address.isNotEmpty) address = place.address;
      if (place.placeId.isNotEmpty) placeId = place.placeId;
    }

    // The session ends with the pick, whether or not it cost a details call.
    // The next search must open a new one.
    _sessionToken = const Uuid().v4();

    final c = LatLng(lat, lng);
    setState(() {
      _center = c;
      _address = address;
      _placeId = placeId;
      _suggestions = [];
      // The pick is the end of this search — the panel closes rather than
      // lingering with rows for a query the user has already answered.
      _phase = _SearchPhase.idle;
      _linkHint = '';
      _source = PickedLocationSource.search;
      _searchCtrl.text = address;
    });
    _prefillName(address);
    _mapCtrl.move(c, 15);
  }

  // Reverse-geocode the map centre after the user pans (debounced). The pin's
  // identity is dropped by the gesture itself, in onPositionChanged — not here,
  // because confirming inside this 700 ms window would otherwise hand back the
  // searched place's id attached to the panned coordinates.
  void _scheduleReverse() {
    _reverseDebounce?.cancel();
    final seq = ++_pinSeq;
    _reverseDebounce = Timer(const Duration(milliseconds: 700), () async {
      try {
        final addr = await ref
            .read(mapsRepositoryProvider)
            .reverse(_center.latitude, _center.longitude);
        if (!mounted || seq != _pinSeq) return;
        if (addr.isNotEmpty) {
          setState(() {
            _address = addr;
            _searchCtrl.text = addr;
          });
          _prefillName(addr);
        }
      } catch (_) {
        // keep the panned coords even if reverse-geocode fails
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 640),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PopupHeader(
              title: const Text('Pick location'),
              onClose: () => Navigator.pop(context),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _searchCtrl,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Search address / place, or paste a Maps link…',
                      prefixIcon: const Icon(
                        Icons.search_outlined,
                        color: AppColors.slate,
                      ),
                      suffixIcon: _phase == _SearchPhase.loading
                          ? const Padding(
                              padding: EdgeInsets.all(16),
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            )
                          : null,
                    ),
                    onChanged: _onSearchChanged,
                  ),
                  if (_linkHint.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        _linkHint,
                        style: const TextStyle(
                          fontSize: AppType.small,
                          color: AppColors.danger,
                        ),
                      ),
                    ),
                  // Only ever non-empty when this build ASKED for a Google map
                  // and did not get one. A plain OSM build says nothing, because
                  // there is nothing wrong with it — the pin is exact either way.
                  if (_mapNotice.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.info_outline,
                            size: 16,
                            color: AppColors.slate,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              _mapNotice,
                              style: const TextStyle(
                                fontSize: AppType.small,
                                color: AppColors.slate,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Stack(
                children: [
                  PickerMap(
                    controller: _mapCtrl,
                    initialCenter: _center,
                    initialZoom: 13,
                    onSurfaceChanged: (surface, notice) {
                      if (!mounted) return;
                      setState(() {
                        _surface = surface;
                        _mapNotice = notice;
                      });
                    },
                    onCameraMove: (center, hasGesture) {
                      _center = center;
                      if (!hasGesture) return;
                      // The place id AND the address belong to where the pin
                      // WAS, so both go with the drag itself rather than when
                      // the reverse-geocode returns 700 ms later. Keeping the
                      // address until then means pressing "Use this" inside
                      // that window saves the OLD location's address next to
                      // the NEW coordinates — the same mismatch _applyLink
                      // already guards against for pasted links.
                      //
                      // Self-limiting rather than debounced: after the first
                      // frame of a drag the address is empty and the id is
                      // gone, so the condition is false until the reverse
                      // refills them. One setState per stale-address cycle,
                      // not one per frame.
                      if (_placeId.isNotEmpty ||
                          _address.isNotEmpty ||
                          _source != PickedLocationSource.pin) {
                        setState(() {
                          _placeId = '';
                          _address = '';
                          _searchCtrl.text = '';
                          // The label is ours to maintain until the user takes
                          // it over; leaving a stale one would ship the old
                          // place's name as this route's From/To city.
                          if (!_nameEdited) _nameCtrl.text = '';
                          _source = PickedLocationSource.pin;
                        });
                      }
                      _scheduleReverse();
                    },
                  ),
                  // Fixed centre pin — its tip marks the chosen point.
                  const IgnorePointer(
                    child: Center(
                      child: Padding(
                        padding: EdgeInsets.only(bottom: 32),
                        child: Icon(
                          Icons.place,
                          size: 44,
                          color: AppColors.plum,
                        ),
                      ),
                    ),
                  ),
                  // OSM requires this credit; Google forbids covering its own,
                  // which it draws inside the map itself. Printing OSM's line
                  // over a Google map was therefore both wrong and a terms
                  // breach, so it is tied to the surface that actually drew.
                  if (_surface == PickerMapSurface.osm)
                    const Positioned(
                      bottom: 2,
                      right: 2,
                      child: ColoredBox(
                        color: Color(0xCCFFFFFF),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 4,
                          ),
                          child: Text(
                            '© OpenStreetMap',
                            style: TextStyle(
                              fontSize: AppType.small,
                              color: AppColors.slate,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (_phase != _SearchPhase.idle)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      // The Google map is an HtmlElementView — a real DOM node
                      // layered under the Flutter scene, whose own handlers
                      // consume mouse input over its area. Anything Flutter
                      // stacks on top of it needs this interceptor to get those
                      // events back, per google_maps_flutter_web's README;
                      // without it the results list is the one thing on this
                      // dialog that stops responding the moment the Google map
                      // starts drawing, and a drag begun on a row pans the map
                      // underneath and discards the pick.
                      //
                      // `intercepting` is off for the OSM surface, where the
                      // map is ordinary Flutter painting and an interceptor
                      // would be a pointless extra DOM node per frame.
                      child: PointerInterceptor(
                        intercepting: _surface == PickerMapSurface.google,
                        child: _SearchPanel(
                          phase: _phase,
                          suggestions: _suggestions,
                          query: _resultsFor,
                          errorText: _searchError,
                          degraded: _searchDegraded,
                          resolvingPlaceId: _resolvingPlaceId,
                          onPick: (s) => unawaited(_selectSuggestion(s)),
                          onRetry: () => unawaited(_runSearch(_resultsFor)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.line)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: _nameCtrl,
                    textInputAction: TextInputAction.done,
                    style: const TextStyle(fontSize: AppType.body),
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Name / label',
                      hintText: 'Short name for this point',
                    ),
                    onChanged: (_) => _nameEdited = true,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _address.isEmpty
                              ? 'Search, or move the map to position the pin'
                              : _address,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.slate,
                            fontSize: AppType.small,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      AppButton(
                        label: 'Cancel',
                        kind: BtnKind.ghost,
                        onPressed: () => Navigator.pop(context),
                      ),
                      const SizedBox(width: 8),
                      AppButton(
                        label: 'Use this',
                        icon: Icons.check_outlined,
                        onPressed: () => Navigator.pop(
                          context,
                          PickedLocation(
                            placeId: _placeId,
                            lat: _center.latitude,
                            lng: _center.longitude,
                            address: _address,
                            name: _nameCtrl.text.trim(),
                            source: _source,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The panel under the search box, in whichever of its four states applies.
///
/// It exists as one widget because the states have to look like one surface —
/// same width, same elevation, same place — so that switching between them
/// reads as the same panel answering, not as things appearing and vanishing.
class _SearchPanel extends StatelessWidget {
  final _SearchPhase phase;
  final List<MapsSuggestion> suggestions;
  final String query;
  final String errorText;
  final bool degraded;
  final String resolvingPlaceId;
  final ValueChanged<MapsSuggestion> onPick;
  final VoidCallback onRetry;

  const _SearchPanel({
    required this.phase,
    required this.suggestions,
    required this.query,
    required this.errorText,
    required this.degraded,
    required this.resolvingPlaceId,
    required this.onPick,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 3,
      child: Container(
        color: AppColors.white,
        constraints: const BoxConstraints(maxHeight: 240),
        child: switch (phase) {
          _SearchPhase.idle => const SizedBox.shrink(),
          _SearchPhase.loading => const _PanelMessage(
            icon: Icons.search_outlined,
            title: 'Searching…',
          ),
          _SearchPhase.error => _PanelMessage(
            icon: Icons.cloud_off_outlined,
            title: errorText,
            detail: 'You can still drop the pin on the map yourself.',
            actionLabel: 'Try again',
            onAction: onRetry,
          ),
          _SearchPhase.empty => _PanelMessage(
            icon: Icons.search_off_outlined,
            title: query.isEmpty ? 'No matches' : 'No places match “$query”',
            detail: degraded
                // The free fallback indexes places, not business listings, so
                // "not found" means something narrower than usual here. Saying
                // so is the difference between a user retrying a better query
                // and a user concluding the product is broken.
                ? 'Basic search only right now — business names may not be '
                      'found. Try a street or area, or drop the pin yourself.'
                : 'Try a street or area name, or drop the pin on the map.',
          ),
          _SearchPhase.results => _SearchResults(
            suggestions: suggestions,
            degraded: degraded,
            resolvingPlaceId: resolvingPlaceId,
            onPick: onPick,
          ),
        },
      ),
    );
  }
}

/// Loading, empty and error share this shape so the panel does not change size
/// or alignment as it moves between them.
class _PanelMessage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? detail;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _PanelMessage({
    required this.icon,
    required this.title,
    this.detail,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final action = actionLabel;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: AppColors.slate),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: AppType.body,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                if (detail != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    detail!,
                    style: const TextStyle(
                      fontSize: AppType.small,
                      color: AppColors.slate,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (action != null) ...[
            const SizedBox(width: 8),
            TextButton(onPressed: onAction, child: Text(action)),
          ],
        ],
      ),
    );
  }
}

class _SearchResults extends StatelessWidget {
  final List<MapsSuggestion> suggestions;
  final bool degraded;
  final String resolvingPlaceId;
  final ValueChanged<MapsSuggestion> onPick;

  const _SearchResults({
    required this.suggestions,
    required this.degraded,
    required this.resolvingPlaceId,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      children: [
        // Results arrived, but not from the geocoder we meant to use. Quiet,
        // because the rows are still usable — just narrower than usual.
        if (degraded)
          Container(
            width: double.infinity,
            color: AppColors.line.withValues(alpha: 0.5),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: const Text(
              'Basic search — business names may be missing',
              style: TextStyle(fontSize: AppType.small, color: AppColors.slate),
            ),
          ),
        for (final s in suggestions)
          ListTile(
            dense: true,
            // A saved gate is marked, because it is the better answer: somebody
            // already sent a vehicle there and placed this pin by hand, where a
            // search engine drops it on the front office or the postal centroid.
            leading: resolvingPlaceId == s.placeId
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.plum,
                    ),
                  )
                : Icon(
                    s.source == 'saved_place'
                        ? Icons.bookmark_outline
                        : Icons.place_outlined,
                    size: 20,
                    color: AppColors.plum,
                  ),
            title: Text(
              s.text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: AppType.body),
            ),
            subtitle: s.source == 'saved_place'
                ? const Text(
                    'Saved route location',
                    style: TextStyle(
                      fontSize: AppType.small,
                      color: AppColors.slate,
                    ),
                  )
                : null,
            // One resolve at a time: a second tap while a pin is being fetched
            // would open a race whose loser silently discards the user's choice.
            onTap: resolvingPlaceId.isEmpty ? () => onPick(s) : null,
          ),
      ],
    );
  }
}
