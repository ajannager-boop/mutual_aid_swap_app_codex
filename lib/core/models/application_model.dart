import '../model_parse.dart';

class ApplicationModel {
  final String id;
  final String requestId;
  final String ownerId;
  final String applicantId;
  // pending | chatting | waitlisted | active | not_selected |
  // rejected | removed | completed
  final String status;
  final String rsvp; // '' | yes | no — group attendance confirmation
  final String intro; // optional short introduction from the applicant
  final DateTime createdAt;

  ApplicationModel({
    required this.id,
    required this.requestId,
    required this.ownerId,
    required this.applicantId,
    this.status = 'pending',
    this.rsvp = '',
    this.intro = '',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  ApplicationModel copyWith({String? status, String? rsvp}) => ApplicationModel(
        id: id,
        requestId: requestId,
        ownerId: ownerId,
        applicantId: applicantId,
        status: status ?? this.status,
        rsvp: rsvp ?? this.rsvp,
        intro: intro,
        createdAt: createdAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'requestId': requestId,
        'ownerId': ownerId,
        'applicantId': applicantId,
        'status': status,
        'rsvp': rsvp,
        'intro': intro,
        'createdAt': createdAt.toIso8601String(),
      };

  factory ApplicationModel.fromJson(Map<String, dynamic> json, {String? id}) {
    return ApplicationModel(
      id: id ?? parseString(json['id']),
      requestId: parseString(json['requestId']),
      ownerId: parseString(json['ownerId']),
      applicantId: parseString(json['applicantId']),
      // Pre-selection-flow docs used 'accepted' for what is now
      // 'active'; map it so old connections keep their meaning.
      status: switch (parseString(json['status'], 'pending')) {
        'accepted' => 'active',
        '' => 'pending',
        final v => v,
      },
      rsvp: switch (parseString(json['rsvp'])) {
        'yes' || 'no' => parseString(json['rsvp']),
        _ => '',
      },
      intro: parseString(json['intro']),
      createdAt: parseDate(json['createdAt']),
    );
  }
}
