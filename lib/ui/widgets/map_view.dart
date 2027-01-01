import 'package:intl/intl.dart';
import '../../core/event_time.dart';
import '../../core/map_discovery.dart';
import 'package:flutter/material.dart';
import '../../core/demo_listing_copy.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../../core/geo.dart';
import '../../core/map_clustering.dart';
import '../../core/models/request_model.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import 'category_style.dart';
import 'category_art.dart';
import 'elver_feed.dart';
import 'listing_photo.dart';
import 'translatable_text.dart';
import '../../core/demo/demo_store.dart';

/// Real OpenStreetMap view of open listings.
///
/// Pins are placed at a deterministic approximate point around the
/// listing's city centre — never an exact address — and same-city
/// listings get separable pins.
class ListingMap extends StatefulWidget {
  final List<RequestModel> requests;
  final ValueChanged<RequestModel> onTapRequest;
  final double centerLat;
  final double centerLng;
  final String centerLabel;
  final bool feedFiltered;
  final Object? filterKey;
  final int resetVersion;
  final VoidCallback? loadMore, clearFeed;
  final bool loadingMore;

  const ListingMap({
    super.key,
    required this.requests,
    required this.onTapRequest,
    required this.centerLat,
    required this.centerLng,
    required this.centerLabel,
    this.feedFiltered = false,
    this.filterKey,
    this.resetVersion = 0,
    this.loadMore,
    this.clearFeed,
    this.loadingMore = false,
  });

  @override
  State<ListingMap> createState() => _ListingMapState();
}

class _ListingMapState extends State<ListingMap> {
  final _controller = MapController();
  String _kind = 'all';
  RequestModel? _selected;
  bool _tileError = false;
  int _tileEpoch = 0;
  double _zoom = 12;
  double _rotation = 0;
  bool _rotationLocked = false;

  /// No profile city = no invented home. The map opens on a world
  /// view instead of pretending the user lives in Eindhoven.
  bool get _hasCenter => hasAreaCoordinates(widget.centerLat, widget.centerLng);

  LatLng get _center => _hasCenter
      ? LatLng(widget.centerLat, widget.centerLng)
      : const LatLng(25, 10);

  double get _initialZoom => _hasCenter ? 12 : 3;

