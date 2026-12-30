import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../demo/demo_photo.dart';
import '../demo/demo_store.dart';
import '../lru_cache.dart';

/// Up to 4 photos per listing; the first is the card cover.
///
/// Firebase Storage needs the Blaze plan, so photos live as
/// compressed JPEGs (base64) in their own Firestore document
/// `listingPhotos/{requestId}` — separate from the listing doc so
/// feed streams never download image data. Fields: `data` (first
/// photo, the only field older app versions know), then `photo2`,
/// `photo3`, `photo4`. Rules cap each field and their total size
/// so the document stays under Firestore's 1 MiB limit; the picker
/// recompresses, which also strips EXIF/location metadata. Cards
/// load only the cover lazily; the detail gallery loads all.
abstract class PhotoRepository {
  Future<Uint8List?> getPhoto(String requestId);
  Future<List<Uint8List>> getPhotos(String requestId);
  Future<void> setPhoto(String requestId, String ownerId, Uint8List bytes);
  Future<void> setPhotos(
      String requestId, String ownerId, List<Uint8List> photos);
  Future<void> deletePhoto(String requestId);

  factory PhotoRepository.create() => DemoStore.instance.demoMode
      ? DemoPhotoRepository()
      : FirestorePhotoRepository();
}

const int kMaxListingPhotos = 4;

/// Total raw bytes the form accepts across all photos of a listing
/// (base64 inflates by 4/3; rules cap the stored total).
const int kMaxListingPhotosBytes = 700000;

const _photoFields = ['data', 'photo2', 'photo3', 'photo4'];

/// Bounded in-memory photo cache shared by both repositories
/// (keys are mode-prefixed so demo and real ids never collide).
/// At most 24 listings / ~8 MB of decoded bytes; an empty list
/// caches "this listing has no photo" so cards don't refetch.
final _cache = LruCache<String, List<Uint8List>>(
  maxEntries: 24,
  maxBytes: 8 * 1024 * 1024,
  sizeOf: (photos) => photos.fold(0, (total, b) => total + b.length),
);

class FirestorePhotoRepository implements PhotoRepository {
  FirebaseFirestore get _db => FirebaseFirestore.instance;

  // Concurrent first loads of the same listing share one fetch.
  static final _inFlight = <String, Future<List<Uint8List>>>{};

  String _key(String requestId) => 'fs:$requestId';

  @override
  Future<List<Uint8List>> getPhotos(String requestId) {
    final key = _key(requestId);
    if (_cache.containsKey(key)) return Future.value(_cache.get(key)!);
    return _inFlight.putIfAbsent(key, () async {
      try {
        final snap = await _db.collection('listingPhotos').doc(requestId).get();
        final data = snap.data() ?? const <String, dynamic>{};
        final photos = <Uint8List>[];
        for (final field in _photoFields) {
          final raw = data[field];
          if (raw is String && raw.isNotEmpty) {
            try {
              photos.add(base64Decode(raw));
            } catch (_) {
              // Skip a corrupt field; the rest still show.
            }
          }
        }
        _cache.put(key, photos);
        return photos;
      } catch (_) {
        return const <Uint8List>[];
      } finally {
        _inFlight.remove(key);
      }
    });
  }

  @override
  Future<Uint8List?> getPhoto(String requestId) async {
    final photos = await getPhotos(requestId);
    return photos.isEmpty ? null : photos.first;
  }

  @override
  Future<void> setPhotos(
      String requestId, String ownerId, List<Uint8List> photos) async {
    final capped = photos.take(kMaxListingPhotos).toList();
    if (capped.isEmpty) {
      await deletePhoto(requestId);
      return;
    }
    await _db.collection('listingPhotos').doc(requestId).set({
      'ownerId': ownerId,
      for (var i = 0; i < capped.length; i++)
        _photoFields[i]: base64Encode(capped[i]),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    _cache.put(_key(requestId), capped);
  }

  @override
  Future<void> setPhoto(String requestId, String ownerId, Uint8List bytes) =>
      setPhotos(requestId, ownerId, [bytes]);

  @override
  Future<void> deletePhoto(String requestId) async {
    await _db.collection('listingPhotos').doc(requestId).delete();
    _cache.put(_key(requestId), const []);
  }
}

class DemoPhotoRepository implements PhotoRepository {
  String _key(String requestId) => 'demo:$requestId';

  @override
  Future<List<Uint8List>> getPhotos(String requestId) async {
    final key = _key(requestId);
    if (_cache.containsKey(key)) return _cache.get(key)!;
    final raw = DemoStore.instance.listingPhotos[requestId] ?? const [];
    final photos = <Uint8List>[];
    for (final entry in raw) {
      if (requestId == 'demo-1' && entry == demoSofaPhotoBase64) {
        final data = await rootBundle.load('assets/illustrations/sofa.jpg');
        photos.add(Uint8List.sublistView(data));
        continue;
      }
      try {
        photos.add(base64Decode(entry));
      } catch (_) {}
    }
    _cache.put(key, photos);
    return photos;
  }

  @override
  Future<Uint8List?> getPhoto(String requestId) async {
    final photos = await getPhotos(requestId);
    return photos.isEmpty ? null : photos.first;
  }

  @override
  Future<void> setPhotos(
      String requestId, String ownerId, List<Uint8List> photos) async {
    final capped = photos.take(kMaxListingPhotos).toList();
    DemoStore.instance
        .setListingPhotos(requestId, capped.map(base64Encode).toList());
    _cache.put(_key(requestId), capped);
  }

  @override
  Future<void> setPhoto(String requestId, String ownerId, Uint8List bytes) =>
      setPhotos(requestId, ownerId, [bytes]);

  @override
  Future<void> deletePhoto(String requestId) async {
    DemoStore.instance.setListingPhotos(requestId, const []);
    _cache.put(_key(requestId), const []);
  }
}
