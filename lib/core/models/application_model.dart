import '../model_parse.dart';

class ApplicationModel {
  final String id;
  final String requestId;
  final String ownerId;
  final String applicantId;
  // pending | chatting | waitlisted | active | not_selected |
  // rejected | removed | completed
  final String status;
  final String intro; // optional short introduction from the applicant
  final DateTime createdAt;
  // Completed-connection chat archive: '' | requested | declined
  // | open (see ChatReopenState). Legacy docs have none of these
  // fields and parse as a plain read-only archive.
  final String chatReopenState;
  final String chatReopenRequestedBy;
  final DateTime? chatReopenRequestedAt;
  // Parties who deleted the archive from their own view. The
  // other party keeps their copy; accepting a reopen unhides both.
  final List<String> archiveHiddenFor;

  ApplicationModel({
    required this.id,
    required this.requestId,
    required this.ownerId,
    required this.applicantId,
    this.status = 'pending',
    this.intro = '',
    DateTime? createdAt,
    this.chatReopenState = '',
    this.chatReopenRequestedBy = '',
    this.chatReopenRequestedAt,
    this.archiveHiddenFor = const [],
  }) : createdAt = createdAt ?? DateTime.now();

  ApplicationModel copyWith({
    String? status,
    String? chatReopenState,
    String? chatReopenRequestedBy,
    DateTime? chatReopenRequestedAt,
    List<String>? archiveHiddenFor,
  }) =>
      ApplicationModel(
        id: id,
        requestId: requestId,
        ownerId: ownerId,
        applicantId: applicantId,
        status: status ?? this.status,
        intro: intro,
        createdAt: createdAt,
        chatReopenState: chatReopenState ?? this.chatReopenState,
        chatReopenRequestedBy:
            chatReopenRequestedBy ?? this.chatReopenRequestedBy,
        chatReopenRequestedAt:
            chatReopenRequestedAt ?? this.chatReopenRequestedAt,
        archiveHiddenFor: archiveHiddenFor ?? this.archiveHiddenFor,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'requestId': requestId,
        'ownerId': ownerId,
        'applicantId': applicantId,
        'status': status,
        'intro': intro,
        'createdAt': createdAt.toIso8601String(),
        'chatReopenState': chatReopenState,
        'chatReopenRequestedBy': chatReopenRequestedBy,
        'chatReopenRequestedAt': chatReopenRequestedAt?.toIso8601String(),
        'archiveHiddenFor': archiveHiddenFor,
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
      intro: parseString(json['intro']),
      createdAt: parseDate(json['createdAt']),
      chatReopenState: switch (parseString(json['chatReopenState'])) {
        'requested' ||
        'declined' ||
        'open' =>
          parseString(json['chatReopenState']),
        _ => '',
      },
      chatReopenRequestedBy: parseString(json['chatReopenRequestedBy']),
      chatReopenRequestedAt: parseDateOrNull(json['chatReopenRequestedAtTs']) ??
          parseDateOrNull(json['chatReopenRequestedAt']),
      archiveHiddenFor: parseStringList(json['archiveHiddenFor']),
    );
  }
}
