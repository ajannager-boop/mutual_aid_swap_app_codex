import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../core/repositories/photo_repository.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import 'elver_feed.dart';

class ListingGalleryEditor extends StatefulWidget {
  final List<Uint8List> photos;
  final bool busy, isNew;
  final VoidCallback pick;
  final ValueChanged<List<Uint8List>> change;
  const ListingGalleryEditor(
      {super.key,
      required this.photos,
      required this.pick,
      required this.change,
      required this.busy,
      required this.isNew});
  @override
  State<ListingGalleryEditor> createState() => _GalleryState();
}

class _GalleryState extends State<ListingGalleryEditor> {
  List<Uint8List>? previous;
  int index = 0;
  void _update(List<Uint8List> next, {bool removing = false}) {
    setState(() {
      previous = removing ? List.of(widget.photos) : null;
      index = 0;
    });
    widget.change(next);
  }

  @override
  void didUpdateWidget(ListingGalleryEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.photos.length > oldWidget.photos.length ||
        widget.photos.isEmpty &&
            oldWidget.photos.isEmpty &&
            widget.photos != oldWidget.photos) {
      previous = null;
    }
    if (index >= widget.photos.length) index = 0;
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final photos = widget.photos;
    final used = photos.fold<int>(0, (sum, p) => sum + p.length);
    return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: feedSurface(context),
            border: Border.all(color: AppColors.borderOf(context)),
            borderRadius: BorderRadius.circular(20)),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
                child: Text(t.photosLabel,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: feedForeground(context)))),
            Text('${photos.length}/$kMaxListingPhotos')
          ]),
          const SizedBox(height: 8),
          if (photos.isNotEmpty) ...[
            Stack(children: [
              ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.memory(photos[index],
                      width: double.infinity,
                      height: 174,
                      fit: BoxFit.cover,
                      gaplessPlayback: true)),
              if (index == 0)
                Positioned(
                    left: 8,
                    top: 8,
                    child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                            color: feedInk,
                            borderRadius: BorderRadius.circular(16)),
                        child: Text(t.coverImage,
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700)))),
              Positioned(
                  right: 4,
                  top: 4,
                  child: IconButton.filled(
                      tooltip: t.removePhoto,
                      style: IconButton.styleFrom(
                          backgroundColor: Colors.black87,
                          foregroundColor: Colors.white),
                      onPressed: widget.busy
                          ? null
                          : () => _update([...photos]..removeAt(index),
                              removing: true),
                      icon: const Icon(Icons.delete_outline_rounded)))
            ]),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (var i = 0; i < photos.length; i++)
                Semantics(
                    button: true,
                    selected: i == index,
                    label: '${t.photoGalleryLabel} ${i + 1}',
                    child: InkWell(
                        onTap: () => setState(() => index = i),
                        child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                                border: Border.all(
                                    width: 2,
                                    color: i == index
                                        ? feedOrange
                                        : Colors.transparent),
                                borderRadius: BorderRadius.circular(12)),
                            child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.memory(photos[i],
                                    height: 43,
                                    width: 43,
                                    fit: BoxFit.cover)))))
            ]),
            if (index > 0)
              TextButton.icon(
                  onPressed: widget.busy
                      ? null
                      : () {
                          final next = [...photos];
                          final cover = next.removeAt(index);
                          _update([cover, ...next]);
                        },
                  icon: const Icon(Icons.star_outline_rounded),
                  label: Text(t.makeCover)),
            const SizedBox(height: 6),
            LinearProgressIndicator(
                value: used / kMaxListingPhotosBytes,
                minHeight: 4,
                borderRadius: BorderRadius.circular(6)),
            Text(
                '${(used / 1000).ceil()} / ${kMaxListingPhotosBytes ~/ 1000} KB',
                textAlign: TextAlign.end,
                style:
                    TextStyle(fontSize: 12, color: AppColors.mutedOf(context))),
          ],
          if (previous != null)
            TextButton.icon(
                onPressed: widget.busy ? null : () => _update(previous!),
                icon: const Icon(Icons.undo),
                label: Text(t.photoRestore)),
          if (photos.length < kMaxListingPhotos)
            OutlinedButton.icon(
                onPressed: widget.busy ? null : widget.pick,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: Text(t.addPhoto)),
          if (widget.busy) const LinearProgressIndicator(),
          const SizedBox(height: 6),
          Text(
              photos.isNotEmpty && widget.isNew
                  ? t.photoDraftNote
                  : t.photoAdvice,
              style: TextStyle(
                  height: 1.35,
                  fontSize: 12,
                  color: AppColors.mutedOf(context)))
        ]));
  }
}
