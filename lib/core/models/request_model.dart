import '../categories.dart';
import '../model_parse.dart';

class RequestModel {
  final String id;
  final String ownerId;
  final String ownerName;
  final bool ownerVerified;
  final String title;
  final String description;
  final String offerCategory;
  final String subcategory; // sub-skill code, '' if unspecified
  final String kind; // request | offer
  final String status; // open | accepted | completed | expired
  final String locationLabel; // display city name
  final String countryCode; // ISO alpha-2, '' if unknown
  final String city;
  final double? latitude;
  final double? longitude;
  final String rewardNote;
  final DateTime createdAt;
  final DateTime expiresAt;
  final int capacity; // 1 = one-to-one, >1 = group activity
  final DateTime? eventAt;
  final List<String> participants; // owner + accepted applicants
  final bool hasPhoto;
  /// 0-4 listing photos; the first is the card cover. Legacy docs
  /// only carry [hasPhoto], which reads as photoCount 1.
  final int photoCount;
  final bool repeatWeekly; // auto-republish on expiry (offers/groups)
  final int repeatDays; // lifetime to reuse when republishing

  /// Community this listing was posted to ('' = general feed only).
  /// [communityName] is denormalized for card/detail display; the
  /// rules verify it matches the community doc when the id is set
  /// or changed, and that the poster is a member.
  final String communityId;
  final String communityName;

  RequestModel({
    required this.id,
    required this.ownerId,
    this.ownerName = 'Demo Kullanıcı',
    this.ownerVerified = false,
    required this.title,
    required this.description,
    required String offerCategory,
    String subcategory = '',
    this.kind = 'request',
    this.status = 'open',
    this.locationLabel = '',
    this.countryCode = '',
    this.city = '',
    this.latitude,
    this.longitude,
    this.rewardNote = '',
    DateTime? createdAt,
    required this.expiresAt,
    this.capacity = 1,
    this.eventAt,
    List<String>? participants,
    bool hasPhoto = false,
    int? photoCount,
    this.repeatWeekly = false,
    this.repeatDays = 0,
    this.communityId = '',
    this.communityName = '',
  })  : offerCategory = categoryCode(offerCategory),
        subcategory = kSkillCategory[subcategory] == categoryCode(offerCategory)
            ? subcategory
            : '',
        participants = participants ?? const [],
        photoCount = _photoCount(photoCount, hasPhoto),
        hasPhoto = _photoCount(photoCount, hasPhoto) > 0,
        createdAt = createdAt ?? DateTime.now();

  static int _photoCount(int? count, bool hasPhoto) =>
      (count ?? (hasPhoto ? 1 : 0)).clamp(0, 4);

  bool get isOpen => status == 'open';
  bool get isOffer => kind == 'offer';
  bool get isGroup => capacity > 1;
  int get acceptedCount => participants.where((p) => p != ownerId).length;
  bool get isFull => acceptedCount >= capacity;
  bool get isExpired => expiresAt.isBefore(DateTime.now());
  int get daysLeft => expiresAt.difference(DateTime.now()).inDays;