  MapPeriod _period = MapPeriod.all;
  String _city = '';
  bool _available = false;
  LatLngBounds? _area;
  bool _moved = false;
  bool _listOpen = false;
  final _results = ScrollController();
  @override
  void dispose() {
    _results.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(ListingMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.resetVersion != oldWidget.resetVersion) {
      _resetLocalFilters();
      _selected = null;
    }
    if (oldWidget.centerLat != widget.centerLat ||
        oldWidget.centerLng != widget.centerLng) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _recenter();
      });
    } else if (widget.feedFiltered &&
        (oldWidget.filterKey != widget.filterKey ||
            widget.resetVersion != oldWidget.resetVersion)) {
      _selected = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_results.hasClients) _results.jumpTo(0);
        if (_area == null) _fit(_visible);
      });
    }
  }

  bool get _local =>
      _area != null || _city.isNotEmpty || _period != MapPeriod.all;
  List<RequestModel> get _visible {
    if (!widget.feedFiltered) {
      return widget.requests
          .where((r) => _kind == 'all' || r.kind == _kind)
          .toList();
    }
    final list = discoverOnMap(widget.requests,
        now: DateTime.now(),
        period: _period,
        city: _city,
        available: _available);
    if (_area != null) {
      list.removeWhere((r) {
        final p = _pinPoint(r);
        return p == null || !_area!.contains(p);
      });
    }
    return list;
  }

  void _fit(List<RequestModel> list) {
    final points = list.map(_pinPoint).whereType<LatLng>().toList();
    if (points.isEmpty) return;
    if (points.every((p) => p == points.first)) {
      _controller.move(points.first, 14);
      return;
    }
    _controller.fitCamera(CameraFit.coordinates(
        coordinates: points,
        padding: const EdgeInsets.fromLTRB(40, 70, 78, 50),
        maxZoom: 15,
        minZoom: 3));
  }

  void _change(VoidCallback update, {bool fit = true}) {
    setState(() {
      _selected = null;
      update();
      if (_area == null) _moved = false;
    });
    if (_results.hasClients) _results.jumpTo(0);
    if (fit) _fit(_visible);
  }

  void _resetLocalFilters() {
    _city = '';
    _period = MapPeriod.all;
    _available = false;
    _area = null;
    _moved = false;
  }

  void _clearLocal() => _change(_resetLocalFilters);
  void _focus(RequestModel r) {
    final p = _pinPoint(r);
    if (p == null) return;
    _controller.move(p, 15);
    setState(() {
      _selected = r;
      _listOpen = false;
      if (_area != null) _moved = true;
    });
  }

  Widget _eventMenu(BuildContext context, AppLocalizations t) {
    final active = _period != MapPeriod.all;
    final label = _period == MapPeriod.week ? t.durationDays(7) : t.eventsTitle;
    final ink = active ? Colors.white : feedForeground(context);
    return PopupMenuButton<(MapPeriod, bool)>(
      tooltip: [
        t.eventsTitle,
        if (_period == MapPeriod.week) t.mapNextDays,
        if (_available) t.eventsAvailable,
      ].join(' · '),
      position: PopupMenuPosition.under,
      onSelected: (choice) => _change(() {
        _period = choice.$1;
        _available = choice.$2;
      }, fit: _area == null),
      itemBuilder: (_) => [
        for (final (period, title) in [
          (MapPeriod.all, t.categoryAll),
          (MapPeriod.events, t.eventsTitle),
          (MapPeriod.week, t.mapNextDays),
        ])
          CheckedPopupMenuItem(
              value: (period, period != MapPeriod.all && _available),
              checked: period == _period,
              child: Text(title)),
        const PopupMenuDivider(),
        CheckedPopupMenuItem(
            value: (active ? _period : MapPeriod.events, !_available),
            checked: _available,
            child: Text(t.eventsAvailable)),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
            color: active ? feedInk : AppColors.softOf(context),
            borderRadius: BorderRadius.circular(24)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(_available ? Icons.check_rounded : Icons.event_outlined,
              size: 18, color: ink),
          const SizedBox(width: 6),
          Flexible(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: ink, fontWeight: FontWeight.w700))),
          Icon(Icons.expand_more_rounded, size: 18, color: ink),
        ]),
      ),
    );
  }

  Widget _tools(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final compact = MediaQuery.sizeOf(context).width < 700;
    final cities = widget.requests
        .map((r) => r.city.trim())
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    final options = {'', ...cities, _city};
    return SizedBox(
        height: 52,
        child: Row(children: [
          if (_local)
            IconButton(
                tooltip: t.mapClearLocal,
                onPressed: _clearLocal,
                icon: const Icon(Icons.restart_alt_rounded)),
          PopupMenuButton<String>(
              tooltip: t.mapCities,
              onSelected: (v) => _change(() {
                    _city = v;
                    _area = null;
                  }),
              itemBuilder: (_) => [
                    for (final city in options)
                      CheckedPopupMenuItem(
                          value: city,
                          checked: _city == city,
                          child: Text(city.isEmpty ? t.mapCities : city))
                  ],
              child: compact
                  ? Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 10),
                      child: Row(children: [
                        Icon(Icons.location_on_rounded,
                            color: _city.isEmpty
                                ? feedOrange
                                : AppColors.primaryOf(context)),
                        if (_city.isNotEmpty &&
                            (_period == MapPeriod.all ||
                                MediaQuery.sizeOf(context).width >= 420))
                          ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 64),
                              child:
                                  Text(_city, overflow: TextOverflow.ellipsis)),
                        const Icon(Icons.expand_more, size: 17)
                      ]))
                  : Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 9),
                      decoration: BoxDecoration(
                          color: _city.isEmpty
                              ? AppColors.surfaceOf(context)
                              : feedInk,
                          borderRadius: BorderRadius.circular(20)),
                      child: Row(children: [
                        const Icon(Icons.location_on_rounded,
                            size: 17, color: feedOrange),
                        const SizedBox(width: 4),
                        Text(_city.isEmpty ? t.mapCities : _city,
                            style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: _city.isEmpty
                                    ? feedForeground(context)
                                    : Colors.white)),
                        Icon(Icons.expand_more_rounded,
                            size: 18,
                            color: _city.isEmpty
                                ? feedForeground(context)
                                : Colors.white)
                      ]))),
          const SizedBox(width: 7),
          if (compact)
            Expanded(
                child: Align(
                    alignment: Alignment.centerLeft,
                    child: _eventMenu(context, t)))
          else
            Expanded(
                child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: [
                      for (final entry in [
                        (MapPeriod.events, t.eventsTitle),
                        (MapPeriod.week, t.mapNextDays)
                      ])
                        Padding(
                            padding: const EdgeInsets.only(right: 7),
                            child: FilterChip(
                                showCheckmark: false,
                                avatar: Icon(
                                    entry.$1 == MapPeriod.events
                                        ? Icons.event_outlined
                                        : Icons.date_range_rounded,
                                    size: 17,
                                    color: _period == entry.$1
                                        ? Colors.white
                                        : AppColors.primaryOf(context)),
                                selectedColor: feedInk,
                                label: Text(entry.$2,
                                    style: TextStyle(
                                        color: _period == entry.$1
                                            ? Colors.white
                                            : feedForeground(context))),
                                selected: _period == entry.$1,
                                onSelected: (yes) => _change(() {
                                      _period = yes ? entry.$1 : MapPeriod.all;
                                      if (!yes) _available = false;
                                    }, fit: _area == null))),
                      if (_period != MapPeriod.all)
                        FilterChip(
                            label: Text(t.eventsAvailable),
                            selected: _available,
                            onSelected: (v) => _change(() => _available = v,
                                fit: _area == null)),
                    ]))),
          IconButton(
              tooltip: t.mapFit,
              onPressed: () => _change(() => _area = null),
              icon: const Icon(Icons.zoom_out_map_rounded))
        ]));
  }

  String _summary(BuildContext ctx, RequestModel r) {
    final t = AppLocalizations.of(ctx)!;
    final when = r.isGroup ? eventStart(r.description) : null;
    final place = r.city.isNotEmpty ? r.city : r.locationLabel;
    final distance = areaDistanceKm(widget.centerLat, widget.centerLng, r);
    return [
      if (r.isGroup)
        when == null
            ? t.eventUndated
            : DateFormat.MMMd(t.localeName).add_Hm().format(when)
      else
        localizedCategory(ctx, r.offerCategory),
      if (place.isNotEmpty) place,
      if (distance != null) _distanceLabel(t, distance),
      if (_pinPoint(r) == null) t.mapNoPin,
      if (r.isGroup && r.capacity > 0)
        r.isFull
            ? t.groupFull
            : '${t.eventFree} · ${r.capacity - r.acceptedCount}'
    ].join(' · ');
  }

  String _emptyLabel(AppLocalizations t) {
    if (_period != MapPeriod.all) return t.eventEmpty;
    return _local || widget.clearFeed != null
        ? t.mapNoMatches
        : t.mapNoListings;
  }

  Widget _rows(BuildContext ctx, List<RequestModel> list,
      {bool modal = false, bool compact = false}) {
    final t = AppLocalizations.of(ctx)!;
    void run(VoidCallback action) {
      if (modal) Navigator.pop(ctx);
      action();
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(children: [
            Expanded(
                child: Text(t.mapListingsCount(list.length),
                    style: TextStyle(
                        color: feedForeground(ctx),
                        fontWeight: FontWeight.w900,
                        fontSize: 19))),
            if (compact)
              TextButton.icon(
                  onPressed: () => setState(() => _listOpen = false),
                  icon: const Icon(Icons.map_outlined),
                  label: Text(t.navMap)),
          ])),
      Expanded(
          child: ListView.builder(
              controller: modal ? null : _results,
              primary: false,
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
              itemCount: list.length + 1,
              itemBuilder: (_, i) {
                if (i == list.length) {
                  return Column(children: [
                    if (list.isEmpty)
                      Padding(
                          padding: const EdgeInsets.all(14),
                          child: Text(_emptyLabel(t))),
                    if (_local)
                      TextButton(
                          onPressed: () => run(_clearLocal),
                          child: Text(t.mapClearLocal)),
                    if (widget.clearFeed != null)
                      TextButton(
                          onPressed: () => run(widget.clearFeed!),
                          child: Text(t.clearAllFilters)),
                    if (widget.loadMore != null)
                      OutlinedButton(
                          onPressed: widget.loadingMore
                              ? null
                              : () => run(widget.loadMore!),
                          child: Text(t.arrivalMore))
                  ]);
                }
                final r = list[i];
                return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Material(
                        color: _selected?.id == r.id
                            ? Color.alphaBlend(feedOrange.withAlpha(38),
                                AppColors.surfaceOf(ctx))
                            : AppColors.surfaceOf(ctx),
                        borderRadius: BorderRadius.circular(18),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                            contentPadding:
                                const EdgeInsets.only(left: 10, right: 4),
                            leading: _MapArt(r),
                            title: Text(r.displayTitle(ctx),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: feedForeground(ctx),
                                    fontSize: 15)),
                            subtitle: Text(_summary(ctx, r),
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.mutedOf(ctx))),
                            trailing: _pinPoint(r) == null
                                ? null
                                : IconButton(
                                    tooltip: t.mapFocus,
                                    icon: Icon(
                                        _selected?.id == r.id
                                            ? Icons.location_on
                                            : Icons.location_on_outlined,
                                        color: AppColors.primaryOf(ctx)),
                                    onPressed: () => run(() => _focus(r))),
                            onTap: () => run(() => widget.onTapRequest(r)))));
              }))
    ]);
  }

  /// Null when the listing has no usable coordinates: such pins
  /// are skipped rather than dumped on a default city.
  LatLng? _areaCentre(RequestModel r) {
    final area = listingArea(r);
    return area == null ? null : LatLng(area.lat, area.lng);
  }

  LatLng? _pinPoint(RequestModel r) {
    final centre = _areaCentre(r);
    if (centre == null) return null;
    final approx = approximatePoint(r.id, centre.latitude, centre.longitude);
    return LatLng(approx.lat, approx.lng);
  }

  void _recenter() {
    _controller.move(_center, _initialZoom);
    // Recenter also resets rotation to north-up, like Google Maps.
    // (flutter_map is 2D: rotation exists, tilt does not.)
    _controller.rotate(0);
    setState(() {
      _selected = null;
      _area = null;
      _moved = false;
      _zoom = _initialZoom;
      _rotation = 0;
    });
  }

  void _resetNorth() {
    _controller.rotate(0);
    setState(() => _rotation = 0);
  }

  /// Locking rotation also snaps back to north-up, so "locked"
  /// always means the familiar north-up map.
  void _toggleRotationLock() {
    setState(() => _rotationLocked = !_rotationLocked);
    if (_rotationLocked) _resetNorth();
  }

  /// Screen-reader / list alternative to the pins: every visible
  /// listing as a tappable row.
  void _showList(List<RequestModel> visible) {
    showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        isScrollControlled: true,
        backgroundColor: feedSurface(context),
        builder: (ctx) => SafeArea(
            child: SizedBox(
                height: MediaQuery.sizeOf(ctx).height * .74,
                child: _rows(ctx, visible, modal: true))));
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    if (!widget.feedFiltered) return _canvas(context, visible, false);
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 825;
      return Column(children: [
        if (box.maxHeight > 265) _tools(context),
        Expanded(
            child:
                Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
              child: Stack(fit: StackFit.expand, children: [
            ExcludeSemantics(
                excluding: !wide && _listOpen,
                child: _canvas(context, visible, wide)),
            if (!wide && _listOpen)
              Material(
                  color: feedSurface(context),
                  child: _rows(context, visible, compact: true)),
          ])),
          if (wide) ...[
            const SizedBox(width: 12),
            SizedBox(width: 350, child: _rows(context, visible))
          ]
        ]))
      ]);
    });
  }

  Widget _canvas(BuildContext context, List<RequestModel> visible, bool wide) {
    final l10n = AppLocalizations.of(context)!;
    final selected = visible.where((r) => r.id == _selected?.id).firstOrNull;
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Stack(
        children: [
          FlutterMap(
            mapController: _controller,
            options: MapOptions(
              initialCenter: _center,
              onMapReady: () {
                if (widget.feedFiltered &&
                    (!_hasCenter || widget.filterKey != null) &&
                    visible.isNotEmpty) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && _area == null) _fit(_visible);
                  });
                }
              },
              initialZoom: _initialZoom,
              minZoom: 3,
              maxZoom: 18,
              // Rotation lock: drop the rotate gesture flag while
              // keeping pan/pinch/double-tap zoom.
              interactionOptions: InteractionOptions(
                flags: _rotationLocked
                    ? InteractiveFlag.all & ~InteractiveFlag.rotate
                    : InteractiveFlag.all,
              ),
              onTap: (_, __) => setState(() => _selected = null),
              onPositionChanged: (camera, gesture) {
                if (!mounted) return;
                if ((gesture || (camera.zoom - _zoom).abs() > 0.01) &&
                    _area != null &&
                    !_moved) {
                  setState(() => _moved = true);
                }
                if ((camera.zoom - _zoom).abs() > 0.01 ||
                    (camera.rotation - _rotation).abs() > 0.1) {
                  setState(() {
                    _zoom = camera.zoom;
                    _rotation = camera.rotation;
                  });
                }
              },
            ),
            children: [
              TileLayer(
                key: ValueKey('tiles-$_tileEpoch'),
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.elver',
                maxNativeZoom: 19,
                errorTileCallback: (tile, error, stackTrace) {
                  if (!_tileError && mounted) {
                    setState(() => _tileError = true);
                  }
                },
              ),
              MarkerLayer(
                markers: [
                  if (_hasCenter)
                    Marker(
                      point: _center,
                      width: 44,
                      height: 44,
                      child: Semantics(
                        label: l10n.mapYourArea,
                        child: Center(
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: AppColors.primaryDark,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 3),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.25),
                                  blurRadius: 8,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: const Icon(Icons.home_rounded,
                                color: Colors.white, size: 16),
                          ),
                        ),
                      ),
                    ),
                  // Pins cluster into counted groups at low zoom
                  // and separate as the user zooms in (pure-Dart
                  // grid clustering, core/map_clustering.dart).
                  for (final cluster in clusterPins<RequestModel>(
                    visible,
                    zoom: _zoom,
                    pointOf: (r) {
                      final point = _pinPoint(r);
                      return point == null
                          ? null
                          : (lat: point.latitude, lng: point.longitude);
                    },
                  ))
                    if (cluster.isCluster)
                      Marker(
                        point: LatLng(cluster.lat, cluster.lng),
                        width: 52,
                        height: 52,
                        child: Semantics(
                          button: true,
                          label: l10n.mapClusterCount(cluster.items.length),
                          child: GestureDetector(
                            onTap: () {
                              final target =
                                  (_zoom + 2).clamp(3, 18).toDouble();
                              _controller.move(
                                  LatLng(cluster.lat, cluster.lng), target);
                              setState(() => _zoom = target);
                            },
                            child: Center(
                              child: Container(
                                width: 46,
                                height: 46,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: AppColors.primary,
                                  shape: BoxShape.circle,
                                  border:
                                      Border.all(color: Colors.white, width: 3),
                                  boxShadow: [
                                    BoxShadow(
                                      color:
                                          AppColors.primary.withOpacity(0.45),
                                      blurRadius: 10,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                ),
                                child: Text('${cluster.items.length}',
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800)),
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      Marker(
                        point: LatLng(cluster.lat, cluster.lng),
                        width: 48,
                        height: 48,
                        child: Semantics(
                          button: true,
                          label: l10n.mapPinLabel(
                            cluster.items.single.displayTitle(context),
                            cluster.items.single.city.isNotEmpty
                                ? cluster.items.single.city
                                : cluster.items.single.locationLabel,
                          ),
                          selected: selected?.id == cluster.items.single.id,
                          child: GestureDetector(
                            onTap: () => _focus(cluster.items.single),
                            child: _Pin(
                              request: cluster.items.single,
                              selected: selected?.id == cluster.items.single.id,
                            ),
                          ),
                        ),
                      ),
                ],
              ),
              const RichAttributionWidget(
                attributions: [
                  TextSourceAttribution('OpenStreetMap contributors'),
                ],
              ),
            ],
          ),
          if (widget.feedFiltered)
            Positioned(
                top: 10,
                left: 10,
                right: 68,
                child: Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(spacing: 6, runSpacing: 4, children: [
                      if (!wide)
                        FilledButton.icon(
                            onPressed: () {
                              FocusScope.of(context).unfocus();
                              setState(() => _listOpen = true);
                            },
                            style: FilledButton.styleFrom(
                                backgroundColor: feedInk,
                                foregroundColor: Colors.white,
                                elevation: 3,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 11)),
                            icon: const Icon(Icons.format_list_bulleted_rounded,
                                size: 18),
                            label: Text(l10n.mapListingsCount(visible.length),
                                overflow: TextOverflow.ellipsis)),
                      FilledButton.icon(
                          style: FilledButton.styleFrom(
                              backgroundColor: _area == null
                                  ? AppColors.surfaceOf(context)
                                  : feedInk,
                              foregroundColor: _area == null
                                  ? feedForeground(context)
                                  : Colors.white,
                              elevation: 3,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 11)),
                          onPressed: () => _change(() {
                                _area = _area == null || _moved
                                    ? _controller.camera.visibleBounds
                                    : null;
                                _moved = false;
                              }, fit: false),
                          icon: Icon(
                              _area == null || _moved
                                  ? Icons.crop_free_rounded
                                  : Icons.close,
                              size: 17),
                          label: Text(_area == null
                              ? l10n.mapAreaOnly
                              : _moved
                                  ? l10n.mapUpdateArea
                                  : l10n.mapResetArea))
                    ])))
          else
            Positioned(
              top: 12,
              left: 12,
              right: 12,
              child: Row(
                children: [
                  _KindChip(
                    label: l10n.categoryAll,
                    selected: _kind == 'all',
                    onTap: () => setState(() => _kind = 'all'),
                  ),
                  const SizedBox(width: 8),
                  _KindChip(
                    label: l10n.filterRequests,
                    selected: _kind == 'request',
                    onTap: () => setState(() => _kind = 'request'),
                  ),
                  const SizedBox(width: 8),
                  _KindChip(
                    label: l10n.filterOffers,
                    selected: _kind == 'offer',
                    onTap: () => setState(() => _kind = 'offer'),
                  ),
                  const Spacer(),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceOf(context).withOpacity(0.95),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      l10n.mapListingsCount(visible.length),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textOf(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Positioned(
            right: 12,
            top: widget.feedFiltered ? 12 : 64,
            bottom: 42,
            child: SingleChildScrollView(
                primary: false,
                child: Column(
                  children: [
                    // Compass is always visible (dimmed at north,
                    // highlighted when rotated) so users can find the
                    // reset-north action before they need it.
                    _MapButton(
                      icon: Icons.navigation_rounded,
                      tooltip: l10n.mapResetNorth,
                      onTap: _resetNorth,
                      iconRotationDeg: -_rotation,
                      highlighted: _rotation.abs() > 0.5,
                      dimmed: _rotation.abs() <= 0.5,
                    ),
                    const SizedBox(height: 8),
                    _MapButton(
                      icon: _rotationLocked
                          ? Icons.lock_rounded
                          : Icons.lock_open_rounded,
                      tooltip: _rotationLocked
                          ? l10n.mapUnlockRotation
                          : l10n.mapLockRotation,
                      onTap: _toggleRotationLock,
                      highlighted: _rotationLocked,
                    ),
                    const SizedBox(height: 8),
                    _MapButton(
                      icon: Icons.my_location_rounded,
                      tooltip: l10n.mapYourArea,
                      onTap: _recenter,
                    ),
                    const SizedBox(height: 8),
                    _MapButton(
                      icon: Icons.add_rounded,
                      tooltip: l10n.mapZoomIn,
                      onTap: () => _controller.move(_controller.camera.center,
                          (_controller.camera.zoom + 1).clamp(3, 18)),
                    ),
                    const SizedBox(height: 8),
                    _MapButton(
                      icon: Icons.remove_rounded,
                      tooltip: l10n.mapZoomOut,
                      onTap: () => _controller.move(_controller.camera.center,
                          (_controller.camera.zoom - 1).clamp(3, 18)),
                    ),
                    if (!widget.feedFiltered) ...[
                      const SizedBox(height: 8),
                      _MapButton(
                        icon: Icons.list_rounded,
                        tooltip: l10n.mapListView,
                        onTap: () => _showList(visible),
                      ),
                    ],
                  ],
                )),
          ),
          if (_tileError)
            Positioned(
              left: 16,
              // Leave the right button column uncovered.
              right: 68,
              top: widget.feedFiltered && !wide ? 110 : 64,
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceOf(context).withOpacity(0.97),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.12),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Icon(Icons.cloud_off_outlined,
                        color: AppColors.amberOf(context), size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(l10n.mapTilesFailed,
                          style: TextStyle(
                              fontSize: 12.5,
                              height: 1.35,
                              color: AppColors.textOf(context))),
                    ),
                    IconButton(
                      tooltip: l10n.commonRetry,
                      onPressed: () => setState(() {
                        _tileError = false;
                        _tileEpoch++;
                      }),
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ],
                ),
              ),
            ),
          if (visible.isEmpty)
            Positioned(
              left: 16,
              right: 16,
              bottom: 28,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surfaceOf(context).withOpacity(0.97),
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.12),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    const Icon(Icons.map_outlined,
                        color: AppColors.primary, size: 26),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _emptyLabel(l10n),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textOf(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else if (selected != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 24,
              child: _SelectedCard(
                illustrated: widget.feedFiltered,
                request: selected,
                distanceKm: areaDistanceKm(
                    widget.centerLat, widget.centerLng, selected),
                onTap: () => widget.onTapRequest(selected),
              ),
            )
          else if (widget.feedFiltered || widget.centerLabel.isNotEmpty)
            Positioned(
              left: 12,
              right: 52,
              bottom: 24,
              child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceOf(context).withOpacity(0.95),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.privacy_tip_outlined,
                            size: 14, color: AppColors.primary),
                        const SizedBox(width: 6),
                        Flexible(
                            child: Text(
                          [
                            if (widget.centerLabel.isNotEmpty &&
                                _city.isEmpty &&
                                _area == null)
                              widget.centerLabel,
                            l10n.mapApproximateArea
                          ].join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textOf(context),
                          ),
                        )),
                      ],
                    ),
                  )),
            ),
        ],
      ),
    );
  }
}

