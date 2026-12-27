import '../categories.dart';
import '../model_parse.dart';

class UserModel {
  final String uid;
  final String name;
  final String email;
  final String photoUrl;
  final List<String> skills; // sub-skill codes (legacy: category codes)
  final String bio;
  final List<String> languages; // spoken language codes en/tr/nl/de
  final String locationLabel; // display city name
  final String countryCode;
  final String city;
  final double? latitude;
  final double? longitude;
  final double rating;
  final int helpGiven;
  final int helpReceived;
  final bool emailVerified;
  final DateTime createdAt;

  /// Optional "how did you hear about Elver" tag captured at signup
  /// (friend | qr | poster | social | invite | other | ''). Set
  /// once, never edited afterwards; absent on older profiles.
  final String referralSource;

  UserModel({
    required this.uid,
    required this.name,
    this.email = '',
    this.photoUrl = '',
    List<String>? skills,
    this.bio = '',
    List<String>? languages,
    this.locationLabel = '',
    this.countryCode = '',
    this.city = '',
    this.latitude,
    this.longitude,
    this.rating = 0,
    this.helpGiven = 0,
    this.helpReceived = 0,
    this.emailVerified = false,
    this.referralSource = '',
    DateTime? createdAt,
  })  : skills = (skills ?? const []).map(skillCode).toSet().toList(),
        languages = (languages ?? const [])
            .map((e) => e.trim().toLowerCase())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList(),
        createdAt = createdAt ?? DateTime.now();

  UserModel copyWith({
    String? uid,
    String? name,
    String? email,
    String? photoUrl,
    List<String>? skills,
    String? bio,
    List<String>? languages,
    String? locationLabel,
    String? countryCode,
    String? city,
    double? latitude,
    double? longitude,
    double? rating,
    int? helpGiven,
    int? helpReceived,
    bool? emailVerified,
    String? referralSource,
    DateTime? createdAt,
  }) {
    return UserModel(
      uid: uid ?? this.uid,
      name: name ?? this.name,
      email: email ?? this.email,
      photoUrl: photoUrl ?? this.photoUrl,
      skills: skills ?? this.skills,
      bio: bio ?? this.bio,
      languages: languages ?? this.languages,
      locationLabel: locationLabel ?? this.locationLabel,
      countryCode: countryCode ?? this.countryCode,
      city: city ?? this.city,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      rating: rating ?? this.rating,
      helpGiven: helpGiven ?? this.helpGiven,
      helpReceived: helpReceived ?? this.helpReceived,
      emailVerified: emailVerified ?? this.emailVerified,
      referralSource: referralSource ?? this.referralSource,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'uid': uid,
        'name': name,
        'email': email,
        'photoUrl': photoUrl,
        'skills': skills,
        'bio': bio,
        'languages': languages,
        'locationLabel': locationLabel,
        'countryCode': countryCode,
        'city': city,
        'latitude': latitude,
        'longitude': longitude,
        'rating': rating,
        'helpGiven': helpGiven,
        'helpReceived': helpReceived,
        'emailVerified': emailVerified,
        if (referralSource.isNotEmpty) 'referralSource': referralSource,
        'createdAt': createdAt.toIso8601String(),
      };

  static double? _approx(dynamic value) {
    final v = parseDoubleOrNull(value);
    if (v == null || v.isNaN || v.isInfinite) return null;
    return (v * 100).round() / 100;
  }

  factory UserModel.fromJson(Map<String, dynamic> json, {String? uid}) {
    return UserModel(
      uid: uid ?? parseString(json['uid']),
      name: parseString(json['name']),
      email: parseString(json['email']),
      photoUrl: parseString(json['photoUrl']),
      skills: parseStringList(json['skills']),
      bio: parseString(json['bio']),
      languages: parseStringList(json['languages']),
      locationLabel: parseString(json['locationLabel']),
      countryCode: parseString(json['countryCode']),
      city: parseString(json['city']),
      // Legacy profiles may hold precise coordinates; round on
      // read like listings so nothing precise reaches UI/map.
      latitude: _approx(json['latitude']),
      longitude: _approx(json['longitude']),
      rating: parseDouble(json['rating']).clamp(0, 5).toDouble(),
      helpGiven: parseInt(json['helpGiven']).clamp(0, 100000),
      helpReceived: parseInt(json['helpReceived']).clamp(0, 100000),
      emailVerified: parseBool(json['emailVerified']),
      referralSource: parseString(json['referralSource']),
      createdAt: parseDate(json['createdAt']),
    );
  }
}
