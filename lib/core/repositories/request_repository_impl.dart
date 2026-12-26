import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../geo.dart';
import '../models/request_model.dart';
import 'listing_cascade.dart';
import 'request_repository.dart';

class RequestRepositoryImpl implements RequestRepository {
  final _db = FirebaseFirestore.instance;

  @override
  Stream<List<RequestModel>> watchRequests() {
    // Bounded feed: newest 300 listings. Older listings fall out of
    // the home/map stream (they are expired by then in practice:
    // max lifetime 90 days); revisit with pagination at scale.
    return _db
        .collection('requests')
        .orderBy('createdAt', descending: true)
        .limit(300)
        .snapshots()
        .map((snap) => snap.docs
            .map((d) => RequestModel.fromJson(d.data(), id: d.id))
            .toList());
  }

  @override
  Future<RequestModel> createRequest({
    required String ownerId,
    required String ownerName,
    required String title,
    required String description,
    required String offerCategory,
    String subcategory = '',
    String kind = 'request',
    required int validDays,
    String locationLabel = '',
    String countryCode = '',
    String city = '',
    double? latitude,
    double? longitude,
    String rewardNote = '',
    bool ownerVerified = false,
    int capacity = 1,
    DateTime? eventAt,
    bool repeatWeekly = false,
    String communityId = '',
    String communityName = '',
  }) async {
    final doc = _db.collection('requests').doc();
    final now = DateTime.now();
    final request = RequestModel(
      id: doc.id,
      ownerId: ownerId,
      ownerName: ownerName,
      ownerVerified: ownerVerified,
      title: title,
      description: description,
      offerCategory: offerCategory,
      subcategory: subcategory,
      kind: kind,
      locationLabel: locationLabel,
      countryCode: countryCode,
      city: city,
      latitude: approximateCoordinateOrNull(latitude),
      longitude: approximateCoordinateOrNull(longitude),
      rewardNote: rewardNote,
      createdAt: now,
      expiresAt: now.add(Duration(days: validDays)),
      capacity: capacity,
      eventAt: eventAt,
      repeatWeekly: repeatWeekly,
      repeatDays: validDays,
      communityId: communityId,
      communityName: communityName,
    );
    await doc.set(request.toJson()
      ..remove('id')
      ..['participants'] = [ownerId]
      // Server timestamp the client cannot forge (rules require
      // createdAtTs == request.time on create, immutable after).
      ..['createdAtTs'] = FieldValue.serverTimestamp());
    return request;
  }

  @override
  Future<void> updateRequest(RequestModel request) async {
    // participants is managed by accept/remove flows; never let a
    // stale edit-form copy overwrite the live list.
    final data = request.toJson()
      ..remove('id')
      ..remove('participants');
    data['latitude'] = approximateCoordinateOrNull(request.latitude);
    data['longitude'] = approximateCoordinateOrNull(request.longitude);
    await _db
        .collection('requests')
        .doc(request.id)
        .set(data, SetOptions(merge: true));
  }

  @override
  Future<void> deleteRequest(String id) async {
    // Cascade applications/chats/photo best-effort so deleting a
    // listing does not orphan them (see listing_cascade.dart).
    await deleteListingCascade(
      _db,
      id,
      deleterUid: FirebaseAuth.instance.currentUser?.uid ?? '',
      isModerator: false,
    );
  }

  @override
  Future<void> setStatus(String id, String status) async {
    await _db.collection('requests').doc(id).update({'status': status});
  }

  @override
  Future<void> setParticipants(String id, List<String> participants) async {
    await _db.collection('requests').doc(id).update({'participants': participants});
  }
}