class _Pin extends StatelessWidget {
  final RequestModel request;
  final bool selected;
  const _Pin({required this.request, required this.selected});

  @override
  Widget build(BuildContext context) {
    final style = categoryStyle(request.offerCategory);
    final color = request.isGroup
        ? const Color(0xff644691)
        : request.isOffer
            ? const Color(0xff105b49)
            : const Color(0xffb7480e);
    final size = selected ? 46.0 : 40.0;
    return Center(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: selected ? 3.5 : 2.5),
          boxShadow: [
            BoxShadow(
              color: color.withOpacity(0.45),
              blurRadius: selected ? 14 : 9,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Icon(request.isGroup ? Icons.event_rounded : style.icon,
            color: Colors.white, size: selected ? 23 : 20),
      ),
    );
  }
}

class _KindChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _KindChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.primary
                : AppColors.surfaceOf(context).withOpacity(0.95),
            borderRadius: BorderRadius.circular(999),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.10),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : AppColors.textOf(context),
            ),
          ),
        ),
      ),
    );
  }
}

class _MapButton extends StatelessWidget {
  final IconData icon;
  final String? tooltip;
  final VoidCallback onTap;

  /// Rotates the icon itself (compass needle pointing north).
  final double iconRotationDeg;

  /// Amber fill: compass while rotated, lock while locked.
  final bool highlighted;