  RequestModel copyWith({
    String? id,
    String? ownerId,
    String? ownerName,
    bool? ownerVerified,
    String? title,
    String? description,
    String? offerCategory,
    String? subcategory,
    String? kind,
    String? status,
    String? locationLabel,
    String? countryCode,
    String? city,
    double? latitude,
    double? longitude,
    String? rewardNote,
    DateTime? createdAt,
    DateTime? expiresAt,
    int? capacity,
    DateTime? eventAt,
    bool clearEventAt = false,
    List<String>? participants,
    bool? hasPhoto,
    int? photoCount,
    bool? repeatWeekly,
    int? repeatDays,
    String? communityId,
    String? communityName,
  }) {
    return RequestModel(
      id: id ?? this.id,
      ownerId: ownerId ?? this.ownerId,
      ownerName: ownerName ?? this.ownerName,
      ownerVerified: ownerVerified ?? this.ownerVerified,
      title: title ?? this.title,
      description: description ?? this.description,
      offerCategory: offerCategory ?? this.offerCategory,
      subcategory: subcategory ?? this.subcategory,
      kind: kind ?? this.kind,
      status: status ?? this.status,
      locationLabel: locationLabel ?? this.locationLabel,
      countryCode: countryCode ?? this.countryCode,
      city: city ?? this.city,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      rewardNote: rewardNote ?? this.rewardNote,
      createdAt: createdAt ?? this.createdAt,
      expiresAt: expiresAt ?? this.expiresAt,
      capacity: capacity ?? this.capacity,
      eventAt: clearEventAt ? null : (eventAt ?? this.eventAt),
      participants: participants ?? this.participants,
      hasPhoto: hasPhoto ?? this.hasPhoto,
      photoCount: photoCount ??
          (hasPhoto == null
              ? this.photoCount
              : (hasPhoto ? (this.photoCount == 0 ? 1 : this.photoCount) : 0)),
      repeatWeekly: repeatWeekly ?? this.repeatWeekly,
      repeatDays: repeatDays ?? this.repeatDays,
      communityId: communityId ?? this.communityId,
      communityName: communityName ?? this.communityName,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'ownerId': ownerId,
        'ownerName': ownerName,
        'ownerVerified': ownerVerified,
        'title': title,
        'description': description,
        'offerCategory': offerCategory,
        'subcategory': subcategory,
        'kind': kind,
        'status': status,
        'locationLabel': locationLabel,
        'countryCode': countryCode,
        'city': city,
        'latitude': latitude,
        'longitude': longitude,
        'rewardNote': rewardNote,
        'createdAt': createdAt.toIso8601String(),
        'expiresAt': expiresAt.toIso8601String(),
        'capacity': capacity,
        'eventAt': eventAt?.toIso8601String(),
        'participants': participants,
        'hasPhoto': hasPhoto,
        'photoCount': photoCount,
        'repeatWeekly': repeatWeekly,
        'repeatDays': repeatDays,
        'communityId': communityId,
        'communityName': communityName,
      };

  factory RequestModel.fromJson(Map<String, dynamic> json, {String? id}) {
    // Tolerant of every older shape: missing fields, numbers as
    // strings, participants as a single uid, Timestamp dates,
    // pre-capacity / pre-photo / pre-taxonomy documents.
    return RequestModel(
      id: id ?? parseString(json['id']),
      ownerId: parseString(json['ownerId']),
      ownerName: parseString(json['ownerName'], 'Demo Kullanıcı'),
      ownerVerified: parseBool(json['ownerVerified']),
      title: parseString(json['title']),
      description: parseString(json['description']),
      offerCategory: parseString(json['offerCategory'], 'other'),
      subcategory: parseString(json['subcategory']),
      kind: parseString(json['kind'], 'request') == 'offer'
          ? 'offer'
          : 'request',
      status: parseString(json['status'], 'open'),
      locationLabel: parseString(json['locationLabel']),
      countryCode: parseString(json['countryCode']),
      city: parseString(json['city']),
      // Legacy docs may hold precise coordinates; round on read so
      // nothing precise ever reaches the UI or map.
      latitude: approxCoord(json['latitude']),
      longitude: approxCoord(json['longitude']),
      rewardNote: parseString(json['rewardNote']),
      createdAt: parseDate(json['createdAt']),
      expiresAt: parseDate(json['expiresAt']),
      capacity: parseInt(json['capacity'], 1).clamp(1, 50),
      eventAt: parseDateOrNull(json['eventAt']),
      participants: parseStringList(json['participants']),
      hasPhoto: parseBool(json['hasPhoto']),
      photoCount: json.containsKey('photoCount')
          ? parseInt(json['photoCount'])
          : null,
      repeatWeekly: parseBool(json['repeatWeekly']),
      repeatDays: parseInt(json['repeatDays']),
      communityId: parseString(json['communityId']),
      communityName: parseString(json['communityName']),
    );
  }

  static double? approxCoord(dynamic value) {
    final v = parseDoubleOrNull(value);
    if (v == null) return null;
    return (v * 100).round() / 100;
  }

}