import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../../core/demo_listing_copy.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/request_model.dart';
import '../../core/providers.dart';
import '../../l10n/app_localizations.dart';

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
            semanticLabel: request.displayTitle(context),
            errorBuilder: (_, __, ___) => fallback,
          ),
        );
      },
    );
  }
}

/// Swipeable photo gallery for the listing detail: up to 4 photos
/// with dot indicators and a counter; tap opens a fullscreen
/// swipeable viewer with pinch zoom.
class ListingPhotoGallery extends ConsumerStatefulWidget {
  final RequestModel request;
  const ListingPhotoGallery({super.key, required this.request});

  @override
  ConsumerState<ListingPhotoGallery> createState() =>
      _ListingPhotoGalleryState();
}

class _ListingPhotoGalleryState extends ConsumerState<ListingPhotoGallery> {
  Future<List<Uint8List>>? _future;
  String? _futureForId;
  int _page = 0;
  final _controller = PageController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _openFullscreen(List<Uint8List> photos) {
    Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (ctx) => _FullscreenGallery(
        title: widget.request.displayTitle(context),
        photos: photos,
        initialPage: _page,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final request = widget.request;
    if (_futureForId != request.id) {
      _futureForId = request.id;
      _future = ref.read(photoRepositoryProvider).getPhotos(request.id);
    }
    return FutureBuilder<List<Uint8List>>(
      future: _future,
      builder: (ctx, snap) {
        final photos = snap.data ?? const <Uint8List>[];
        if (photos.isEmpty) return const SizedBox.shrink();
        return Semantics(
          label:
              '${AppLocalizations.of(ctx)!.photoGalleryLabel}: ${_page + 1} / ${photos.length}',
          child: Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: SizedBox(
                  height: request.id == 'demo-1' &&
                          request.sampleCopy(context) != null
                      ? (MediaQuery.sizeOf(context).width - 40).clamp(0, 760) /
                          2.5
                      : 260,
                  child: PageView.builder(
                    controller: _controller,
                    itemCount: photos.length,
                    onPageChanged: (i) => setState(() => _page = i),
                    itemBuilder: (c, i) => GestureDetector(
                      onTap: () => _openFullscreen(photos),
                      child: Image.memory(
                        photos[i],
                        fit: BoxFit.contain,
                        width: double.infinity,
                        semanticLabel: request.displayTitle(context),
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),
              ),
              if (photos.length > 1) ...[
                Positioned(
                  right: 10,
                  top: 10,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${_page + 1} / ${photos.length}',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 10,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < photos.length; i++)
                        Container(
                          width: i == _page ? 18 : 7,
                          height: 7,
                          margin: const EdgeInsets.symmetric(horizontal: 2.5),
                          decoration: BoxDecoration(
                            color: i == _page
                                ? Colors.white
                                : Colors.white.withOpacity(0.45),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              Positioned(
                right: 10,
                bottom: 10,
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.black45,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.fullscreen_rounded,
                      color: Colors.white, size: 18),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _FullscreenGallery extends StatefulWidget {
  final String title;
  final List<Uint8List> photos;
  final int initialPage;
  const _FullscreenGallery({
    required this.title,
    required this.photos,
    required this.initialPage,
  });

  @override
  State<_FullscreenGallery> createState() => _FullscreenGalleryState();
}

class _FullscreenGalleryState extends State<_FullscreenGallery> {
  late final PageController _controller =
      PageController(initialPage: widget.initialPage);
  late int _page = widget.initialPage;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          widget.photos.length > 1
              ? '${widget.title} · ${_page + 1} / ${widget.photos.length}'
              : widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: PageView.builder(
        controller: _controller,
        itemCount: widget.photos.length,
        onPageChanged: (i) => setState(() => _page = i),
        itemBuilder: (ctx, i) => Center(
          child: InteractiveViewer(
            minScale: 0.8,
            maxScale: 4,
            child: Image.memory(widget.photos[i], fit: BoxFit.contain),
          ),
        ),
      ),
    );
  }
}