  /// Faded at rest (compass already pointing north).
  final bool dimmed;
  const _MapButton({
    required this.icon,
    this.tooltip,
    required this.onTap,
    this.iconRotationDeg = 0,
    this.highlighted = false,
    this.dimmed = false,
  });

  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: highlighted
          ? AppColors.amber
          : AppColors.surfaceOf(context).withOpacity(0.97),
      shape: const CircleBorder(),
      elevation: 3,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Transform.rotate(
            angle: iconRotationDeg * 3.141592653589793 / 180,
            child: Icon(icon,
                color: highlighted
                    ? AppColors.primaryDark
                    : AppColors.primaryOf(context),
                size: 21),
          ),
        ),
      ),
    );
    final faded = dimmed ? Opacity(opacity: 0.55, child: button) : button;
    if (tooltip == null) return faded;
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(message: tooltip!, child: faded),
    );
  }
}

class _MapArt extends StatelessWidget {
  const _MapArt(this.request);
  final RequestModel request;
  @override
  Widget build(BuildContext context) {
    final fallback = CategoryArt(request.offerCategory, size: 52);
    if (request.hasPhoto) {
      return ListingPhoto(
          request: request,
          width: 52,
          height: 52,
          borderRadius: 13,
          fallback: fallback);
    }
    if (isGrocerySample(request)) {
      return ClipRRect(
          borderRadius: BorderRadius.circular(13),
          child: Image.asset('assets/illustrations/groceries.jpg',
              width: 52, height: 52, fit: BoxFit.cover));
    }
    return fallback;
  }
}

