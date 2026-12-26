import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/request_model.dart';
import '../../core/providers.dart';

/// Listing photo with a caller-provided fallback (category icon
/// tile) while loading, when absent, or on error.
class ListingPhoto extends ConsumerStatefulWidget {
  final RequestModel request;
  final double width;
  final double height;
  final double borderRadius;
  final Widget fallback;
  final BoxFit fit;

  const ListingPhoto({
    super.key,
    required this.request,
    required this.width,
    required this.height,
    required this.borderRadius,
    required this.fallback,
    this.fit = BoxFit.cover,
  });

  @override
  ConsumerState<ListingPhoto> createState() => _ListingPhotoState();
}

class _ListingPhotoState extends ConsumerState<ListingPhoto> {
  // Fetch future created once per listing, not per build (builds
  // happen on every feed scroll/rebuild).
  Future<Uint8List?>? _future;
  String? _futureForId;

  @override
  Widget build(BuildContext context) {
    final request = widget.request;
    final fallback = widget.fallback;
    final width = widget.width;
    final height = widget.height;
    if (!request.hasPhoto) return fallback;
    if (_futureForId != request.id) {
      _futureForId = request.id;
      _future = ref.read(photoRepositoryProvider).getPhoto(request.id);
    }
    return FutureBuilder<Uint8List?>(
      future: _future,
      builder: (ctx, snap) {
        final bytes = snap.data;
        if (bytes == null) return fallback;
        // Decode at display size, not full photo size: cards show
        // a small tile, so a 300 KB JPEG need not become a
        // multi-megabyte bitmap. The detail header passes
        // double.infinity for width/height (Positioned.fill);
        // infinity.round() throws, which turned the whole header
        // into a grey error box and hid the photo (2026-12-26).
        final dpr = MediaQuery.devicePixelRatioOf(ctx);
        final cacheWidth = width.isFinite
            ? (width * dpr).round().clamp(1, 2048)
            : (MediaQuery.sizeOf(ctx).width * dpr).round().clamp(1, 2048);
        return ClipRRect(
          borderRadius: BorderRadius.circular(widget.borderRadius),
          child: Image.memory(
            bytes,
            width: width,
            height: height,
            cacheWidth: cacheWidth,
            fit: widget.fit,
            semanticLabel: request.title,
            errorBuilder: (_, __, ___) => fallback,
          ),
        );
      },
    );
  }
}
