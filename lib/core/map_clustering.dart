import 'dart:math' as math;

/// Dependency-free map pin clustering (Package C).
///
/// Pins are grouped into a lat/lng grid whose cell shrinks as the
/// user zooms in, so same-city listings collapse into one counted
/// cluster at city zoom and separate as you zoom closer. Pure and
/// unit-tested; the map widget only renders the result.
class MapCluster<T> {
  final double lat;
  final double lng;
  final List<T> items;
  const MapCluster(this.lat, this.lng, this.items);
  bool get isCluster => items.length > 1;
}

/// Grid cell size in degrees for [zoom]. At zoom 12 (city) a cell
/// is ~0.01° (~1.1 km); each zoom level halves it, matching tile
/// scaling. Zoomed far out, whole regions collapse.
double clusterCellDegrees(double zoom) {
  final z = zoom.clamp(3, 18);
  return 40.0 / math.pow(2, z);
}

/// Groups [items] by grid cell. [pointOf] returns null for items
/// without usable coordinates (skipped). Cluster position is the
/// centroid of its pins. Order is stable: clusters appear in the
/// order their first item was seen.
List<MapCluster<T>> clusterPins<T>(
  List<T> items, {
  required ({double lat, double lng})? Function(T item) pointOf,
  required double zoom,
}) {
  final cell = clusterCellDegrees(zoom);
  final cells = <String, List<(T, double, double)>>{};
  for (final item in items) {
    final point = pointOf(item);
    if (point == null) continue;
    final key =
        '${(point.lat / cell).floor()}:${(point.lng / cell).floor()}';
    cells.putIfAbsent(key, () => []).add((item, point.lat, point.lng));
  }
  return [
    for (final group in cells.values)
      MapCluster(
        group.map((g) => g.$2).reduce((a, b) => a + b) / group.length,
        group.map((g) => g.$3).reduce((a, b) => a + b) / group.length,
        [for (final g in group) g.$1],
      ),
  ];
}