String _distanceLabel(AppLocalizations t, double km) => km < 1
    ? t.mapDistanceKm('<1')
    : '≈ ${t.mapDistanceKm(NumberFormat(km < 10 ? '0.0' : '0', t.localeName).format(km))}';

class _SelectedCard extends StatelessWidget {
  final bool illustrated;
  final RequestModel request;
  final double? distanceKm;
  final VoidCallback onTap;
  const _SelectedCard({
    required this.illustrated,
    required this.request,
    required this.distanceKm,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final style = categoryStyle(request.offerCategory);
    final start = request.isGroup ? eventStart(request.description) : null;
    final location = request.countryCode.isNotEmpty
        ? '${request.city}, ${request.countryCode}'
        : request.locationLabel;
    return Material(
      color: AppColors.surfaceOf(context).withOpacity(0.98),
      borderRadius: BorderRadius.circular(20),
      elevation: 6,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              if (illustrated)
                _MapArt(request)
              else
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: style.gradient,
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(style.icon, color: Colors.white, size: 24),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (request.sampleCopy(context) == null &&
                        DemoStore.instance.translateMessages)
                      TranslatableText(
                        original: request.title,
                        maxLines: 1,
                        showLoading: false,
                        mutedColor: AppColors.mutedOf(context),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textOf(context),
                        ),
                      )
                    else
                      Text(
                        request.displayTitle(context),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textOf(context),
                        ),
                      ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        if (request.isGroup)
                          start == null
                              ? l10n.eventUndated
                              : DateFormat.MMMd(l10n.localeName)
                                  .add_Hm()
                                  .format(start)
                        else
                          request.isOffer
                              ? l10n.filterOffers
                              : l10n.filterRequests,
                        if (!request.isGroup)
                          localizedCategory(context, request.offerCategory),
                        if (location.isNotEmpty) location,
                        if (distanceKm != null && distanceKm! >= 0.1)
                          _distanceLabel(l10n, distanceKm!),
                      ].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.mutedOf(context),
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: AppColors.primary),
            ],
          ),
        ),
      ),
    );
  }
}
